// M-27 三条端到端旅程（需求 7.2）的**集成**验收：真实内容包 → 加载器 → 本地库 → 仓储 → 纯函数。
//
// 与单元测试的区别：这里走的是「真数据 + 真建表 + 真导入 + 真查询」全链路，
// 覆盖加载器与仓储之间的接缝（单元测试各自 mock 掉的那一段）。
//
// 诚实边界：仍是 ffi 明文临时库、无真机/无断网开关；「断网」由 HttpOverrides
// 一票否决来证明加载过程不联网。真机首启与加密库行为未在此覆盖。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe/recipe_asset_source.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_repository.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'recipe_support/content_fixture.dart';

/// 任何网络访问都算失败：M-27 是离线字典。
class _NetworkForbidden extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('M-27 内容链路发起了网络请求（离线是硬要求）');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeContentFixture fixture;
  late Database db;
  late RecipeContentLoader loader;
  late RecipeContentRepository repository;

  setUp(() async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = _NetworkForbidden();
    addTearDown(() => HttpOverrides.global = previous);

    fixture = await RecipeContentFixture.create(name: 'recipe_journey');
    db = await openContentTestDb('recipe_journey');
    loader = RecipeContentLoader(
      database: db,
      source: RecipeAssetSource.directory(fixture.root),
    );
    repository = RecipeContentRepository(database: db);
    addTearDown(() async {
      await db.close();
      await databaseFactoryFfi.deleteDatabase(db.path);
      await fixture.dispose();
    });
  });

  test('旅程 1：断网 → 打开食谱 → 按分类浏览 → 点开一道 → 看做法', () async {
    final result = await loader.load();
    expect(result.status, RecipeContentStatus.ready);

    final docs = await repository.loadRecipeQueryDocs();
    expect(docs.length, 535);

    // 「按分类浏览」：6 类目录都在，且每类都有标签。
    final book = await repository.loadLabelBook();
    expect(book.categories.length, 6);
    for (final category in book.categories) {
      expect(book.labelsOf(category.id), isNotEmpty);
    }

    // 「点开一道 → 看做法」：配料与步骤都非空。
    final detail = await repository.loadRecipeDetail(docs.first.id);
    expect(detail, isNotNull);
    expect(detail!.nameZh, isNotEmpty);
    expect(detail.ingredients, isNotEmpty);
    expect(detail.steps, isNotEmpty);
    for (final step in detail.steps) {
      expect(step.displayText, isNotEmpty);
    }
  });

  test('旅程 2：选「发作期友好」+「汤」→ 移除一个条件 → 结果变多', () async {
    await loader.load();
    final docs = await repository.loadRecipeQueryDocs();

    final both = <String, Set<String>>{
      'advanced': <String>{'is_flare_friendly'},
      'course': <String>{'is_soup'},
    };
    expect(countRecipeFilter(docs, both), 6);

    // 移除「汤」→ 只剩发作期友好，结果必须变多（需求 5.4 验收第 5 条）。
    final flareOnly = recipeFilterWithoutTag(both, 'course', 'is_soup');
    expect(countRecipeFilter(docs, flareOnly), 269);
    expect(
      countRecipeFilter(docs, flareOnly),
      greaterThan(countRecipeFilter(docs, both)),
    );

    // 同一组条件的全局 OR 口径。
    expect(countRecipeFilter(docs, both, globalOr: true), 275);

    // 0 结果时给得出可执行的放宽方案。
    final empty = <String, Set<String>>{
      'advanced': <String>{'is_flare_friendly'},
      'course': <String>{'is_soup'},
      'exclusion': <String>{'is_fat_free'},
    };
    final relaxations = recipeFilterRelaxations(docs, empty);
    expect(relaxations, isNotEmpty);
    for (var i = 1; i < relaxations.length; i++) {
      expect(
        relaxations[i].count,
        lessThanOrEqualTo(relaxations[i - 1].count),
      );
    }
  });

  test('旅程 3：搜「鸡」→ 配料命中标注 → 打开详情 → 跳原文', () async {
    await loader.load();
    final docs = await repository.loadRecipeQueryDocs();

    final hits = searchRecipes(docs, '鸡');
    expect(hits, isNotEmpty);

    // 必须存在「只命中配料」的结果，且带标注（需求 5.5 主流程第 3 条）。
    final annotated =
        hits.where((hit) => hit.ingredientOnly).toList();
    expect(annotated, isNotEmpty);
    expect(annotated.first.matchLabel, startsWith('匹配配料：'));

    // 打开该结果的详情，原文链接必须可用（需求 5.6 验收）。
    final detail =
        await repository.loadRecipeDetail(annotated.first.doc.id);
    expect(detail, isNotNull);
    expect(detail!.sourceUrl, isNotNull);
    expect(detail.sourceUrl, contains('/recipe/'));
  });

  test('整条链路不产生任何用户数据表（需求 0.3 硬约束）', () async {
    await loader.load();
    final tables = await tableNames(db);

    final userData = tables
        .where((name) => kUserDataTablePattern.hasMatch(name))
        .toList();
    expect(
      userData,
      isEmpty,
      reason: 'M-27 是只读字典，不得出现收藏/最近查看/筛选历史等用户表',
    );

    // 9 张内容表都在。
    for (final name in <String>[
      'content_bundle',
      'recipe',
      'label_category',
      'label',
      'recipe_label',
      'ingredient',
      'step',
      'nutrient',
      'nutrients_zh',
    ]) {
      expect(tables, contains(name));
    }
  });

  test('需求 6.2：来源与提供方分布与内容包逐条一致', () async {
    await loader.load();

    final sources = await repository.loadSourceDistribution();
    final bySource = <String, int>{
      for (final item in sources) item.name: item.count,
    };
    expect(bySource['EDAMAM'], 430);
    expect(bySource['MODULIFE'], 87);
    expect(bySource['ASPEIN'], 10);
    expect(bySource[kRecipeUnknownSourceLabel], 8);
    expect(sources.fold<int>(0, (a, b) => a + b.count), 535);

    final providers = await repository.loadProviderDistribution();
    final byProvider = <String, int>{
      for (final item in providers) item.name: item.count,
    };
    expect(byProvider['Nestle'], 527);
    expect(byProvider['Foundation'], 8);

    // 排序可复现：数量降序。
    for (var i = 1; i < sources.length; i++) {
      expect(
        sources[i].count,
        lessThanOrEqualTo(sources[i - 1].count),
      );
    }
  });

  test('同标签相关食谱在真链路上可复现（M-27.7）', () async {
    await loader.load();
    final docs = await repository.loadRecipeQueryDocs();

    final first = relatedRecipes(docs, '1');
    final second = relatedRecipes(docs, '1');
    expect(first.map((hit) => hit.doc.id).toList(),
        second.map((hit) => hit.doc.id).toList());
    expect(first.length, 6);
    for (final hit in first) {
      expect(hit.sharedLabelCount, greaterThanOrEqualTo(1));
    }
  });
}
