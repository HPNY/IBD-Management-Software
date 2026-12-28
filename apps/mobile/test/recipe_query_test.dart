// M-27.4 标签筛选 / M-27.5 搜索的纯函数测试。
//
// 一部分用真实内容包（apps/mobile/assets/recipe/recipes.json，版本 2026.12.28）
// 断言需求 5.4 / 5.5 的验收数字；一部分用构造数据精测放宽逻辑。
// 真实数据断言里的数字都固定在内容包版本上，内容包升级时需同步更新。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';

/// 读真实内容包；缺失时给出可执行的修复提示而不是静默跳过。
List<RecipeQueryDoc> _loadBundle() {
  final file = File('assets/recipe/recipes.json');
  expect(
    file.existsSync(),
    isTrue,
    reason: '内容包缺失：先执行 python gutfriendly-recipes/build_bundle.py',
  );
  final raw = jsonDecode(file.readAsStringSync()) as List<dynamic>;
  return <RecipeQueryDoc>[
    for (final item in raw)
      RecipeQueryDoc.fromBundle(item as Map<String, dynamic>),
  ];
}

RecipeQueryDoc _doc(
  String id,
  List<String> labels, {
  String nameZh = '',
  String nameEn = '',
  List<String> ingredients = const <String>[],
}) =>
    RecipeQueryDoc(
      id: id,
      nameZh: nameZh,
      nameEn: nameEn,
      labelIds: labels,
      ingredientsZh: ingredients,
    );

void main() {
  group('M-27.4 标签筛选 · 真实内容包', () {
    late List<RecipeQueryDoc> docs;

    setUpAll(() {
      docs = _loadBundle();
    });

    test('内容包是 535 道', () {
      expect(docs.length, 535);
    });

    test('类间 AND：发作期友好 + 汤 = 两者交集 6 道', () {
      final selection = <String, Set<String>>{
        'advanced': <String>{'is_flare_friendly'},
        'course': <String>{'is_soup'},
      };
      final result = applyRecipeFilter(docs, selection);
      expect(result.length, 6);
      for (final doc in result) {
        expect(doc.hasLabel('is_flare_friendly'), isTrue);
        expect(doc.hasLabel('is_soup'), isTrue);
      }
    });

    test('全局 OR：269 + 12 减交集 = 275 道，且与 AND 的 6 同时成立', () {
      final selection = <String, Set<String>>{
        'advanced': <String>{'is_flare_friendly'},
        'course': <String>{'is_soup'},
      };
      final andCount = countRecipeFilter(docs, selection);
      final orCount = countRecipeFilter(docs, selection, globalOr: true);
      expect(andCount, 6);
      expect(orCount, 275);
      expect(orCount, greaterThan(andCount));
    });

    test('类内 OR：午餐 ∪ 早餐 = 506 道', () {
      final selection = <String, Set<String>>{
        'meal': <String>{'is_lunch', 'is_breakfast'},
      };
      expect(countRecipeFilter(docs, selection), 506);
      expect(applyRecipeFilter(docs, selection).length, 506);
    });

    test('某类全不选 → 该类不参与约束，不是「无结果」', () {
      final withEmpty = <String, Set<String>>{
        'meal': <String>{}, // 全不选
        'advanced': <String>{'is_flare_friendly'},
      };
      final without = <String, Set<String>>{
        'advanced': <String>{'is_flare_friendly'},
      };
      expect(countRecipeFilter(docs, withEmpty), 269);
      expect(countRecipeFilter(docs, withEmpty), countRecipeFilter(docs, without));
    });

    test('无条件时返回全部 535 道', () {
      expect(countRecipeFilter(docs, emptyRecipeFilter()), 535);
      expect(recipeFilterSize(emptyRecipeFilter()), 0);
    });

    test('移除一个已选条件后结果数单调不减', () {
      var selection = <String, Set<String>>{
        'advanced': <String>{'is_flare_friendly'},
        'course': <String>{'is_soup'},
      };
      var previous = countRecipeFilter(docs, selection);
      for (final entry in <List<String>>[
        <String>['course', 'is_soup'],
        <String>['advanced', 'is_flare_friendly'],
      ]) {
        selection = recipeFilterWithoutTag(selection, entry[0], entry[1]);
        final current = countRecipeFilter(docs, selection);
        expect(current, greaterThanOrEqualTo(previous));
        previous = current;
      }
      expect(previous, 535);
    });

    test('无标签的 4 道可识别（列表角标「标签整理中」）', () {
      final noLabel = docs.where((doc) => doc.hasNoLabels).toList();
      expect(noLabel.length, 4);
      for (final doc in noLabel) {
        expect(doc.labelCount, 0);
      }
    });
  });

  group('M-27.5 搜索 · 真实内容包', () {
    late List<RecipeQueryDoc> docs;

    setUpAll(() {
      docs = _loadBundle();
    });

    test('搜「香蕉」命中 26 条，且包含「2种食材香蕉煎饼」', () {
      final hits = searchRecipes(docs, '香蕉');
      expect(hits.length, 26);
      expect(
        hits.any((hit) => hit.doc.nameZh == '2种食材香蕉煎饼'),
        isTrue,
      );
    });

    test('搜「黄油」命中 43 条，仅配料命中的标注「匹配配料」', () {
      final hits = searchRecipes(docs, '黄油');
      expect(hits.length, 43);
      // 43 条中 7 条名称含「黄油」（如「柠檬黄油刺山柑鳐鱼」），
      // 36 条只命中配料、需要标注来源（需求 5.5 异常流「关键词只命中配料」）。
      expect(hits.where((hit) => hit.nameMatched).length, 7);
      final annotated = hits.where((hit) => hit.matchLabel != null).toList();
      expect(annotated.length, 36);
      for (final hit in annotated) {
        expect(hit.matchLabel, startsWith('匹配配料：'));
        expect(hit.ingredientOnly, isTrue);
      }
    });

    test('搜「鸡 汤」多词 AND：只返回同时含「鸡」与「汤」的 117 条', () {
      final hits = searchRecipes(docs, '鸡 汤');
      expect(hits.length, 117);
      final single = searchRecipes(docs, '鸡').length;
      expect(hits.length, lessThan(single));
    });

    test('搜「ají」命中 Ají de Gallina（英文不区分大小写与重音）', () {
      final hits = searchRecipes(docs, 'ají');
      final target = hits.where(
        (hit) => hit.doc.nameZh.contains('Ají de Gallina'),
      );
      expect(target, isNotEmpty);
      expect(target.first.nameMatched, isTrue);
      // 大写重音同样命中
      expect(searchRecipes(docs, 'AJÍ').length, hits.length);
      // 不带重音也能命中（去重音宽松化）
      expect(
        searchRecipes(docs, 'aji')
            .any((hit) => hit.doc.nameZh.contains('Ají de Gallina')),
        isTrue,
      );
    });

    test('空关键词返回空列表（调用方显示「空」态而不是「无结果」）', () {
      expect(searchRecipes(docs, ''), isEmpty);
      expect(searchRecipes(docs, '   '), isEmpty);
    });

    test('特殊字符按字面量匹配，不崩也不误命中', () {
      expect(searchRecipes(docs, '.*'), isEmpty);
      expect(searchRecipes(docs, 'a|b'), isEmpty);
      expect(searchRecipes(docs, '[雞]'), isEmpty);
      expect(searchRecipes(docs, 'a\\'), isEmpty);
    });

    test('名称命中的排在仅配料命中之前', () {
      final hits = searchRecipes(docs, '香蕉');
      var seenIngredientOnly = false;
      for (final hit in hits) {
        if (hit.ingredientOnly) seenIngredientOnly = true;
        if (seenIngredientOnly) {
          expect(hit.ingredientOnly, isTrue, reason: '名称命中不应排在配料命中之后');
        }
      }
    });

    test('无结果时推荐 3 道标签覆盖最多的食谱', () {
      final recommended = recommendedRecipes(docs);
      expect(recommended.length, 3);
      expect(recommended.first.labelCount, 40);
      for (var i = 1; i < recommended.length; i++) {
        expect(
          recommended[i].labelCount,
          lessThanOrEqualTo(recommended[i - 1].labelCount),
        );
      }
    });
  });

  group('M-27.4 放宽逻辑 · 构造数据', () {
    final docs = <RecipeQueryDoc>[
      _doc('a', <String>['x']),
      _doc('b', <String>['x']),
      _doc('c', <String>['y']),
    ];

    test('组合为 0 时给出每个单条件放宽后的结果数', () {
      final selection = <String, Set<String>>{
        'cat1': <String>{'x'},
        'cat2': <String>{'y'},
      };
      expect(countRecipeFilter(docs, selection), 0);
      final relaxations = recipeFilterRelaxations(docs, selection);
      expect(relaxations.length, 2);
      final byTag = <String, int>{
        for (final item in relaxations) item.tagId: item.count,
      };
      expect(byTag['x'], 1); // 去掉 x 只剩 y → 1 道
      expect(byTag['y'], 2); // 去掉 y 只剩 x → 2 道
    });

    test('放宽项按结果数降序，best 取第一个大于 0 的', () {
      final selection = <String, Set<String>>{
        'cat1': <String>{'x'},
        'cat2': <String>{'y'},
      };
      final relaxations = recipeFilterRelaxations(docs, selection);
      expect(relaxations.first.count, 2);
      expect(relaxations.first.tagId, 'y');
      expect(bestRecipeFilterRelaxation(docs, selection)?.tagId, 'y');
    });

    test('所有单条件放宽后仍为 0 → best 返回 null', () {
      final empty = <RecipeQueryDoc>[_doc('z', <String>[])];
      final selection = <String, Set<String>>{
        'cat1': <String>{'x'},
        'cat2': <String>{'y'},
      };
      expect(bestRecipeFilterRelaxation(empty, selection), isNull);
    });

    test('结果过少（<10）时给出可放宽项；足够时不给', () {
      final few = <RecipeQueryDoc>[
        _doc('a', <String>['x']),
        _doc('b', <String>['x']),
        _doc('c', <String>['y']),
      ];
      final selection = <String, Set<String>>{
        'cat1': <String>{'x'},
      };
      expect(countRecipeFilter(few, selection), 2);
      expect(suggestRecipeFilterRelaxation(few, selection), isNotNull);

      final many = <RecipeQueryDoc>[
        for (var i = 0; i < 12; i++) _doc('id$i', <String>['x']),
      ];
      expect(countRecipeFilter(many, selection), 12);
      expect(suggestRecipeFilterRelaxation(many, selection), isNull);
    });
  });

  group('条件构造', () {
    test('勾选与取消不修改传入对象', () {
      final base = emptyRecipeFilter();
      final added = recipeFilterWithTag(base, 'meal', 'is_lunch', selected: true);
      expect(recipeFilterSize(base), 0);
      expect(recipeFilterSize(added), 1);
      final removed = recipeFilterWithTag(added, 'meal', 'is_lunch', selected: false);
      expect(recipeFilterSize(removed), 0);
      expect(removed.containsKey('meal'), isFalse);
    });

    test('清空某一类只影响该类', () {
      var selection = emptyRecipeFilter();
      selection = recipeFilterWithTag(selection, 'meal', 'is_lunch', selected: true);
      selection = recipeFilterWithTag(selection, 'course', 'is_soup', selected: true);
      final next = recipeFilterWithoutCategory(selection, 'meal');
      expect(next.containsKey('meal'), isFalse);
      expect(next['course'], contains('is_soup'));
    });

    test('parseSearchTerms 去空去重且保持顺序', () {
      expect(parseSearchTerms('  鸡   汤  '), <String>['鸡', '汤']);
      expect(parseSearchTerms('鸡 鸡 汤'), <String>['鸡', '汤']);
      expect(parseSearchTerms(''), isEmpty);
    });

    test('foldForSearch 小写并去重音', () {
      expect(foldForSearch('AJÍ'), 'aji');
      expect(foldForSearch('Crohn’s'), 'crohn’s');
      expect(foldForSearch('Stricture-friendly'), 'stricture-friendly');
    });
  });
}
