import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe/recipe_asset_source.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_repository.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'recipe_support/content_fixture.dart';

/// M-27 读侧验收：内容表 → 读模型（喂给 UI 与筛选/搜索纯函数层）。
///
/// 全部用真实内容包（535 道 / 53 标签 / 27 营养）与真实读模型，
/// 并与 `recipes.json` / `labels.json` / `nutrients_zh.json` 原始数据逐条比对。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeContentFixture fixture;
  late Database db;
  late RecipeContentLoader loader;
  late RecipeContentRepository repository;
  late List<dynamic> rawRecipes;
  late Map<String, dynamic> rawLabels;
  late Map<String, dynamic> rawNutrients;

  setUp(() async {
    fixture = await RecipeContentFixture.create();
    db = await openContentTestDb('recipe_repo');
    rawRecipes = fixture.recipes();
    rawLabels = jsonDecode(fixture.file('labels.json').readAsStringSync())
        as Map<String, dynamic>;
    rawNutrients =
        jsonDecode(fixture.file('nutrients_zh.json').readAsStringSync())
            as Map<String, dynamic>;

    // 先用真实内容包把库填满（加载器本身有独立测试覆盖）。
    loader = RecipeContentLoader(
      database: db,
      source: RecipeAssetSource.directory(fixture.root),
    );
    expect((await loader.load()).recipeCount, 535);
    repository = RecipeContentRepository(database: db);
    addTearDown(() async {
      await db.close();
      await databaseFactoryFfi.deleteDatabase(db.path);
      await fixture.dispose();
    });
  });

  test('isReady / activeBundleVersion 反映内容包状态', () async {
    expect(await repository.isReady(), isTrue);
    expect(await repository.activeBundleVersion(),
        rawLabels['version'] ?? fixture.manifest()['version']);
  });

  // 评审 S3：原断言拿 manifest 版本与 labels.json 版本比对，而两者同值，
  // 无法区分「仓储读的是 content_bundle 还是 labels.json」。这里把 manifest
  // 版本改成唯一值再重导：若仓储读的是 labels.json，就会拿回旧值。
  test('activeBundleVersion 来自 manifest 的 content_bundle，不是 labels.json',
      () async {
    fixture.editManifest((m) => m['version'] = '9999.01.01');
    final again = await loader.load();
    expect(again.status, RecipeContentStatus.ready);

    expect(await repository.activeBundleVersion(), '9999.01.01');
    // labels.json 自身的 version 没变 → 上面的值不可能来自它。
    expect(rawLabels['version'], isNot('9999.01.01'));
  });

  test('检索视图：535 道、顺序与内容包一致，标签与配料逐条对齐', () async {
    final docs = await repository.loadRecipeQueryDocs();

    expect(docs, hasLength(535));
    // 顺序 = 内容包顺序（name_zh 升序、同名按 id）。
    expect(
      docs.map((doc) => doc.id).toList(),
      rawRecipes
          .map((raw) => '${(raw as Map<String, dynamic>)['id']}')
          .toList(),
    );

    // 抽 25 道逐条比对：标签集合、标签数、中英配料文本。
    for (var i = 0; i < rawRecipes.length; i += 21) {
      final raw = rawRecipes[i] as Map<String, dynamic>;
      final doc = docs[i];
      expect(doc.id, '${raw['id']}');
      expect(doc.nameZh, raw['name_zh']);
      expect(doc.nameEn, raw['name_en']);
      expect(
        doc.labelIds.toSet(),
        (raw['label_ids'] as List).map((e) => '$e').toSet(),
        reason: '${raw['id']} 标签集合应一致',
      );
      expect(doc.labelCount, raw['label_count']);

      final rawIngredients = raw['ingredients'] as List;
      expect(
        doc.ingredientsZh,
        <String>[
          for (final item in rawIngredients)
            if ('${(item as Map)['text_zh'] ?? ''}'.trim().isNotEmpty)
              '${item['text_zh']}'.trim()
        ],
      );
      expect(
        doc.ingredientsEn,
        <String>[
          for (final item in rawIngredients)
            if ('${(item as Map)['text'] ?? ''}'.trim().isNotEmpty)
              '${item['text']}'.trim()
        ],
      );
    }
  });

  test('检索视图可直接喂筛选/搜索纯函数层（不重写口径）', () async {
    final docs = await repository.loadRecipeQueryDocs();

    // 单标签筛选：结果数 == 该标签的真实覆盖数。
    final selection = <String, Set<String>>{
      'meal': <String>{'is_breakfast'},
    };
    final filtered = applyRecipeFilter(docs, selection);
    final expected = rawRecipes
        .where((raw) => ((raw as Map<String, dynamic>)['label_ids'] as List)
            .contains('is_breakfast'))
        .length;
    expect(filtered, hasLength(expected));
    expect(countRecipeFilter(docs, selection), expected);
    expect(filtered.every((doc) => doc.hasLabel('is_breakfast')), isTrue);

    // 类内 OR：早餐或午餐。
    final orSelection = <String, Set<String>>{
      'meal': <String>{'is_breakfast', 'is_lunch'},
    };
    expect(
      countRecipeFilter(docs, orSelection),
      rawRecipes
          .where((raw) => ((raw as Map<String, dynamic>)['label_ids'] as List)
              .any((t) => t == 'is_breakfast' || t == 'is_lunch'))
          .length,
    );

    // 搜索：真实菜名能搜到，且返回命中标注。
    final hits = searchRecipes(docs, '香蕉');
    expect(hits, isNotEmpty);
    expect(hits.first.doc.nameZh, contains('香蕉'));
    final ingredientOnly = searchRecipes(docs, 'honey');
    expect(ingredientOnly, isNotEmpty);
    expect(ingredientOnly.any((hit) => hit.ingredientOnly), isTrue);
    expect(ingredientOnly.firstWhere((h) => h.ingredientOnly).matchLabel,
        startsWith('匹配配料：'));

    // 无结果推荐：3 道高覆盖食谱。
    expect(recommendedRecipes(docs), hasLength(3));
  });

  test('标签字典：6 类 53 项，顺序 / 覆盖数 / 白话说明 / 极性逐条对齐', () async {
    final book = await repository.loadLabelBook();

    expect(book.categories, hasLength(6));
    expect(book.labels, hasLength(53));
    expect(
      book.categories.map((c) => c.id).toList(),
      (rawLabels['categories'] as List)
          .map((c) => '${(c as Map)['id']}')
          .toList(),
    );
    // 类按 sort_order 升序（10/20/30/40/50/60）。
    final orders = book.categories.map((c) => c.sortOrder).toList();
    expect(orders, <int>[10, 20, 30, 40, 50, 60]);

    final rawByTag = <String, Map<String, dynamic>>{
      for (final raw in rawLabels['labels'] as List)
        '${(raw as Map<String, dynamic>)['tag_id']}': raw,
    };
    expect(rawByTag, hasLength(53));
    for (final label in book.labels) {
      final raw = rawByTag[label.tagId]!;
      expect(label.zh, raw['zh']);
      expect(label.en, raw['en']);
      expect(label.categoryId, raw['category_id']);
      expect(label.explainerZh, raw['explainer_zh']);
      expect(label.polarity, raw['polarity']);
      expect(label.recipeCount, raw['recipe_count']);
      expect(label.sortOrder, raw['sort_order']);
      // 模型按 `== true` 判定，库里是 0/1：必须输出真 bool。
      expect(label.inSourceFilter, raw['in_source_filter']);
      expect(label.explainerZh.trim(), isNotEmpty);
    }

    // 需求 5.2：排除类 20 项，类内按 sort_order。
    expect(book.labelsOf('exclusion'), hasLength(20));
    final exclusion = book.labelsOf('exclusion');
    expect(
      exclusion.map((l) => l.sortOrder).toList(),
      <int>[...exclusion.map((l) => l.sortOrder)]..sort(),
    );
    expect(book.byTagId('is_breakfast')?.zh, '早餐');
    expect(book.byTagId('is_breakfast')?.isExclusion, isFalse);
    expect(book.byTagId('is_dairy_free')?.isExclusion, isTrue);
    // 覆盖 0 道的标签置灰口径（真实数据里没有，但口径要可判定）。
    expect(book.labels.every((l) => !l.isEmpty), isTrue);
  });

  test('详情：字段与内容包逐条一致（含冲突角标、缺失字段为 null）', () async {
    final raw = rawRecipes.firstWhere(
      (item) => '${(item as Map)['id']}' == '938169178',
    ) as Map<String, dynamic>;
    final detail = await repository.loadRecipeDetail('938169178');

    expect(detail, isNotNull);
    expect(detail!.id, '938169178');
    expect(detail.nameZh, raw['name_zh']);
    expect(detail.nameEn, raw['name_en']);
    expect(detail.slug, raw['slug']);
    expect(detail.sourceUrl, raw['source_url']);
    expect(detail.servings, raw['servings']);
    expect(detail.totalMinutes, raw['total_minutes']);
    expect(detail.labelIds, hasLength(raw['label_count'] as int));
    expect(detail.labelIds.toSet(),
        (raw['label_ids'] as List).map((e) => '$e').toSet());
    expect(detail.contentVersion, raw['content_version']);

    // 配料：条数、原文、缺失单位落 null（`<unit>` 占位符如实保留，由模型判断能否拼接）。
    final rawIngredients = raw['ingredients'] as List;
    expect(detail.ingredients, hasLength(rawIngredients.length));
    expect(detail.ingredients.first.textZh, '2根香蕉');
    expect(detail.ingredients.first.text, '2 bananas');
    expect(detail.ingredients.first.quantity, 2);
    expect(detail.ingredients.first.unit, '<unit>');
    expect(detail.ingredients.first.hasUsableAmount, isFalse);
    expect(detail.ingredients.first.amountLabel, '');

    // 步骤：中英一一对应。
    final rawSteps = raw['steps'] as List;
    expect(detail.steps, hasLength(rawSteps.length));
    for (var i = 0; i < rawSteps.length; i++) {
      expect(detail.steps[i].textZh, (rawSteps[i] as Map)['text_zh']);
      expect(detail.steps[i].textEn, rawSteps[i]['text_en']);
    }

    // 营养：键与数值一致，中文名来自 nutrients_zh。
    final rawNutrients = raw['nutrients'] as Map;
    expect(detail.nutrients, hasLength(rawNutrients.length));
    final energy = detail.nutrients.firstWhere((n) => n.key == 'Energy');
    expect(energy.value, (rawNutrients['Energy'] as Map)['value']);
    expect(energy.unit, (rawNutrients['Energy'] as Map)['unit']);
    expect(energy.valueLabel, isNotEmpty);

    // 冲突角标：该菜无冲突 → 空数组（而不是 null / 崩）。
    expect(detail.conflictFlags, isEmpty);
    expect(detail.notesHtml, isNull);
    expect(detail.notesDisplay, isNull);

    // 不存在的 id 返回 null（UI 走空态，不是异常）。
    expect(await repository.loadRecipeDetail('not-exist'), isNull);
  });

  test('详情：有冲突角标的菜能读出 tag_id / level / evidence', () async {
    final raw = rawRecipes.firstWhere(
      (item) =>
          ((item as Map<String, dynamic>)['conflict_flags'] as List).isNotEmpty,
    ) as Map<String, dynamic>;
    final detail = await repository.loadRecipeDetail('${raw['id']}');

    expect(detail, isNotNull);
    expect(detail!.conflictFlags,
        hasLength((raw['conflict_flags'] as List).length));
    final rawFlag =
        (raw['conflict_flags'] as List).first as Map<String, dynamic>;
    final flag = detail.conflictFlags.first;
    expect(flag.tagId, rawFlag['tag_id']);
    expect(flag.level, rawFlag['level']);
    expect(flag.evidence, rawFlag['evidence']);
    // 需求 5.8：角标带证据，UI 能展示「为什么提示」。
    expect(flag.evidence, isNotEmpty);
    expect(flag.tagId, startsWith('is_'));
  });

  test('详情：备注 HTML 与「超过 1 天」口径（需求 5.6）', () async {
    final html = rawRecipes.firstWhere(
      (item) {
        final notes = (item as Map<String, dynamic>)['notes_html'];
        return notes is String && RegExp(r'<[a-zA-Z][^>]*>').hasMatch(notes);
      },
    ) as Map<String, dynamic>;
    final htmlDetail = await repository.loadRecipeDetail('${html['id']}');
    expect(htmlDetail!.notesHtml, contains('<'));
    expect(htmlDetail.notesAreHtml, isTrue);
    expect(htmlDetail.notesDisplay, isNotNull);

    final long = rawRecipes.firstWhere(
      (item) =>
          ((item as Map<String, dynamic>)['total_minutes'] as num? ?? 0) > 1440,
    ) as Map<String, dynamic>;
    final longDetail = await repository.loadRecipeDetail('${long['id']}');
    expect(longDetail!.totalMinutes, long['total_minutes']);
    expect(longDetail.durationAboveOneDay, isTrue);
  });

  test('营养字典：27 项 / 12 项默认 / 顺序与覆盖率对齐', () async {
    final book = await repository.loadNutrientBook();
    final rawItems = rawNutrients['items'] as List;

    expect(book.items, hasLength(27));
    expect(book.items, hasLength(rawItems.length));
    expect(book.per, rawNutrients['per']);
    expect(book.items.where((item) => item.isDefault), hasLength(12));

    for (var i = 0; i < rawItems.length; i++) {
      final raw = rawItems[i] as Map<String, dynamic>;
      final item = book.items[i];
      expect(item.key, raw['key']);
      expect(item.zh, raw['zh']);
      expect(item.unit, raw['unit']);
      expect(item.coverage, raw['coverage']);
      expect(item.count, raw['count']);
      expect(item.isDefault, raw['default']);
    }
    // 需求 5.6：前 12 项即默认项；胆固醇 83%、反式脂肪 69% 的口径可查。
    expect(book.items.take(12).every((item) => item.isDefault), isTrue);
    expect(book.items[12].isDefault, isFalse);
    expect(book.items.firstWhere((i) => i.key == 'Energy').zh, '能量');
    final cholesterol = book.items.firstWhere((i) => i.key == 'Cholesterol');
    expect((cholesterol.coverage * 100).round(), 83);
  });

  test('内容包同结构 Map：可直接喂 UI 读模型的 fromBundle', () async {
    final raw = rawRecipes.first as Map<String, dynamic>;
    final view = await repository.loadRecipeBundleView('${raw['id']}');

    expect(view, isNotNull);
    for (final key in raw.keys) {
      if (key == 'label_ids') continue; // 顺序按分类/类内排序，集合相等即可
      if (key == 'ingredients') continue; // 单位空串在库里落 NULL，下面单独比
      expect(view![key], raw[key], reason: '字段 $key 应与内容包一致');
    }
    expect(
      (view!['label_ids'] as List).toSet(),
      (raw['label_ids'] as List).toSet(),
    );
    final rawIngredients = raw['ingredients'] as List;
    final viewIngredients = view['ingredients'] as List;
    expect(viewIngredients, hasLength(rawIngredients.length));
    for (var i = 0; i < rawIngredients.length; i++) {
      final a = viewIngredients[i] as Map<String, dynamic>;
      final b = rawIngredients[i] as Map<String, dynamic>;
      expect(a['quantity'], b['quantity']);
      expect(a['grams'], b['grams']);
      expect(a['text'], b['text']);
      expect(a['text_zh'], b['text_zh']);
      // 空串单位落 NULL（界面不显示空单位）。
      expect(a['unit'], '${b['unit'] ?? ''}'.trim().isEmpty ? null : b['unit']);
    }
    // 多出来的 image_local 是本地缓存列，内容包里没有。
    expect(view.containsKey('image_local'), isTrue);
    expect(view['image_local'], isNull);
    // 角标解析成对象数组（模型直接可用）。
    expect(view['conflict_flags'], isA<List<dynamic>>());
  });

  // 真机集成测试 V5 抓到过：仓储的 loadRecipeQueryDocs 曾漏映射
  // imageUrl / totalMinutes / servings / hasConflict，导致列表一张图都不显示、
  // 时长全是「时长未知」、冲突角标在列表里完全失效。这条测试用**真实内容包**
  // 逐条比对，任何字段漏映射都会红。
  test('检索视图必须带全列表卡片需要的展示字段', () async {
    final docs = await repository.loadRecipeQueryDocs();
    expect(docs, hasLength(535));

    final rawById = <String, Map<String, dynamic>>{
      for (final row in rawRecipes.cast<Map<String, dynamic>>())
        '${row['id']}': row,
    };

    var withImage = 0;
    var withDuration = 0;
    var withServings = 0;
    var withConflict = 0;
    for (final doc in docs) {
      final raw = rawById[doc.id]!;
      // 图片：内容包里每道都有外链。
      expect(doc.imageUrl, isNotNull, reason: '${doc.id} 缺 imageUrl');
      if (doc.imageUrl != null) withImage++;
      // 时长：80 道本就缺失，其余必须有值。
      if (raw['total_minutes'] != null) {
        expect(doc.totalMinutes, isNotNull, reason: '${doc.id} 缺 totalMinutes');
        withDuration++;
      }
      // 份数：全部非空。
      expect(doc.servings, isNotNull, reason: '${doc.id} 缺 servings');
      if (doc.servings != null) withServings++;
      // 冲突角标：与内容包的 conflict_flags 是否为空数组一致。
      final flags = raw['conflict_flags'];
      final expectFlag = flags is List && flags.isNotEmpty;
      expect(doc.hasConflict, expectFlag, reason: '${doc.id} hasConflict 不一致');
      if (doc.hasConflict) withConflict++;
    }

    expect(withImage, 535);
    expect(withDuration, 455); // 80 道无时长
    expect(withServings, 535);
    expect(withConflict, 44); // 与内容包实测一致
  });
  test('库未就绪：返回空集合 / null，不抛异常', () async {
    final emptyDb = await openContentTestDb('recipe_repo_empty');
    addTearDown(() async {
      await emptyDb.close();
      await databaseFactoryFfi.deleteDatabase(emptyDb.path);
    });
    final empty = RecipeContentRepository(database: emptyDb);

    expect(await empty.isReady(), isFalse);
    expect(await empty.activeBundleVersion(), isNull);
    expect(await empty.loadRecipeQueryDocs(), isEmpty);
    expect(await empty.loadRecipeDetail('938169178'), isNull);
    expect((await empty.loadLabelBook()).labels, isEmpty);
    expect((await empty.loadLabelBook()).categories, isEmpty);
    expect((await empty.loadNutrientBook()).items, isEmpty);
    expect((await empty.loadNutrientsBundleView())['items'], isEmpty);
  });
}
