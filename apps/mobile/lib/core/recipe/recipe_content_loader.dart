import 'dart:async';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../db/local_db.dart';
import 'recipe_asset_source.dart';
import 'recipe_content_status.dart';
import 'recipe_manifest.dart';

/// 内置内容包的 9 张内容表（数据字典 8 张 + `nutrients_zh`）。
///
/// 全部是**内容表**：随 App 内置、离线只读、不含任何用户数据，
/// 因此既不建用户表，也不进备份/导出（`ExportNaming.backupTopLevelKeys` 不含它们）。
const List<String> kRecipeContentTables = <String>[
  'content_bundle',
  'recipe',
  'label_category',
  'label',
  'recipe_label',
  'ingredient',
  'step',
  'nutrient',
  'nutrients_zh',
];

/// 自愈上限：需求 5.1「清空并重新导入内置资源包（最多 2 次）」。
const int kRecipeContentMaxRepairAttempts = 2;

/// 每批写库的语句数上限（避免单个 batch 过大）。
const int _kBatchSize = 400;

/// 未显式注入 App 版本时的兜底值，必须与 `apps/mobile/pubspec.yaml` 的
/// `version:` 一致（有测试守着，改版本忘记同步会红）。
///
/// 为什么不能自动取：项目未引入 package_info_plus，且本层不允许新增依赖；
/// 调用方（App 壳）也可以显式传入真实版本。
const String kRecipeContentDefaultAppVersion = '0.3.0';

/// 删表顺序：先子后父，`PRAGMA foreign_keys = ON` 时也不会被拒。
/// 导入后必须在事务内逐表对账的内容表（需求 5.1 + 评审 S2：只校验 recipe 会漏掉「有菜无标签」）。
const List<String> _kContentVerifiedTables = <String>[
  'recipe',
  'label',
  'label_category',
  'nutrients_zh',
];

const List<String> _kContentDeleteOrder = <String>[
  'recipe_label',
  'nutrient',
  'step',
  'ingredient',
  'recipe',
  'label',
  'label_category',
  'nutrients_zh',
];

/// M-27.1 内容包加载器（任务 A3）：校验 → 导入 → 状态机 → 损坏自愈。
///
/// 硬约束：**全程只读 App 内置资源包，不产生任何网络请求**（离线是需求红线）。
/// 因此本文件只依赖 [RecipeAssetSource]，不 import 任何 HTTP 客户端。
class RecipeContentLoader {
  RecipeContentLoader({
    Database? database,
    RecipeAssetSource? source,
    RecipeAssetSource? seedSource,
    String? currentAppVersion,
    int maxRepairAttempts = kRecipeContentMaxRepairAttempts,
    DateTime Function()? clock,
  })  : _databaseOverride = database,
        source = source ?? RecipeAssetSource.assets(),
        _seedSource = seedSource,
        _currentAppVersion =
            currentAppVersion ?? kRecipeContentDefaultAppVersion,
        _maxRepairAttempts = maxRepairAttempts < 1 ? 1 : maxRepairAttempts,
        _clock = clock ?? DateTime.now;

  final Database? _databaseOverride;

  /// 内容包来源（生产 = 内置资源包或已同步的下载目录；测试 = 真实文件目录）。
  final RecipeAssetSource source;

  /// M-28：主源不可用时的兜底来源（生产 = 内置种子包）。
  ///
  /// 为什么需要：主源可能是「同步到本地的服务端发布包」。它损坏时，自愈反复重读
  /// 同一份坏数据**永远不可能成功**，必须回到内置种子包——否则用户只能重装 App。
  final RecipeAssetSource? _seedSource;

  final String _currentAppVersion;
  final int _maxRepairAttempts;
  final DateTime Function() _clock;

  RecipeContentStatus _status = RecipeContentStatus.notInstalled;
  RecipeContentLoadResult? _lastResult;
  Future<RecipeContentLoadResult>? _inFlight;

  /// 换一个内容包来源，其余配置（库、App 版本、修复上限、时钟）原样保留。
  ///
  /// 为什么放在加载器上、而不是由调用方重新构造：库的覆盖参数是测试接缝，
  /// 调用方重新构造会悄悄丢掉它，导致测试与生产走两条不同的代码路径。
  RecipeContentLoader withSource(
    RecipeAssetSource source, {
    RecipeAssetSource? seedSource,
  }) =>
      RecipeContentLoader(
        database: _databaseOverride,
        source: source,
        seedSource: seedSource,
        currentAppVersion: _currentAppVersion,
        maxRepairAttempts: _maxRepairAttempts,
        clock: _clock,
      );

  /// 当前状态（需求 5.1 状态机）。
  RecipeContentStatus get status => _status;

  /// 最近一次加载 / 修复的完整结果。
  RecipeContentLoadResult? get lastResult => _lastResult;

  /// min_app_version 比较用的当前 App 版本。
  String get currentAppVersion => _currentAppVersion;

  Future<Database> get _db async =>
      _databaseOverride ?? await LocalDb.instance.database;

  /// 启动入口（App 壳在启动时调用一次即可）。
  ///
  /// 并发调用**单飞**：多个 Tab 同时触发也只会真正加载一次。
  Future<RecipeContentLoadResult> load() {
    final running = _inFlight;
    if (running != null) return running;
    late final Future<RecipeContentLoadResult> future;
    future = _load().whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  /// 用户点「修复」：清空内容表 → 重新读取内置资源包 → 校验 → 导入。
  ///
  /// 与启动时的自愈同一条路径（上限 [_maxRepairAttempts] 次），区别只是由用户触发。
  ///
  /// **与 [load] 共用同一个单飞槽**：用户连点「修复」、或修复与启动校验撞在一起时，
  /// 只会有一次导入在跑。否则两个并发事务会同时删写同一批内容表。
  Future<RecipeContentLoadResult> repair() {
    final running = _inFlight;
    if (running != null) return running;
    late final Future<RecipeContentLoadResult> future;
    future = _repair().whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<RecipeContentLoadResult> _repair() async {
    _setStatus(RecipeContentStatus.verifying);
    final Database db;
    try {
      db = await _db;
      await LocalDb.instance.ensureRecipeContentTables(db);
    } catch (e) {
      return _finish(
        RecipeContentStatus.corrupted,
        errorCode: RecipeContentErrorCode.importFailed,
        message: '本地库不可用，无法修复内容包',
        detail: '$e',
      );
    }
    return _selfHeal(db);
  }

  // ---------------------------------------------------------------- 主流程

  /// 已落库的内容是否**完整**（四张表都要对得上，不只 recipe）。
  ///
  /// 评审 S2：原先跳过重导只比对 version + recipe 行数。一旦某次导入只写进
  /// recipe，此后每次启动都会判「已就绪，跳过重复导入」——永久静默降级、
  /// 永不告警、也永不自愈。
  Future<bool> _isContentComplete(
    Database db,
    RecipeBundleManifest manifest,
  ) async {
    final expected = <String, int>{
      'recipe': manifest.recipeCount,
      'label': manifest.labelCount,
      'label_category': manifest.labelCategoryCount,
      'nutrients_zh': manifest.nutrientCount,
    };
    for (final entry in expected.entries) {
      if (entry.value <= 0) continue;
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM ${entry.key}',
      );
      final actual = (rows.first['c'] as num?)?.toInt() ?? 0;
      if (actual != entry.value) return false;
    }
    return true;
  }

  Future<RecipeContentLoadResult> _load() async {
    _setStatus(RecipeContentStatus.verifying);
    final Database db;
    try {
      db = await _db;
      // 建表 / 建索引（幂等）：库比内容包新或旧时都能兜住。
      await LocalDb.instance.ensureRecipeContentTables(db);
    } catch (e) {
      return _finish(
        RecipeContentStatus.corrupted,
        errorCode: RecipeContentErrorCode.importFailed,
        message: '本地库不可用，无法加载内容包',
        detail: '$e',
      );
    }

    final installed = await _readInstalled(db);

    final _RecipePayload payload;
    try {
      payload = await _readAndVerify();
    } on RecipeContentException catch (e) {
      return _handleFailure(db, installed, e);
    }

    // 同一版本已就绪且**四张表行数都一致**：不重写 2 MB 数据（幂等，重复启动零写入）。
    if (installed.version == payload.manifest.version &&
        installed.recipeCount == payload.manifest.recipeCount &&
        await _isContentComplete(db, payload.manifest)) {
      return _finish(
        RecipeContentStatus.ready,
        bundleVersion: installed.version,
        recipeCount: installed.recipeCount,
        warnings: payload.warnings,
        message: '内容包 ${installed.version} 已就绪，跳过重复导入',
      );
    }

    try {
      return await _import(db, payload);
    } on RecipeContentException catch (e) {
      // 事务已回滚，库里仍是上一版本（若有）。
      return _handleFailure(db, await _readInstalled(db), e);
    } catch (e, st) {
      return _handleFailure(
        db,
        await _readInstalled(db),
        RecipeContentException(
          RecipeContentErrorCode.importFailed,
          '内容包导入失败',
          detail: '$e | $st',
        ),
      );
    }
  }

  /// 读 manifest → 校验 min_app_version / SHA-256 / 条数 → 解析三份内容文件。
  ///
  /// [from] 用于自愈时改读兜底来源（M-28：下载包损坏 → 回到内置种子包）；
  /// 不传就是正常的主源。
  Future<_RecipePayload> _readAndVerify([RecipeAssetSource? from]) async {
    final src = from ?? source;
    final manifest = RecipeBundleManifest.parse(
      await src.read(kRecipeManifestFile),
    );

    // 需求 5.1 异常流：App 版本低于 min_app_version → 不加载该包，保留旧包只读。
    final minAppVersion = manifest.minAppVersion;
    if (minAppVersion != null &&
        compareAppVersions(minAppVersion, _currentAppVersion) > 0) {
      throw RecipeContentException(
        RecipeContentErrorCode.minAppVersionTooHigh,
        '内容包要求 App 版本 ≥ $minAppVersion，当前 $_currentAppVersion',
      );
    }

    // 需求 5.1：SHA-256 覆盖 checksum_covers 列出的文件，按序拼接后取哈希。
    final digest = await src.sha256Of(manifest.checksumCovers);
    if (digest.toLowerCase() != manifest.checksum) {
      throw RecipeContentException(
        RecipeContentErrorCode.checksumMismatch,
        'SHA-256 校验不符（manifest=${manifest.checksum}，实际=$digest）',
      );
    }

    final warnings = <String>[];
    if (!manifest.checksumCovers.contains(kRecipeRecipesFile)) {
      warnings.add('checksum_covers 未包含 $kRecipeRecipesFile，食谱正文未被校验覆盖');
    }

    final recipes = await src.readJsonArray(kRecipeRecipesFile);
    if (recipes.length != manifest.recipeCount) {
      // 需求 5.1 字段规则：recipe_count 必须等于实际加载条数，否则视为损坏。
      throw RecipeContentException(
        RecipeContentErrorCode.recipeCountMismatch,
        'recipe_count=${manifest.recipeCount}，但 $kRecipeRecipesFile 实际 ${recipes.length} 条',
      );
    }

    final labelsDoc = await src.readJsonObject(kRecipeLabelsFile);
    final nutrientsDoc = await src.readJsonObject(kRecipeNutrientsFile);
    final categories = _mapList(labelsDoc['categories']);
    final labels = _mapList(labelsDoc['labels']);
    final nutrientItems = _mapList(nutrientsDoc['items']);

    if (manifest.labelCount != labels.length) {
      warnings.add(
          'label_count=${manifest.labelCount} 与 $kRecipeLabelsFile 实际 ${labels.length} 项不一致');
    }
    if (manifest.labelCategoryCount != categories.length) {
      warnings.add(
          'label_category_count=${manifest.labelCategoryCount} 与实际 ${categories.length} 类不一致');
    }
    if (manifest.nutrientCount != nutrientItems.length) {
      warnings.add(
          'nutrient_count=${manifest.nutrientCount} 与 $kRecipeNutrientsFile 实际 ${nutrientItems.length} 项不一致');
    }

    final categoryIds = <String>{
      for (final category in categories) '${category['id']}',
    };
    final orphanCategories = <String>{};
    for (final label in labels) {
      final categoryId = '${label['category_id']}';
      if (!categoryIds.contains(categoryId)) orphanCategories.add(categoryId);
    }
    if (orphanCategories.isNotEmpty) {
      // 需求 5.2 异常流：按 sort_order 兜底，忽略未知分类（不阻断整包）。
      warnings.add(
          '${orphanCategories.length} 个标签引用了未知分类：${orphanCategories.take(5).join('、')}');
    }

    final per = _text(nutrientsDoc['per']).trim();
    return _RecipePayload(
      manifest: manifest,
      recipes: recipes,
      categories: categories,
      labels: labels,
      nutrientItems: nutrientItems,
      per: per.isEmpty ? kRecipeDefaultPer : per,
      warnings: warnings,
    );
  }

  // ---------------------------------------------------------------- 异常处理

  /// 需求 5.1 异常流的分派：跳过加载 / 回退上一版本 / 损坏自愈。
  Future<RecipeContentLoadResult> _handleFailure(
    Database db,
    _InstalledBundle installed,
    RecipeContentException failure,
  ) async {
    if (failure.errorCode == RecipeContentErrorCode.minAppVersionTooHigh) {
      // 不是损坏：包本身没问题，只是本 App 版本太旧。保留旧包只读可用。
      final hasOld = installed.recipeCount > 0;
      return _finish(
        hasOld ? RecipeContentStatus.ready : RecipeContentStatus.notInstalled,
        errorCode: failure.errorCode,
        bundleVersion: installed.version,
        recipeCount: installed.recipeCount,
        skipped: true,
        fellBackToPreviousVersion: hasOld,
        message: failure.message,
      );
    }

    if (installed.recipeCount > 0) {
      // 拒绝加载，保留上一版本：库一个字节都不动。
      return _finish(
        RecipeContentStatus.ready,
        errorCode: failure.errorCode,
        bundleVersion: installed.version,
        recipeCount: installed.recipeCount,
        fellBackToPreviousVersion: true,
        message:
            '${failure.message}；已保留上一版本 ${installed.version ?? '（版本未知）'} 只读可用',
      );
    }

    // 没有任何可用版本 → 进入「损坏」态并自愈。
    return _selfHeal(db, cause: failure);
  }

  /// 清空并重新导入内置资源包，最多 [_maxRepairAttempts] 次。
  ///
  /// 仍失败 → 损坏态 + [RecipeContentErrorCode.repairFailed]（底层原因在 causeCode）。
  Future<RecipeContentLoadResult> _selfHeal(
    Database db, {
    RecipeContentException? cause,
  }) async {
    RecipeContentException? last = cause;
    for (var attempt = 1; attempt <= _maxRepairAttempts; attempt++) {
      // M-28：主源可能是「同步到本地的服务端发布包」。它损坏时反复重读同一份坏数据
      // 不可能自愈，所以从第 2 次起改用内置种子包（[_seedSource]）。
      // 没配 seedSource 时与旧行为完全一致（两次都读主源）。
      final attemptSource = attempt > 1 ? (_seedSource ?? source) : source;
      try {
        final payload = await _readAndVerify(attemptSource);
        return await _import(db, payload, repairAttempts: attempt);
      } on RecipeContentException catch (e) {
        last = e;
      } catch (e, st) {
        last = RecipeContentException(
          RecipeContentErrorCode.importFailed,
          '重新导入内容包失败',
          detail: '$e | $st',
        );
      }
    }
    final reason = last?.message ?? '未知原因';
    return _finish(
      RecipeContentStatus.corrupted,
      errorCode: RecipeContentErrorCode.repairFailed,
      causeCode: last?.errorCode,
      repairAttempts: _maxRepairAttempts,
      message: '内置内容包无法通过校验（已重试 $_maxRepairAttempts 次）：$reason；请重装 App',
      detail: last?.detail,
    );
  }

  // ---------------------------------------------------------------- 写库

  /// 清空内容表 → 写入新版本 → 校验落库行数。整个过程一个事务。
  ///
  /// 行数不符即抛错回滚（需求 5.1：导入后行数必须等于 recipe_count，否则视为损坏）。
  Future<RecipeContentLoadResult> _import(
    Database db,
    _RecipePayload payload, {
    int repairAttempts = 0,
  }) async {
    final warnings = <String>[...payload.warnings];
    var readable = 0;
    final loadedAt = _clock();

    await db.transaction((txn) async {
      for (final table in _kContentDeleteOrder) {
        await txn.delete(table);
      }
      // 旧版本退出激活（历史行保留，便于追溯装过哪些版本）。
      await txn.update('content_bundle', <String, Object?>{'is_active': 0});
      await txn.insert(
        'content_bundle',
        _bundleRow(payload.manifest, loadedAt),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      await _insertCategories(txn, payload);
      await _insertLabels(txn, payload);
      await _insertNutrientsZh(txn, payload);
      await _insertRecipes(txn, payload, warnings);

      // 需求 5.2 字段规则：标签覆盖数以实时统计为准（启动时校验一次）。
      await txn.execute('''
        UPDATE label SET recipe_count = (
          SELECT COUNT(*) FROM recipe_label WHERE recipe_label.tag_id = label.tag_id
        )
      ''');

      // 行数校验覆盖**四张**表，不只看 recipe。
      // 只校验 recipe 时，「535 道菜但 0 个标签 / 0 个分类 / 0 项营养」会被判为
      // ready：UI 上表现为筛选面板全空、每张卡都写「标签整理中」，且没有任何告警。
      final counts = <String, int>{};
      for (final table in _kContentVerifiedTables) {
        final rows = await txn.rawQuery('SELECT COUNT(*) AS c FROM $table');
        counts[table] = (rows.first['c'] as num?)?.toInt() ?? 0;
      }
      readable = counts['recipe'] ?? 0;

      // recipe 是需求 5.1 的硬要求（必须等于 recipe_count），一律严格比对。
      if (readable != payload.manifest.recipeCount) {
        throw RecipeContentException(
          RecipeContentErrorCode.recipeCountMismatch,
          '导入后 recipe 行数 $readable，与 recipe_count ${payload.manifest.recipeCount} 不符',
        );
      }
      // 另外三张：manifest 声明了非 0 期望值就逐一对账（缺字段的老包不误判）。
      final expected = <String, int>{
        'label': payload.manifest.labelCount,
        'label_category': payload.manifest.labelCategoryCount,
        'nutrients_zh': payload.manifest.nutrientCount,
      };
      for (final entry in expected.entries) {
        if (entry.value <= 0) continue;
        final actual = counts[entry.key] ?? 0;
        if (actual != entry.value) {
          throw RecipeContentException(
            RecipeContentErrorCode.recipeCountMismatch,
            '导入后 ${entry.key} 行数 $actual，与 manifest 期望 ${entry.value} 不符',
          );
        }
      }
    });

    return _finish(
      RecipeContentStatus.ready,
      bundleVersion: payload.manifest.version,
      recipeCount: readable,
      warnings: warnings,
      repaired: repairAttempts > 0,
      repairAttempts: repairAttempts,
      loadedAt: loadedAt,
      message: repairAttempts > 0
          ? '内容包 ${payload.manifest.version} 已修复并重新导入（第 $repairAttempts 次尝试）'
          : '内容包 ${payload.manifest.version} 已导入（$readable 道食谱）',
    );
  }

  Map<String, Object?> _bundleRow(
    RecipeBundleManifest manifest,
    DateTime loadedAt,
  ) =>
      <String, Object?>{
        'version': manifest.version,
        'checksum': manifest.checksum,
        'checksum_algorithm': manifest.checksumAlgorithm,
        'recipe_count': manifest.recipeCount,
        'label_count': manifest.labelCount,
        'label_category_count': manifest.labelCategoryCount,
        'nutrient_count': manifest.nutrientCount,
        'min_app_version': manifest.minAppVersion,
        'published_at': manifest.publishedAt,
        'content_mode': manifest.contentMode,
        'source_name': manifest.sourceName,
        'source_url': manifest.sourceUrl,
        'provider': manifest.provider,
        'translation_note': manifest.translationNote,
        'loaded_at': loadedAt.toIso8601String(),
        'is_active': 1,
      };

  /// 注意：batch.commit 必须 await。返回 void 而不 await 会让写失败变成
  /// unhandled async error，而外层事务照常提交——表现为「535 道菜但标签全空」，
  /// 且事务内的行数校验若只看 recipe 一张表就完全发现不了。
  Future<void> _insertCategories(
    DatabaseExecutor txn,
    _RecipePayload payload,
  ) async {
    final batch = txn.batch();
    for (final category in payload.categories) {
      batch.insert(
        'label_category',
        <String, Object?>{
          'category_id': '${category['id']}',
          'category_zh': _text(category['zh']),
          'category_en': _text(category['en']),
          'sort_order': _int(category['sort_order']) ?? 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> _insertLabels(
    DatabaseExecutor txn,
    _RecipePayload payload,
  ) async {
    final batch = txn.batch();
    for (final label in payload.labels) {
      batch.insert(
        'label',
        <String, Object?>{
          'tag_id': '${label['tag_id']}',
          'category_id': '${label['category_id']}',
          'label_zh': _text(label['zh']),
          'label_en': _text(label['en']),
          'explainer_zh': _nullIfBlank(label['explainer_zh']),
          'polarity': _text(label['polarity']),
          'recipe_count': _int(label['recipe_count']) ?? 0,
          'sort_order': _int(label['sort_order']) ?? 0,
          'in_source_filter': _bool(label['in_source_filter']) ? 1 : 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> _insertNutrientsZh(
    DatabaseExecutor txn,
    _RecipePayload payload,
  ) async {
    final batch = txn.batch();
    var order = 0;
    for (final item in payload.nutrientItems) {
      order++;
      batch.insert(
        'nutrients_zh',
        <String, Object?>{
          'nutrient_key': '${item['key']}',
          'label_zh': _text(item['zh']),
          'unit': _nullIfBlank(item['unit']),
          'coverage': _double(item['coverage']),
          'recipe_count': _int(item['count']),
          'is_default': _bool(item['default']) ? 1 : 0,
          'sort_order': order,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// 写 recipe / ingredient / step / nutrient / recipe_label 五张表。
  Future<void> _insertRecipes(
    DatabaseExecutor txn,
    _RecipePayload payload,
    List<String> warnings,
  ) async {
    final labelZhByKey = <String, String>{};
    for (final item in payload.nutrientItems) {
      final key = '${item['key']}';
      final zh = _text(item['zh']);
      labelZhByKey[key] = zh.isEmpty ? key : zh;
    }
    final knownTags = <String>{
      for (final label in payload.labels) '${label['tag_id']}',
    };
    final unknownTags = <String>{};
    final labelHits = <String, int>{};
    var contentVersionMismatch = 0;

    var batch = txn.batch();
    var ops = 0;
    Future<void> flush() async {
      if (ops == 0) return;
      await batch.commit(noResult: true);
      batch = txn.batch();
      ops = 0;
    }

    for (final raw in payload.recipes) {
      final recipe = _asStringMap(raw);
      final id = '${recipe['id']}';

      final contentVersion = _text(recipe['content_version']);
      if (contentVersion.isNotEmpty &&
          contentVersion != payload.manifest.version) {
        contentVersionMismatch++;
      }

      final tagIds = <String>[];
      final rawTags = recipe['label_ids'];
      if (rawTags is List) {
        for (final rawTag in rawTags) {
          final tagId = '$rawTag';
          if (!knownTags.contains(tagId)) {
            unknownTags.add(tagId);
            continue;
          }
          tagIds.add(tagId);
          labelHits[tagId] = (labelHits[tagId] ?? 0) + 1;
        }
      }

      batch.insert(
        'recipe',
        <String, Object?>{
          'id': id,
          'name_zh': _text(recipe['name_zh']),
          'name_en': _text(recipe['name_en']),
          'slug': _text(recipe['slug']),
          'source_url': _nullIfBlank(recipe['source_url']),
          'servings': _double(recipe['servings']) ?? 0,
          'total_minutes': _int(recipe['total_minutes']),
          'image_url': _nullIfBlank(recipe['image_url']),
          // image_local 由图片缓存层回填（本层不碰图片）。
          'source_name': _nullIfBlank(recipe['source_name']),
          'provider': _nullIfBlank(recipe['provider']),
          'notes_html': _nullIfBlank(recipe['notes_html']),
          'notes_zh': _nullIfBlank(recipe['notes_zh']),
          'label_count': _int(recipe['label_count']) ?? tagIds.length,
          // 冲突角标是对象数组，按 JSON 文本存（数据字典：TEXT）。
          'conflict_flags':
              jsonEncode(recipe['conflict_flags'] ?? const <Object?>[]),
          // 归属内容包版本：以本次加载的包版本为准（数据字段仅用于对账）。
          'content_version': payload.manifest.version,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      ops++;

      final ingredients = recipe['ingredients'];
      if (ingredients is List) {
        var seq = 0;
        for (final rawIngredient in ingredients) {
          if (rawIngredient is! Map) continue;
          seq++;
          final ingredient = _asStringMap(rawIngredient);
          batch.insert(
            'ingredient',
            <String, Object?>{
              'recipe_id': id,
              // 1 起：与「第几步 / 第几样」的展示口径一致。
              'seq': seq,
              'raw_en': _text(ingredient['text']),
              'raw_zh': _text(ingredient['text_zh']),
              // 未计量就是 null，不写 0（数据字典：quantity=0 表未计量）。
              'quantity': _double(ingredient['quantity']),
              'unit_raw': _nullIfBlank(ingredient['unit']),
              'grams': _double(ingredient['grams']),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          ops++;
        }
      }

      final steps = recipe['steps'];
      if (steps is List) {
        var seq = 0;
        for (final rawStep in steps) {
          if (rawStep is! Map) continue;
          seq++;
          final step = _asStringMap(rawStep);
          batch.insert(
            'step',
            <String, Object?>{
              'recipe_id': id,
              'seq': seq,
              'text_zh': _text(step['text_zh']),
              'text_en': _text(step['text_en']),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          ops++;
        }
      }

      final nutrients = recipe['nutrients'];
      if (nutrients is Map) {
        for (final entry in nutrients.entries) {
          final value = _asStringMap(entry.value);
          final number = _double(value['value']);
          // 键缺失就不写行；**不拿 0 占位**（需求 5.6：0 是真实数值，缺失是缺失）。
          if (number == null) continue;
          final key = '${entry.key}';
          batch.insert(
            'nutrient',
            <String, Object?>{
              'recipe_id': id,
              'nutrient_key': key,
              // 源数据只有英文 key，中文名由内容包 nutrients_zh.json 提供。
              'label_zh': labelZhByKey[key] ?? key,
              'value': number,
              'unit': _text(value['unit']),
              'per': payload.per,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          ops++;
        }
      }

      for (final tagId in tagIds) {
        batch.insert(
          'recipe_label',
          <String, Object?>{'recipe_id': id, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        ops++;
      }

      if (ops >= _kBatchSize) await flush();
    }
    await flush();

    // ---- 数据级对账（告警，不阻断加载）
    if (contentVersionMismatch > 0) {
      warnings.add(
          '$contentVersionMismatch 道食谱的 content_version 与内容包版本 ${payload.manifest.version} 不一致，已按包版本落库');
    }
    if (unknownTags.isNotEmpty) {
      warnings.add(
          '食谱引用了 ${unknownTags.length} 个标签表中不存在的 tag_id，已忽略：${unknownTags.take(5).join('、')}');
    }
    final mismatched = <String>[];
    for (final label in payload.labels) {
      final tagId = '${label['tag_id']}';
      final declared = _int(label['recipe_count']) ?? 0;
      final actual = labelHits[tagId] ?? 0;
      if (declared != actual) {
        mismatched.add('$tagId 声明 $declared / 实际 $actual');
      }
    }
    if (mismatched.isNotEmpty) {
      warnings.add(
          '${mismatched.length} 个标签的 recipe_count 与实时统计不符，已按实时统计为准：${mismatched.take(3).join('；')}');
    }
  }

  // ---------------------------------------------------------------- 读现状

  Future<_InstalledBundle> _readInstalled(Database db) async {
    final versionRows = await db.query(
      'content_bundle',
      columns: <String>['version'],
      where: 'is_active = 1',
      limit: 1,
    );
    final countRows = await db.rawQuery('SELECT COUNT(*) AS c FROM recipe');
    return _InstalledBundle(
      version: versionRows.isEmpty ? null : '${versionRows.first['version']}',
      recipeCount: (countRows.first['c'] as num?)?.toInt() ?? 0,
    );
  }

  // ---------------------------------------------------------------- 工具

  void _setStatus(RecipeContentStatus status) {
    _status = status;
  }

  RecipeContentLoadResult _finish(
    RecipeContentStatus status, {
    RecipeContentErrorCode errorCode = RecipeContentErrorCode.none,
    String? bundleVersion,
    int recipeCount = 0,
    bool skipped = false,
    bool fellBackToPreviousVersion = false,
    bool repaired = false,
    int repairAttempts = 0,
    RecipeContentErrorCode? causeCode,
    List<String> warnings = const <String>[],
    String message = '',
    String? detail,
    DateTime? loadedAt,
  }) {
    final result = RecipeContentLoadResult(
      status: status,
      errorCode: errorCode,
      bundleVersion: bundleVersion,
      recipeCount: recipeCount,
      skipped: skipped,
      fellBackToPreviousVersion: fellBackToPreviousVersion,
      repaired: repaired,
      repairAttempts: repairAttempts,
      causeCode: causeCode,
      warnings: List<String>.unmodifiable(warnings),
      message: message,
      loadedAt: loadedAt,
    );
    _status = status;
    _lastResult = result;
    if (detail != null) {
      // 细节只进日志：内容包版本与行数不是敏感信息，但也不该进 UI。
      debugPrint('[M-27] 内容包 $message | $detail');
    }
    return result;
  }
}

/// 已装内容包现状（用于「回退上一版本」判定）。
class _InstalledBundle {
  const _InstalledBundle({required this.version, required this.recipeCount});

  final String? version;
  final int recipeCount;
}

/// 校验通过、待写库的内容包数据。
class _RecipePayload {
  const _RecipePayload({
    required this.manifest,
    required this.recipes,
    required this.categories,
    required this.labels,
    required this.nutrientItems,
    required this.per,
    required this.warnings,
  });

  final RecipeBundleManifest manifest;
  final List<dynamic> recipes;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> labels;
  final List<Map<String, dynamic>> nutrientItems;
  final String per;
  final List<String> warnings;
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) return const <Map<String, dynamic>>[];
  final out = <Map<String, dynamic>>[];
  for (final item in value) {
    if (item is Map) out.add(_asStringMap(item));
  }
  return out;
}

Map<String, dynamic> _asStringMap(Object? value) {
  if (value is! Map) return const <String, dynamic>{};
  return <String, dynamic>{
    for (final entry in value.entries) '${entry.key}': entry.value,
  };
}

String _text(Object? value) => value == null ? '' : '$value';

Object? _nullIfBlank(Object? value) {
  if (value == null) return null;
  final text = '$value';
  return text.trim().isEmpty ? null : text;
}

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double? _double(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

bool _bool(Object? value) =>
    value == true || value == 1 || value == '1' || value == 'true';
