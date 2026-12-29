// M-27 只读模型（recipe_models.dart）的测试：直接吃真实内容包，验证需求 5.6 / 5.2 / 5.8
// 的字段口径与数据级事实。数字固定在内容包版本 2026.12.28 上。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';

List<Map<String, dynamic>> _readArray(String path) {
  final file = File(path);
  expect(file.existsSync(), isTrue, reason: '内容包缺失：先跑 python gutfriendly-recipes/build_bundle.py');
  final raw = jsonDecode(file.readAsStringSync()) as List<dynamic>;
  return <Map<String, dynamic>>[
    for (final item in raw) item as Map<String, dynamic>,
  ];
}

Map<String, dynamic> _readObject(String path) {
  final file = File(path);
  expect(file.existsSync(), isTrue, reason: '内容包缺失：先跑 python gutfriendly-recipes/build_bundle.py');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  group('RecipeQueryDoc · 列表读模型的字段口径', () {
    late List<RecipeQueryDoc> docs;

    setUpAll(() {
      docs = <RecipeQueryDoc>[
        for (final item in _readArray('assets/recipe/recipes.json'))
          RecipeQueryDoc.fromBundle(item),
      ];
    });

    test('535 道；无时长 80 道、份数超 12 的 18 道、带冲突角标 44 道', () {
      expect(docs.length, 535);
      expect(docs.where((d) => d.hasNoDuration).length, 80);
      expect(docs.where((d) => d.servingsAboveTwelve).length, 18);
      expect(docs.where((d) => d.hasConflict).length, 44);
    });

    test('无标签 4 道（列表角标「标签整理中」）', () {
      expect(docs.where((d) => d.hasNoLabels).length, 4);
    });

    test('超过 1 天只有油封鸭 1 道（3070 分钟）', () {
      final above = docs.where((d) => d.durationAboveOneDay).toList();
      expect(above.length, 1);
      expect(above.single.nameZh, '油封鸭');
      expect(above.single.totalMinutes, 3070);
    });

    test('每道都有中文名与图片外链', () {
      for (final doc in docs) {
        expect(doc.nameZh, isNotEmpty);
        expect(doc.imageUrl, isNotNull);
      }
    });
  });

  group('RecipeDetail · 详情页读模型', () {
    late RecipeDetail detail;

    setUpAll(() {
      final rows = _readArray('assets/recipe/recipes.json');
      detail = RecipeDetail.fromBundle(
        rows.firstWhere((row) => '${row['id']}' == '938169178'),
      );
    });

    test('中英文名、份数、时长、原文链接都取到', () {
      expect(detail.nameZh, '2种食材香蕉煎饼');
      expect(detail.nameEn, '2 Ingredient Banana Pancakes');
      expect(detail.servings, 2);
      expect(detail.totalMinutes, 15);
      expect(
        detail.sourceUrl,
        'https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list/recipe/938169178/2-ingredient-banana-pancakes',
      );
    });

    test('配料与步骤照录原文，中英一一对应', () {
      expect(detail.ingredients, isNotEmpty);
      expect(detail.steps, isNotEmpty);
      expect(detail.ingredients.first.displayText, '2根香蕉');
      expect(detail.steps.first.displayText, startsWith('将香蕉去皮'));
      for (final step in detail.steps) {
        expect(step.displayText, isNotEmpty);
      }
    });

    test('份数不超 12、时长不超 1 天', () {
      expect(detail.servingsAboveTwelve, isFalse);
      expect(detail.durationAboveOneDay, isFalse);
    });

    test('这道没有备注：notesDisplay 为 null 且不标富文本', () {
      expect(detail.notesDisplay, isNull);
      expect(detail.notesAreHtml, isFalse);
    });

    test('有备注的食谱：中文备注同样带 HTML，需白名单渲染', () {
      final rows = _readArray('assets/recipe/recipes.json');
      final withNotes = RecipeDetail.fromBundle(
        rows.firstWhere((row) => '${row['id']}' == '4490136707945994224'),
      );
      expect(withNotes.notesDisplay, isNotNull);
      expect(withNotes.notesAreHtml, isTrue);
    });

    test('纯文本备注不标富文本（按换行分段渲染）', () {
      final rows = _readArray('assets/recipe/recipes.json');
      final plain = RecipeDetail.fromBundle(
        rows.firstWhere((row) => '${row['id']}' == '18631442'),
      );
      expect(plain.notesDisplay, isNotNull);
      expect(plain.notesAreHtml, isFalse);
    });

    test('营养只保留真实存在的项（缺失项不出现）', () {
      expect(detail.nutrients.length, greaterThan(0));
      expect(detail.nutrients.length, lessThanOrEqualTo(27));
      for (final nutrient in detail.nutrients) {
        expect(nutrient.value, isNotNull);
        expect(nutrient.valueLabel, isNotEmpty);
      }
    });

    test('无冲突时不带角标', () {
      expect(detail.conflictFlags, isEmpty);
    });

    test('油封鸭总时长 3070 分钟 → 超过 1 天', () {
      final rows = _readArray('assets/recipe/recipes.json');
      final duck = RecipeDetail.fromBundle(
        rows.firstWhere((row) => row['name_zh'] == '油封鸭'),
      );
      expect(duck.durationAboveOneDay, isTrue);
    });

    test('无标签食谱的详情标「标签整理中」', () {
      final rows = _readArray('assets/recipe/recipes.json');
      final empty = RecipeDetail.fromBundle(
        rows.firstWhere((row) => (row['label_ids'] as List).isEmpty),
      );
      expect(empty.hasNoLabels, isTrue);
    });
  });

  group('RecipeConflictFlag · M-27.11 角标', () {
    late RecipeDetail prawnSatay;

    setUpAll(() {
      final rows = _readArray('assets/recipe/recipes.json');
      prawnSatay = RecipeDetail.fromBundle(
        rows.firstWhere((row) => '${row['id']}' == '758474416'),
      );
    });

    test('烤虾沙爹标「无贝类」却含虎虾 → 角标命中且带配料证据', () {
      expect(prawnSatay.conflictFlags, isNotEmpty);
      final flag = prawnSatay.conflictFlags.firstWhere(
        (item) => item.tagId == 'is_shellfish_free',
      );
      expect(flag.isAllergen, isTrue);
      expect(flag.evidence.join(' '), contains('tiger prawns'));
    });

    test('罗望子青柠虾标「无大豆」→ 不显示角标（tamarind ≠ tamari）', () {
      final rows = _readArray('assets/recipe/recipes.json');
      final tamarind = RecipeDetail.fromBundle(
        rows.firstWhere((row) => '${row['id']}' == '352274945'),
      );
      expect(tamarind.conflictFlags, isEmpty);
    });

    test('无乳糖属偏好型（preference），不是过敏原型', () {
      final rows = _readArray('assets/recipe/recipes.json');
      final lactose = RecipeDetail.fromBundle(
        rows.firstWhere(
          (row) => (row['conflict_flags'] as List).any(
            (f) => (f as Map)['tag_id'] == 'is_lactose_free',
          ),
        ),
      );
      final flag = lactose.conflictFlags.firstWhere(
        (item) => item.tagId == 'is_lactose_free',
      );
      expect(flag.isAllergen, isFalse);
      expect(flag.evidence, isNotEmpty);
    });
  });

  group('RecipeIngredient · 配料照录口径', () {
    test('单位是占位符 <unit> 时不拼数量，直接展示原文', () {
      final ingredient = RecipeIngredient.fromBundle(<String, dynamic>{
        'quantity': 2.0,
        'unit': '<unit>',
        'text': '2 bananas',
        'text_zh': '2根香蕉',
      });
      expect(ingredient.hasUsableAmount, isFalse);
      expect(ingredient.amountLabel, '');
      expect(ingredient.displayText, '2根香蕉');
    });

    test('数量为 0（适量/少许）时不显示 0', () {
      final ingredient = RecipeIngredient.fromBundle(<String, dynamic>{
        'quantity': 0.0,
        'unit': 'g',
        'text': 'salt',
        'text_zh': '盐',
      });
      expect(ingredient.hasUsableAmount, isFalse);
      expect(ingredient.amountLabel, '');
    });

    test('数量与单位可用时拼成前缀，整数不带小数点', () {
      final ingredient = RecipeIngredient.fromBundle(<String, dynamic>{
        'quantity': 1.0,
        'unit': '茶匙',
        'text': '1 tsp salt',
        'text_zh': '1茶匙盐',
      });
      expect(ingredient.hasUsableAmount, isTrue);
      expect(ingredient.amountLabel, '1 茶匙');
    });

    test('原文已含数量时不重复前置（不会变成「2 个 2个番茄」）', () {
      final ingredient = RecipeIngredient.fromBundle(<String, dynamic>{
        'quantity': 2.0,
        'unit': '个',
        'text': '2 tomatoes',
        'text_zh': '2个番茄',
      });
      expect(ingredient.amountLabel, '2 个');
      expect(ingredient.displayLine, '2个番茄');
    });

    test('原文里看不到数量时才补数量前缀', () {
      final ingredient = RecipeIngredient.fromBundle(<String, dynamic>{
        'quantity': 1.0,
        'unit': '茶匙',
        'text': 'salt',
        'text_zh': '盐',
      });
      expect(ingredient.displayLine, '1 茶匙 盐');
    });

    test('缺中文时回落英文原文', () {
      final ingredient = RecipeIngredient.fromBundle(<String, dynamic>{
        'text': '2 bananas',
      });
      expect(ingredient.displayText, '2 bananas');
      expect(ingredient.textZh, isNull);
    });
  });

  group('RecipeLabelBook · 标签字典', () {
    late RecipeLabelBook book;

    setUpAll(() {
      book = RecipeLabelBook.fromBundle(
        _readObject('assets/recipe/labels.json'),
      );
    });

    test('6 类 53 项，分类按 sort_order 升序', () {
      expect(book.categories.length, 6);
      expect(book.labels.length, 53);
      for (var i = 1; i < book.categories.length; i++) {
        expect(
          book.categories[i].sortOrder,
          greaterThanOrEqualTo(book.categories[i - 1].sortOrder),
        );
      }
      expect(book.categories.first.zh, '餐次');
      expect(book.categories.first.id, 'meal');
    });

    test('每项都有中英名与白话说明', () {
      for (final label in book.labels) {
        expect(label.zh, isNotEmpty);
        expect(label.en, isNotEmpty);
        expect(label.explainerZh, isNotEmpty, reason: '${label.tagId} 缺白话说明');
      }
    });

    test('20 项排除类的说明都写明「不等于」', () {
      final exclusions = book.labels.where((l) => l.isExclusion).toList();
      expect(exclusions.length, 20);
      for (final label in exclusions) {
        expect(
          label.explainerZh,
          contains('不等于'),
          reason: '${label.tagId} 的说明缺少「不等于」限定',
        );
      }
    });

    test('类内按 sort_order 升序', () {
      for (final category in book.categories) {
        final labels = book.labelsOf(category.id);
        expect(labels, isNotEmpty);
        for (var i = 1; i < labels.length; i++) {
          expect(
            labels[i].sortOrder,
            greaterThanOrEqualTo(labels[i - 1].sortOrder),
          );
        }
      }
    });

    test('覆盖数与实际一致（低 FODMAP 175、发作期友好 269、汤 12）', () {
      expect(book.byTagId('is_fodmap_free')?.recipeCount, 175);
      expect(book.byTagId('is_flare_friendly')?.recipeCount, 269);
      expect(book.byTagId('is_soup')?.recipeCount, 12);
    });

    test('需求 5.2 异常流：分类表缺失时从标签反推，不显示空白页', () {
      final derived = RecipeLabelBook.fromBundle(<String, dynamic>{
        'categories': <Object>[],
        'labels': <Object>[
          <String, dynamic>{
            'tag_id': 'is_lunch',
            'category_id': 'meal',
            'zh': '午餐',
            'en': 'Lunch',
            'explainer_zh': '内容方标注为「午餐」这一餐次的菜。',
            'polarity': 'positive',
            'recipe_count': 1,
            'sort_order': 100,
            'in_source_filter': true,
          },
          <String, dynamic>{
            'tag_id': 'is_soup',
            'category_id': 'course',
            'zh': '汤',
            'en': 'Soup',
            'explainer_zh': '内容方标注为「汤」的菜。',
            'polarity': 'positive',
            'recipe_count': 1,
            'sort_order': 100,
            'in_source_filter': true,
          },
        ],
      });

      // 两个分类都反推出来了，且各自能取到标签。
      expect(derived.categories, hasLength(2));
      expect(derived.labelsOf('meal'), hasLength(1));
      expect(derived.labelsOf('course'), hasLength(1));
    });

    test('需求 5.2 异常流：未知分类的标签被忽略（不出现空分组）', () {
      final book = RecipeLabelBook.fromBundle(<String, dynamic>{
        'categories': <Object>[
          <String, dynamic>{
            'id': 'meal',
            'zh': '餐次',
            'en': 'Meal',
            'sort_order': 10,
          },
        ],
        'labels': <Object>[
          <String, dynamic>{
            'tag_id': 'is_lunch',
            'category_id': 'meal',
            'zh': '午餐',
            'en': 'Lunch',
            'explainer_zh': '内容方标注为「午餐」这一餐次的菜。',
            'polarity': 'positive',
            'recipe_count': 1,
            'sort_order': 100,
            'in_source_filter': true,
          },
          <String, dynamic>{
            'tag_id': 'orphan',
            'category_id': 'not_a_category',
            'zh': '孤儿',
            'en': 'Orphan',
            'explainer_zh': '不属于任何已知分类。',
            'polarity': 'positive',
            'recipe_count': 1,
            'sort_order': 100,
            'in_source_filter': false,
          },
        ],
      });

      expect(book.categories, hasLength(1));
      expect(book.labelsOf('meal'), hasLength(1));
      // 「忽略未知分类」的准确含义：未知分类不会成为分组，
      // 因此通过分类能到达的标签只有 1 条（孤儿标签不可达）。
      final reachable = book.categories
          .expand((category) => book.labelsOf(category.id))
          .length;
      expect(reachable, 1);
    });

    test('byTagId 查不到返回 null', () {
      expect(book.byTagId('not_a_tag'), isNull);
    });
  });

  group('RecipeNutrientBook · 营养字典', () {
    late RecipeNutrientBook book;

    setUpAll(() {
      book = RecipeNutrientBook.fromBundle(
        _readObject('assets/recipe/nutrients_zh.json'),
      );
    });

    test('27 项，12 项默认 + 15 项折叠，口径为「每份」', () {
      expect(book.items.length, 27);
      expect(book.defaultItems.length, 12);
      expect(book.foldedItems.length, 15);
      expect(book.per, '每份');
    });

    test('12 项默认展示覆盖率都 ≥90%', () {
      for (final item in book.defaultItems) {
        expect(
          item.coverage,
          greaterThanOrEqualTo(0.9),
          reason: '${item.zh} 覆盖率 ${item.coverage}',
        );
      }
    });

    test('折叠项里胆固醇 83%、反式脂肪 69%、碳水 1.5%', () {
      expect(book.byKey('Cholesterol')?.coverage, closeTo(0.83, 0.001));
      expect(book.byKey('Trans Fats')?.coverage, closeTo(0.69, 0.001));
      expect(book.byKey('Carbohydrates')?.coverage, closeTo(0.015, 0.001));
      expect(book.byKey('Carbohydrates')?.isDefault, isFalse);
    });

    test('默认 12 项包含需求 5.6 点名的能量与 MCT', () {
      final keys = book.defaultItems.map((item) => item.key).toSet();
      expect(keys, containsAll(<String>['Energy', 'MCT', 'Sodium', 'Iron']));
    });
  });
}
