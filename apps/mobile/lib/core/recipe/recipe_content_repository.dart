import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../db/local_db.dart';
import 'recipe_content_status.dart';
import '../recipe_query/recipe_models.dart';
import '../recipe_query/recipe_query.dart';

export '../recipe_query/recipe_models.dart'
    show
        kRecipeUnknownSourceLabel,
        RecipeConflictFlag,
        RecipeDetail,
        RecipeIngredient,
        RecipeLabelBook,
        RecipeLabelCategory,
        RecipeLabelEntry,
        RecipeNutrient,
        RecipeNutrientBook,
        RecipeNutrientItem,
        RecipeSourceCount,
        RecipeStep;

/// M-27 内容表的**只读**查询仓储（任务 A2/A3 的读侧）。
///
/// 分工与边界：
/// - 本层只负责「数据库行 → 读模型」，**不重写筛选与搜索口径**：筛选/搜索的
///   纯函数在 `lib/core/recipe_query/recipe_query.dart`，模型在
///   `lib/core/recipe_query/recipe_models.dart`（本文件把这两者再导出一次，
///   UI 引一个文件就够）。
/// - 详情 / 字典返回**内容包同结构的 Map**（`loadXxxBundleView`），因此
///   `RecipeDetail.fromBundle` / `RecipeLabelBook.fromBundle` /
///   `RecipeNutrientBook.fromBundle` 既能吃内容包 JSON，也能吃库里读出来的行，
///   模型与 UI 不需要为「数据来自资产包还是本地库」分叉。
/// - 只读：不写库、不建用户数据、不联网。库未就绪（未安装 / 损坏）时返回空集合
///   或 null，UI 按内容包状态机展示，而不是异常页。
class RecipeContentRepository {
  RecipeContentRepository({Database? database}) : _dbOverride = database;

  /// 测试可注入 Database，生产走 LocalDb。
  final Database? _dbOverride;

  /// 建表只在本实例生命周期内做一次（幂等）。
  Future<void>? _schemaReady;

  /// 读接口：首次访问时幂等建表，避免「内容页比 bootstrap 更早打开」时
  /// 直接抛 `no such table`。建表失败不缓存，下次调用可重试。
  Future<Database> get _db async {
    final db = _dbOverride ?? await LocalDb.instance.database;
    final pending = _schemaReady;
    if (pending == null) {
      try {
        final ensuring = LocalDb.instance.ensureRecipeContentTables(db);
        _schemaReady = ensuring;
        await ensuring;
      } catch (_) {
        _schemaReady = null;
        rethrow;
      }
    } else {
      await pending;
    }
    return db;
  }

  /// 当前激活的内容包版本；未就绪返回 null。
  Future<String?> activeBundleVersion() async {
    final db = await _db;
    final rows = await db.query(
      'content_bundle',
      columns: <String>['version'],
      where: 'is_active = 1',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return '${rows.first['version']}';
  }

  /// 内容是否可读（有激活内容包且有食谱行）。
  Future<bool> isReady() async {
    if (await activeBundleVersion() == null) return false;
    final db = await _db;
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM recipe');
    return ((rows.first['c'] as num?)?.toInt() ?? 0) > 0;
  }

  /// 全部食谱的**检索视图**（列表 / 筛选 / 搜索共用）。
  ///
  /// 顺序与内容包一致：`name_zh` 升序、同名按 id（需求 5.3「默认按中文名排序」）。
  Future<List<RecipeQueryDoc>> loadRecipeQueryDocs() async {
    final db = await _db;
    final recipeRows = await db.query(
      'recipe',
      // 列表卡片需要的列必须显式列出——这里曾是 ['id','name_zh','name_en']，
      // 导致 imageUrl / totalMinutes / servings / hasConflict 全部为 null：
      // 真机上表现为一张图都不显示、时长全是「时长未知」、冲突角标失效。
      columns: <String>[
        'id',
        'name_zh',
        'name_en',
        'servings',
        'total_minutes',
        'image_url',
        'source_name',
        'provider',
        'source_url',
        'conflict_flags',
      ],
      orderBy: 'name_zh ASC, id ASC',
    );
    if (recipeRows.isEmpty) return const <RecipeQueryDoc>[];

    final tagsByRecipe = await _tagsByRecipe(db);
    final ingredientsByRecipe = await _ingredientsByRecipe(db);

    final docs = <RecipeQueryDoc>[];
    for (final row in recipeRows) {
      final id = '${row['id']}';
      final ingredients =
          ingredientsByRecipe[id] ?? const <_IngredientTexts>[];
      docs.add(
        RecipeQueryDoc(
          id: id,
          nameZh: '${row['name_zh']}',
          nameEn: '${row['name_en']}',
          labelIds: tagsByRecipe[id] ?? const <String>[],
          ingredientsZh: <String>[
            for (final item in ingredients)
              if (item.zh.trim().isNotEmpty) item.zh
          ],
          ingredientsEn: <String>[
            for (final item in ingredients)
              if (item.en.trim().isNotEmpty) item.en
          ],
          // 列表卡片需要的展示字段。**漏掉任何一个都会在真机上静默降级**：
          // 没有 imageUrl 就一张图都不显示、没有 totalMinutes 就全是「时长未知」、
          // 没有 hasConflict 则 M-27.11 的角标在列表里完全失效。
          // （真机集成测试 V5 抓到过这个漏映射。）
          servings: _num(row['servings']),
          totalMinutes: _num(row['total_minutes']),
          imageUrl: _text(row['image_url']),
          sourceName: _text(row['source_name']),
          provider: _text(row['provider']),
          sourceUrl: _text(row['source_url']),
          hasConflict: _hasConflictFlag(row['conflict_flags']),
        ),
      );
    }
    return docs;
  }

  /// 单道食谱详情（需求 5.6）。id 不存在返回 null。
  Future<RecipeDetail?> loadRecipeDetail(String id) async {
    final view = await loadRecipeBundleView(id);
    return view == null ? null : RecipeDetail.fromBundle(view);
  }

  /// 单道食谱的**内容包同结构 Map**（可直接喂 `RecipeDetail.fromBundle`）。
  ///
  /// 键名与 `assets/recipe/recipes.json` 的单个元素一致：
  /// 配料 `{quantity, unit, grams, text, text_zh}`、步骤 `{text_zh, text_en}`、
  /// 营养 `{key: {value, unit}}`、角标 `{tag_id, level, evidence}`。
  Future<Map<String, dynamic>?> loadRecipeBundleView(String id) async {
    final db = await _db;
    final rows = await db.query(
      'recipe',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;

    final ingredients = await db.query(
      'ingredient',
      where: 'recipe_id = ?',
      whereArgs: <Object?>[id],
      orderBy: 'seq ASC',
    );
    final steps = await db.query(
      'step',
      where: 'recipe_id = ?',
      whereArgs: <Object?>[id],
      orderBy: 'seq ASC',
    );
    final nutrients = await db.query(
      'nutrient',
      where: 'recipe_id = ?',
      whereArgs: <Object?>[id],
    );
    // 营养按 key 聚合成内容包同结构的对象（源数据就是 {key: {value, unit}}）。
    final nutrientMap = <String, dynamic>{};
    for (final item in nutrients) {
      final key = '${item['nutrient_key']}';
      nutrientMap[key] = <String, dynamic>{
        'value': item['value'],
        'unit': item['unit'],
      };
    }

    return <String, dynamic>{
      'id': row['id'],
      'name_zh': row['name_zh'],
      'name_en': row['name_en'],
      'slug': row['slug'],
      'source_url': row['source_url'],
      'servings': row['servings'],
      'total_minutes': row['total_minutes'],
      'image_url': row['image_url'],
      // image_local 由图片缓存层回填（本层不碰图片）。
      'image_local': row['image_local'],
      'source_name': row['source_name'],
      'provider': row['provider'],
      'notes_html': row['notes_html'],
      'notes_zh': row['notes_zh'],
      'label_count': row['label_count'],
      'label_ids': await _orderedTags(db, id),
      'conflict_flags': decodeConflictFlags(row['conflict_flags']),
      'content_version': row['content_version'],
      'ingredients': <Map<String, dynamic>>[
        for (final item in ingredients)
          <String, dynamic>{
            'quantity': item['quantity'],
            'unit': item['unit_raw'],
            'grams': item['grams'],
            'text': item['raw_en'],
            'text_zh': item['raw_zh'],
          },
      ],
      'steps': <Map<String, dynamic>>[
        for (final item in steps)
          <String, dynamic>{
            'text_zh': item['text_zh'],
            'text_en': item['text_en'],
          },
      ],
      'nutrients': nutrientMap,
    };
  }

  /// 标签字典（需求 5.2）：6 类 + 53 项，类与类内都已排好序。
  Future<RecipeLabelBook> loadLabelBook() async =>
      RecipeLabelBook.fromBundle(await loadLabelsBundleView());

  /// 标签字典的**内容包同结构 Map**（可直接喂 `RecipeLabelBook.fromBundle`）。
  ///
  /// 注意 `in_source_filter` 输出 **bool**（模型按 `== true` 判定），
  /// 库里是 0/1 整数。
  Future<Map<String, dynamic>> loadLabelsBundleView() async {
    final db = await _db;
    final categoryRows = await db.query(
      'label_category',
      orderBy: 'sort_order ASC, category_id ASC',
    );
    final labelRows = await db.query(
      'label',
      orderBy: 'category_id ASC, sort_order ASC, tag_id ASC',
    );
    return <String, dynamic>{
      'categories': <Map<String, dynamic>>[
        for (final row in categoryRows)
          <String, dynamic>{
            'id': row['category_id'],
            'zh': row['category_zh'],
            'en': row['category_en'],
            'sort_order': row['sort_order'],
          },
      ],
      'labels': <Map<String, dynamic>>[
        for (final row in labelRows)
          <String, dynamic>{
            'tag_id': row['tag_id'],
            'category_id': row['category_id'],
            'zh': row['label_zh'],
            'en': row['label_en'],
            'explainer_zh': row['explainer_zh'],
            'polarity': row['polarity'],
            'recipe_count': row['recipe_count'],
            'sort_order': row['sort_order'],
            'in_source_filter': (row['in_source_filter'] as num?)?.toInt() == 1,
          },
      ],
    };
  }

  /// 营养字典（需求 5.6）：27 项，含覆盖率与是否默认展示。
  Future<RecipeNutrientBook> loadNutrientBook() async =>
      RecipeNutrientBook.fromBundle(await loadNutrientsBundleView());

  /// 营养字典的**内容包同结构 Map**（可直接喂 `RecipeNutrientBook.fromBundle`）。
  ///
  /// 顺序按内容包给定（前 12 项即默认展示项）。
  Future<Map<String, dynamic>> loadNutrientsBundleView() async {
    final db = await _db;
    final rows = await db.query(
      'nutrients_zh',
      orderBy: 'sort_order ASC, nutrient_key ASC',
    );
    return <String, dynamic>{
      'per': kRecipeDefaultPer,
      'items': <Map<String, dynamic>>[
        for (final row in rows)
          <String, dynamic>{
            'key': row['nutrient_key'],
            'zh': row['label_zh'],
            'unit': row['unit'],
            'coverage': row['coverage'],
            'count': row['recipe_count'],
            'default': (row['is_default'] as num?)?.toInt() == 1,
          },
      ],
    };
  }

  /// 按某列聚合食谱数（来源 / 提供方分布，需求 6.2）。
  ///
  /// 空值归到 [kRecipeUnknownSourceLabel]；按数量降序、同名升序，保证可复现。
  /// 用 SQL 直接聚合（需求 5.4 字段规则：535 条规模不需要预计算表）。
  Future<List<RecipeSourceCount>> _groupedCounts(String column) async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT COALESCE(NULLIF(TRIM($column), \'\'), ?) AS name, '
      'COUNT(*) AS c FROM recipe GROUP BY name ORDER BY c DESC, name ASC',
      <Object?>[kRecipeUnknownSourceLabel],
    );
    return <RecipeSourceCount>[
      for (final row in rows)
        RecipeSourceCount(
          name: '${row['name']}',
          count: (row['c'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  /// 内容来源分布（需求 6.2）。
  Future<List<RecipeSourceCount>> loadSourceDistribution() =>
      _groupedCounts('source_name');

  /// 提供方分布（需求 6.2）。
  Future<List<RecipeSourceCount>> loadProviderDistribution() =>
      _groupedCounts('provider');
  /// 某道食谱的标签 ID：分类顺序 → 类内顺序 → tag_id（详情页标签片的展示顺序）。
  Future<List<String>> _orderedTags(Database db, String recipeId) async {
    final rows = await db.rawQuery(
      '''
        SELECT rl.tag_id AS tag_id
        FROM recipe_label rl
        LEFT JOIN label l ON l.tag_id = rl.tag_id
        LEFT JOIN label_category c ON c.category_id = l.category_id
        WHERE rl.recipe_id = ?
        ORDER BY COALESCE(c.sort_order, 9999), COALESCE(l.sort_order, 9999), rl.tag_id
      ''',
      <Object?>[recipeId],
    );
    return <String>[for (final row in rows) '${row['tag_id']}'];
  }

  Future<Map<String, List<String>>> _tagsByRecipe(Database db) async {
    final rows = await db.rawQuery(
      '''
        SELECT rl.recipe_id AS recipe_id, rl.tag_id AS tag_id
        FROM recipe_label rl
        LEFT JOIN label l ON l.tag_id = rl.tag_id
        LEFT JOIN label_category c ON c.category_id = l.category_id
        ORDER BY rl.recipe_id, COALESCE(c.sort_order, 9999),
                 COALESCE(l.sort_order, 9999), rl.tag_id
      ''',
    );
    final out = <String, List<String>>{};
    for (final row in rows) {
      (out['${row['recipe_id']}'] ??= <String>[]).add('${row['tag_id']}');
    }
    return out;
  }

  Future<Map<String, List<_IngredientTexts>>> _ingredientsByRecipe(
    Database db,
  ) async {
    final rows = await db.query(
      'ingredient',
      columns: <String>['recipe_id', 'raw_zh', 'raw_en'],
      orderBy: 'recipe_id ASC, seq ASC',
    );
    final out = <String, List<_IngredientTexts>>{};
    for (final row in rows) {
      (out['${row['recipe_id']}'] ??= <_IngredientTexts>[]).add(
        _IngredientTexts(zh: '${row['raw_zh']}', en: '${row['raw_en']}'),
      );
    }
    return out;
  }
}

/// 空串/空白统一转 null（与内容包「空值即缺失」的语义一致）。
String? _text(Object? value) {
  if (value == null) return null;
  if (value is! String) return value.toString();
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// 数值列转 num；null / 空串返回 null。
num? _num(Object? value) {
  if (value == null) return null;
  if (value is num) return value;
  if (value is String) return num.tryParse(value.trim());
  return null;
}

/// `conflict_flags` 在库里是 JSON 文本（默认 `'[]'`）；非空数组才算带角标。
bool _hasConflictFlag(Object? raw) {
  if (raw is! String) return false;
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed == '[]') return false;
  return trimmed.length > 2;
}

class _IngredientTexts {
  const _IngredientTexts({required this.zh, required this.en});

  final String zh;
  final String en;
}

/// 冲突角标按 JSON 文本存库（数据字典：`recipe.conflict_flags` TEXT）。
///
/// 解析失败不抛：宁可少提示，也不能让详情页崩（需求 5.8「宁可少提示」）。
List<Map<String, dynamic>> decodeConflictFlags(Object? raw) {
  if (raw == null) return const <Map<String, dynamic>>[];
  Object? decoded;
  try {
    decoded = jsonDecode('$raw');
  } catch (_) {
    return const <Map<String, dynamic>>[];
  }
  if (decoded is! List) return const <Map<String, dynamic>>[];
  final out = <Map<String, dynamic>>[];
  for (final item in decoded) {
    if (item is Map) {
      out.add(<String, dynamic>{
        for (final entry in item.entries) '${entry.key}': entry.value,
      });
    }
  }
  return out;
}
