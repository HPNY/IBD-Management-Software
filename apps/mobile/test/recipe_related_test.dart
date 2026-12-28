// M-27.7 同标签相关食谱（需求 5.7）的纯函数测试。
//
// 真实数据断言固定在内容包版本 2026.12.28 上：顺序、共同标签数都可复现，
// 正是需求要求「给定固定输入输出确定」的那条验收。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';

List<RecipeQueryDoc> _loadBundle() {
  final file = File('assets/recipe/recipes.json');
  expect(file.existsSync(), isTrue,
      reason: '内容包缺失：先跑 python gutfriendly-recipes/build_bundle.py');
  final raw = jsonDecode(file.readAsStringSync()) as List<dynamic>;
  return <RecipeQueryDoc>[
    for (final item in raw)
      RecipeQueryDoc.fromBundle(item as Map<String, dynamic>),
  ];
}

RecipeQueryDoc _doc(String id, String name, List<String> labels) =>
    RecipeQueryDoc(
      id: id,
      nameZh: name,
      nameEn: '',
      labelIds: labels,
    );

void main() {
  group('M-27.7 真实内容包', () {
    late List<RecipeQueryDoc> docs;

    setUpAll(() {
      docs = _loadBundle();
    });

    test('取共同标签数最高的 6 道，排除自身', () {
      final hits = relatedRecipes(docs, '1');
      expect(hits.length, 6);
      expect(hits.any((hit) => hit.doc.id == '1'), isFalse);
    });

    test('并列时按中文名排序（完整顺序可复现）', () {
      final hits = relatedRecipes(docs, '1');
      // 这 6 道与目标的共同标签数都是 20，因此顺序完全由中文名决定。
      expect(
        hits.map((hit) => hit.doc.nameZh).toList(),
        <String>[
          '哈罗米奶酪配辣椒粉油',
          '坦都里烤鸡',
          '柠檬牛至红椒粉烤蝴蝶鸡',
          '柠檬菲达芝士鸡',
          '烤火鸡',
          '烤鸡',
        ],
      );
      for (final hit in hits) {
        expect(hit.sharedLabelCount, 20);
      }
    });

    test('两次调用结果完全一致（给定固定输入输出确定）', () {
      final first = relatedRecipes(docs, '938169178');
      final second = relatedRecipes(docs, '938169178');
      expect(
        first.map((hit) => hit.doc.id).toList(),
        second.map((hit) => hit.doc.id).toList(),
      );
      expect(first.map((hit) => hit.doc.nameZh).toList(), <String>[
        '全熟水煮蛋',
        '水波蛋',
        '溏心蛋',
        '炒蛋',
        '煎蛋',
        '蓬松蛋饼条',
      ]);
      for (final hit in first) {
        expect(hit.sharedLabelCount, 33);
      }
    });

    test('每个结果至少 1 个共同标签', () {
      for (final hit in relatedRecipes(docs, '1')) {
        expect(hit.sharedLabelCount, greaterThanOrEqualTo(1));
      }
    });

    test('4 道无标签食谱不显示该区块（返回空）', () {
      final noLabel = docs.where((doc) => doc.hasNoLabels).toList();
      expect(noLabel.length, 4);
      for (final doc in noLabel) {
        expect(relatedRecipes(docs, doc.id), isEmpty);
      }
    });

    test('不存在的 id 返回空，不抛异常', () {
      expect(relatedRecipes(docs, 'not-a-real-id'), isEmpty);
    });

    test('limit 生效且不超过候选数', () {
      expect(relatedRecipes(docs, '1', limit: 3).length, 3);
      expect(relatedRecipes(docs, '1', limit: 100).length, 100);
      // 候选总数 530 = 535 道 − 自身 − 4 道无标签食谱。
      expect(relatedRecipes(docs, '1', limit: 1000).length, 530);
    });

    test('limit <= 0 返回空', () {
      expect(relatedRecipes(docs, '1', limit: 0), isEmpty);
      expect(relatedRecipes(docs, '1', limit: -1), isEmpty);
    });
  });

  group('M-27.7 构造数据', () {
    test('共同标签为 0 的一律不返回', () {
      final docs = <RecipeQueryDoc>[
        _doc('target', '目标', <String>['a']),
        _doc('share', '有共同', <String>['a', 'b']),
        _doc('none', '无共同', <String>['c']),
      ];
      final hits = relatedRecipes(docs, 'target');
      expect(hits.length, 1);
      expect(hits.single.doc.id, 'share');
      expect(hits.single.sharedLabelCount, 1);
    });

    test('共同标签多的排在前面，与中文名顺序无关', () {
      final docs = <RecipeQueryDoc>[
        _doc('target', '目标', <String>['a', 'b', 'c']),
        _doc('z', '阿', <String>['a']), // 共同 1，名字最靠前
        _doc('y', '资', <String>['a', 'b', 'c']), // 共同 3
      ];
      final hits = relatedRecipes(docs, 'target');
      expect(hits.first.doc.id, 'y');
      expect(hits.first.sharedLabelCount, 3);
      expect(hits.last.doc.id, 'z');
    });

    test('并列时按中文名升序，名字相同再按 id', () {
      // 用码位明显递增的汉字：一 U+4E00 < 丁 U+4E01。
      final docs = <RecipeQueryDoc>[
        _doc('target', '目标', <String>['a']),
        _doc('b-id', '丁', <String>['a']),
        _doc('a-id', '丁', <String>['a']),
        _doc('c-id', '一', <String>['a']),
      ];
      final hits = relatedRecipes(docs, 'target');
      expect(
        hits.map((hit) => hit.doc.id).toList(),
        <String>['c-id', 'a-id', 'b-id'],
      );
    });

    test('目标不在列表里返回空', () {
      final docs = <RecipeQueryDoc>[_doc('x', '甲', <String>['a'])];
      expect(relatedRecipes(docs, 'missing'), isEmpty);
    });

    test('空列表返回空', () {
      expect(relatedRecipes(const <RecipeQueryDoc>[], 'x'), isEmpty);
    });
  });
}
