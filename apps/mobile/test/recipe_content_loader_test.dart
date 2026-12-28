import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe/recipe_asset_source.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:ibd_mobile/core/recipe/recipe_library.dart';
import 'package:ibd_mobile/core/recipe/recipe_manifest.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'recipe_support/content_fixture.dart';

/// 任何网络访问都算失败：M-27 是离线字典，加载过程不得产生网络请求。
class _NetworkForbidden extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('内容包加载发起了网络请求（离线是硬要求）');
}

/// M-27.1（任务 A3）验收：内容包校验、导入、状态机与损坏自愈。
///
/// 全部用例直接用仓库里**真实**的 `assets/recipe/`（535 道 / 53 标签 / 27 营养），
/// 每个用例复制一份到临时目录，破坏性操作只作用于副本。
void main() {
  // 默认的 rootBundle 路径需要 binding（真实 App 里由 runApp 完成）。
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeContentFixture fixture;
  late Database db;
  late RecipeContentLoader loader;

  setUp(() async {
    fixture = await RecipeContentFixture.create();
    db = await openContentTestDb('recipe_loader');
    loader = RecipeContentLoader(
      database: db,
      source: RecipeAssetSource.directory(fixture.root),
    );
    addTearDown(() async {
      await db.close();
      await databaseFactoryFfi.deleteDatabase(db.path);
      await fixture.dispose();
    });
  });

  test('校验算法：manifest.checksum = checksum_covers 按序拼接字节的 SHA-256', () async {
    // 独立复算，不复用被测实现：确认加载器校验的就是内容包契约 §2 的算法。
    final covers = (fixture.manifest()['checksum_covers'] as List)
        .map((e) => '$e')
        .toList();
    expect(covers, <String>['recipes.json', 'labels.json', 'nutrients_zh.json']);

    final builder = BytesBuilder();
    for (final name in covers) {
      builder.add(fixture.bytes(name));
    }
    final expected = sha256.convert(builder.toBytes()).toString();
    expect(expected, fixture.manifest()['checksum']);

    final source = RecipeAssetSource.directory(fixture.root);
    expect(await source.sha256Of(covers), expected);
  });

  test('首次导入：535 道全部落库，子表条数与 recipes.json 逐条对齐', () async {
    final recipes = fixture.recipes();
    var ingredients = 0;
    var steps = 0;
    var nutrients = 0;
    var links = 0;
    for (final raw in recipes) {
      final recipe = raw as Map<String, dynamic>;
      ingredients += (recipe['ingredients'] as List).length;
      steps += (recipe['steps'] as List).length;
      for (final value in (recipe['nutrients'] as Map).values) {
        if ((value as Map)['value'] is num) nutrients++;
      }
      links += (recipe['label_ids'] as List).length;
    }

    final result = await loader.load();

    expect(result.status, RecipeContentStatus.ready);
    expect(loader.status, RecipeContentStatus.ready);
    expect(result.errorCode, RecipeContentErrorCode.none);
    expect(result.recipeCount, 535);
    expect(result.bundleVersion, fixture.manifest()['version']);
    expect(result.warnings, isEmpty);

    // 9 张内容表全部建成，且没有任何用户数据表。
    final tables = await tableNames(db);
    for (final table in kRecipeContentTables) {
      expect(tables, contains(table));
    }
    for (final table in tables) {
      expect(kUserDataTablePattern.hasMatch(table), isFalse, reason: table);
    }

    // 条数：主表与子表都和原始 JSON 独立比对。
    expect(await rowCount(db, 'recipe'), 535);
    expect(await rowCount(db, 'ingredient'), ingredients);
    expect(await rowCount(db, 'step'), steps);
    expect(await rowCount(db, 'nutrient'), nutrients);
    expect(await rowCount(db, 'recipe_label'), links);
    expect(await rowCount(db, 'label'), 53);
    expect(await rowCount(db, 'label_category'), 6);
    expect(await rowCount(db, 'nutrients_zh'), 27);
    expect(await rowCount(db, 'content_bundle'), 1);

    // 标签覆盖数与实时统计一致（需求 5.2 字段规则：启动时校验一次）。
    final stats = <String, int>{};
    for (final raw in recipes) {
      final recipe = raw as Map<String, dynamic>;
      for (final tag in recipe['label_ids'] as List) {
        stats['$tag'] = (stats['$tag'] ?? 0) + 1;
      }
    }
    for (final row in await db.query('label')) {
      expect(
        row['recipe_count'],
        stats['${row['tag_id']}'] ?? 0,
        reason: '标签 ${row['tag_id']} 的覆盖数应与实时统计一致',
      );
    }

    // 真实数据细节：中文名映射、配料原文、null 不写空串。
    final energy = await db.query(
      'nutrient',
      where: 'nutrient_key = ? AND recipe_id = ?',
      whereArgs: <Object?>['Energy', '938169178'],
    );
    expect(energy.single['label_zh'], '能量');
    expect(energy.single['per'], '每份');

    final banana = await db.query(
      'ingredient',
      where: 'recipe_id = ? AND seq = 1',
      whereArgs: <Object?>['938169178'],
    );
    expect(banana.single['raw_zh'], '2根香蕉');
    expect(banana.single['raw_en'], '2 bananas');

    // 冲突角标按 JSON 文本原样落库（M-27.11）。
    final flagged = recipes.firstWhere(
      (raw) =>
          ((raw as Map<String, dynamic>)['conflict_flags'] as List).isNotEmpty,
    ) as Map<String, dynamic>;
    final stored = await db.query(
      'recipe',
      columns: <String>['conflict_flags', 'content_version'],
      where: 'id = ?',
      whereArgs: <Object?>[flagged['id']],
    );
    expect(jsonDecode('${stored.single['conflict_flags']}'),
        flagged['conflict_flags']);
    expect(stored.single['content_version'], fixture.manifest()['version']);

    // 缺失字段落 NULL 而不是空串（total_minutes 有 80 道缺失）。
    final withNulls = recipes.firstWhere(
      (raw) => (raw as Map<String, dynamic>)['total_minutes'] == null,
    ) as Map<String, dynamic>;
    final nullRow = await db.query(
      'recipe',
      columns: <String>['total_minutes', 'notes_html'],
      where: 'id = ?',
      whereArgs: <Object?>[withNulls['id']],
    );
    expect(nullRow.single['total_minutes'], isNull);
    expect(nullRow.single['notes_html'], isNull);
  });

  test('重复加载同一版本：跳过重导，条数不翻倍（幂等）', () async {
    final first = await loader.load();
    expect(first.status, RecipeContentStatus.ready);

    final countsBefore = <String, int>{};
    for (final table in kRecipeContentTables) {
      countsBefore[table] = await rowCount(db, table);
    }
    final bundlesBefore = await db.query('content_bundle');

    final second = await loader.load();

    expect(second.status, RecipeContentStatus.ready);
    expect(second.message, contains('跳过'));
    expect(await rowCount(db, 'content_bundle'), bundlesBefore.length);
    for (final entry in countsBefore.entries) {
      expect(await rowCount(db, entry.key), entry.value, reason: entry.key);
    }
    // 没有重复行：复合主键去重后的行数 == 实际行数。
    final distinct = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM (SELECT recipe_id, tag_id FROM recipe_label GROUP BY recipe_id, tag_id)');
    expect(distinct.first['c'], await rowCount(db, 'recipe_label'));
  });

  test('并发调用单飞：两个调用方拿到同一个 Future，只导入一次', () async {
    final a = loader.load();
    final b = loader.load();
    expect(identical(a, b), isTrue);
    final results = await Future.wait(<Future<RecipeContentLoadResult>>[a, b]);
    expect(results[0].status, RecipeContentStatus.ready);
    expect(await rowCount(db, 'recipe'), 535);
  });

  test('内容包版本变化：重新导入且不产生重复行', () async {
    await loader.load();
    final linksBefore = await rowCount(db, 'recipe_label');

    fixture.editManifest((manifest) => manifest['version'] = '2026.12.29');
    final result = await loader.load();

    expect(result.status, RecipeContentStatus.ready);
    expect(result.bundleVersion, '2026.12.29');
    expect(result.repaired, isFalse);
    expect(await rowCount(db, 'recipe'), 535);
    expect(await rowCount(db, 'recipe_label'), linksBefore);
    // 旧版本行保留（装过哪些版本可追溯），当前激活的是新版本。
    final bundles = await db.query('content_bundle', orderBy: 'version');
    expect(bundles.map((row) => '${row['version']}'),
        containsAll(<String>['2026.12.28', '2026.12.29']));
    expect(
      bundles
          .where((row) => row['is_active'] == 1)
          .map((row) => '${row['version']}'),
      <String>['2026.12.29'],
    );
    // 食谱行的 content_version 跟着新包走（数据字段仍是旧版本 → 记一条告警）。
    final versions = await db.rawQuery(
        'SELECT DISTINCT content_version FROM recipe');
    expect(versions.map((row) => '${row['content_version']}'),
        <String>['2026.12.29']);
    expect(result.warnings.any((w) => w.contains('content_version')), isTrue);
  });

  test('异常流①：改坏一个字节 → 损坏态（错误码明确），修复后恢复 535 道', () async {
    fixture.corruptOneByte('recipes.json');

    final result = await loader.load();

    // 需求 5.1：进入「损坏」态、不展示任何食谱。
    expect(result.status, RecipeContentStatus.corrupted);
    expect(loader.status, RecipeContentStatus.corrupted);
    expect(result.isCorrupted, isTrue);
    expect(result.needsAttention, isTrue);
    // 自愈上限 2 次用尽，给出明确错误码 + 底层原因码。
    expect(result.repairAttempts, kRecipeContentMaxRepairAttempts);
    expect(result.errorCode, RecipeContentErrorCode.repairFailed);
    expect(result.causeCode, RecipeContentErrorCode.checksumMismatch);
    expect(result.message, contains('重装'));
    expect(await rowCount(db, 'recipe'), 0);

    // 点击「修复」后恢复（内置资源包已还原）。
    fixture.restoreFromRepo();
    final repaired = await loader.repair();

    expect(repaired.status, RecipeContentStatus.ready);
    expect(repaired.repaired, isTrue);
    expect(repaired.repairAttempts, 1);
    expect(repaired.recipeCount, 535);
    expect(await rowCount(db, 'recipe'), 535);
    expect(await rowCount(db, 'ingredient'), greaterThan(1000));
  });

  test('异常流②：checksum 不符但有上一版本 → 拒绝加载，旧包继续只读', () async {
    expect((await loader.load()).status, RecipeContentStatus.ready);
    fixture.corruptOneByte('recipes.json');

    final result = await loader.load();

    expect(result.status, RecipeContentStatus.ready);
    expect(result.errorCode, RecipeContentErrorCode.checksumMismatch);
    expect(result.fellBackToPreviousVersion, isTrue);
    expect(result.skipped, isFalse);
    expect(result.bundleVersion, fixture.manifest()['version']);
    // 库一个字节都没动：535 道仍可读，版本仍是旧的。
    expect(result.recipeCount, 535);
    expect(await rowCount(db, 'recipe'), 535);
    final bundles = await db.query('content_bundle');
    expect(bundles, hasLength(1));
    expect(bundles.single['is_active'], 1);
    final versions = await db.rawQuery(
        'SELECT DISTINCT content_version FROM recipe');
    expect(versions.map((row) => '${row['content_version']}'),
        <String>[fixture.manifest()['version'] as String]);
  });

  test('异常流③：recipe_count 与实际条数不符 → 判损坏', () async {
    fixture.editManifest((manifest) => manifest['recipe_count'] = 534);

    final result = await loader.load();

    expect(result.status, RecipeContentStatus.corrupted);
    expect(result.causeCode, RecipeContentErrorCode.recipeCountMismatch);
    expect(result.errorCode, RecipeContentErrorCode.repairFailed);
    expect(await rowCount(db, 'recipe'), 0);
    expect(await rowCount(db, 'recipe_label'), 0);
  });

  test('异常流④：min_app_version 高于当前 App 版本 → 不加载，旧包只读可用', () async {
    expect((await loader.load()).status, RecipeContentStatus.ready);
    fixture.editManifest((manifest) => manifest['min_app_version'] = '99.0.0');

    final result = await loader.load();

    expect(result.status, RecipeContentStatus.ready);
    expect(result.errorCode, RecipeContentErrorCode.minAppVersionTooHigh);
    expect(result.skipped, isTrue);
    expect(result.fellBackToPreviousVersion, isTrue);
    expect(result.recipeCount, 535);
    expect(result.message, contains('99.0.0'));
    // 没有重新导入：仍然是旧版本那一份数据。
    expect(await rowCount(db, 'recipe'), 535);
    final bundles = await db.query('content_bundle');
    expect(bundles, hasLength(1));
    expect(bundles.single['version'], fixture.manifest()['version']);
    expect(bundles.single['min_app_version'], '0.3.0');
  });

  test('异常流⑤：min_app_version 过高且库里没有旧包 → 未安装 + 明确错误码', () async {
    fixture.editManifest((manifest) => manifest['min_app_version'] = '9.9.9');

    final result = await loader.load();

    expect(result.status, RecipeContentStatus.notInstalled);
    expect(result.errorCode, RecipeContentErrorCode.minAppVersionTooHigh);
    expect(result.skipped, isTrue);
    expect(result.recipeCount, 0);
    expect(await rowCount(db, 'recipe'), 0);
    expect(await rowCount(db, 'content_bundle'), 0);
  });

  test('离线硬要求：加载全程不发任何网络请求（HttpOverrides 一票否决）', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = _NetworkForbidden();
    addTearDown(() => HttpOverrides.global = previous);

    final result = await loader.load();

    expect(result.status, RecipeContentStatus.ready);
    expect(result.recipeCount, 535);
  });

  test('生产路径：默认 RecipeAssetSource.assets() 从 rootBundle 读到内置包', () async {
    // 不注入目录、不注入 bundle：走的就是 App 里的默认构造路径，
    // 同时验证 pubspec.yaml 的 assets 声明真的把内容包打进去了。
    final assetLoader = RecipeContentLoader(database: db);
    final result = await assetLoader.load();

    expect(result.status, RecipeContentStatus.ready);
    expect(result.errorCode, RecipeContentErrorCode.none);
    expect(result.recipeCount, 535);
    expect(result.bundleVersion, fixture.manifest()['version']);
    expect(await rowCount(db, 'recipe'), 535);
    expect(await rowCount(db, 'label'), 53);
  });

  test('常量与 pubspec 的 App 版本一致（min_app_version 判定不漂移）', () async {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml 缺少 version');
    expect(kRecipeContentDefaultAppVersion, match!.group(1));
  });

  group('版本比较', () {
    test('点分数字逐段比较', () {
      expect(compareAppVersions('0.3.0', '0.3.0'), 0);
      expect(compareAppVersions('0.3.1', '0.3.0'), greaterThan(0));
      expect(compareAppVersions('0.3.0', '0.3.1'), lessThan(0));
      expect(compareAppVersions('0.10.0', '0.9.0'), greaterThan(0));
      expect(compareAppVersions('2026.12.28', '2026.12.29'), lessThan(0));
      // 构建号忽略；空段按 0。
      expect(compareAppVersions('0.3.0+1', '0.3.0'), 0);
      expect(compareAppVersions('0.3', '0.3.0'), 0);
    });
  });

  test('门面 RecipeLibrary：bootstrap 并发单飞，状态可判定', () async {
    RecipeLibrary.instance.useLoader(loader);
    final a = RecipeLibrary.instance.bootstrap();
    final b = RecipeLibrary.instance.bootstrap();
    expect(identical(a, b), isTrue);

    final result = await a;
    expect(result.status, RecipeContentStatus.ready);
    expect(RecipeLibrary.instance.status, RecipeContentStatus.ready);
    expect(RecipeLibrary.instance.lastResult, same(result));
    expect(RecipeLibrary.instance.currentAppVersion, '0.3.0');
  });
}
