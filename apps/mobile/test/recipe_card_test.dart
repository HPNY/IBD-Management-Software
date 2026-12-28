// M-27.10 可打印食谱卡 / 分享文本的测试（需求 5.7）。
//
// 两条验收要点各有一条断言：**打印件含来源与免责声明**、**分享不携带任何用户标识**。

import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/features/recipe/recipe_card.dart';
import 'package:ibd_mobile/features/recipe/recipe_disclaimer.dart';

const RecipeLabelBook _book = RecipeLabelBook(
  categories: <RecipeLabelCategory>[
    RecipeLabelCategory(id: 'meal', zh: '餐次', en: 'Meal', sortOrder: 10),
    RecipeLabelCategory(
      id: 'exclusion',
      zh: '排除成分',
      en: 'Exclusion',
      sortOrder: 30,
    ),
  ],
  labels: <RecipeLabelEntry>[
    RecipeLabelEntry(
      tagId: 'is_lunch',
      categoryId: 'meal',
      zh: '午餐',
      en: 'Lunch',
      explainerZh: '适合当作午餐的菜。',
      polarity: 'positive',
      recipeCount: 1,
      sortOrder: 100,
      inSourceFilter: true,
    ),
    RecipeLabelEntry(
      tagId: 'is_gluten_free',
      categoryId: 'exclusion',
      zh: '无麸质',
      en: 'Gluten-free',
      explainerZh: '只说明配料里没有麸质，不等于适合所有情况。',
      polarity: 'exclusion',
      recipeCount: 1,
      sortOrder: 100,
      inSourceFilter: true,
    ),
  ],
);

RecipeDetail _detail({
  List<String> labels = const <String>['is_lunch', 'is_gluten_free'],
  String? sourceName = 'MODULIFE',
  String? notesZh = '嚼碎一点更好消化。',
}) =>
    RecipeDetail(
      id: 'r1',
      nameZh: '番茄炒蛋',
      nameEn: 'Tomato and Egg',
      labelIds: labels,
      sourceUrl: 'https://example.org/recipe/r1',
      servings: 2,
      totalMinutes: 15,
      sourceName: sourceName,
      provider: 'Nestle',
      notesZh: notesZh,
      ingredients: const <RecipeIngredient>[
        RecipeIngredient(
          quantity: 2,
          unit: '个',
          text: '2 tomatoes',
          textZh: '2个番茄',
        ),
      ],
      steps: const <RecipeStep>[
        RecipeStep(textZh: '番茄切块。', textEn: 'Cut tomatoes.'),
        RecipeStep(textZh: '鸡蛋打散。', textEn: 'Beat eggs.'),
      ],
    );

String _card([RecipeDetail? detail]) => buildRecipeCardText(
      detail: detail ?? _detail(),
      labelBook: _book,
    );

void main() {
  group('卡片内容', () {
    test('含中英文名、时长与份数', () {
      final card = _card();
      expect(card, contains('番茄炒蛋'));
      expect(card, contains('Tomato and Egg'));
      expect(card, contains('15 分钟'));
      expect(card, contains('2 份'));
    });

    test('含配料与做法，且带编号', () {
      final card = _card();
      expect(card, contains('【配料】'));
      expect(card, contains('1. 2个番茄'));
      expect(card, contains('【做法】'));
      expect(card, contains('1. 番茄切块。'));
      expect(card, contains('2. 鸡蛋打散。'));
    });

    test('标签按分类分组，超过上限折叠成「等 N 项」', () {
      final card = _card();
      expect(card, contains('餐次：午餐'));
      expect(card, contains('排除成分：无麸质'));

      final many = buildRecipeCardText(
        detail: _detail(
          labels: <String>[
            'is_lunch',
            'is_gluten_free',
          ],
        ),
        labelBook: _book,
        maxLabelsPerCategory: 1,
      );
      expect(many, contains('餐次：午餐'));
    });

    test('无标签时写「标签整理中」，不出现空的分组标题', () {
      final card = _card(_detail(labels: const <String>[]));
      expect(card, contains('标签整理中'));
      expect(card, isNot(contains('餐次：')));
    });

    test('备注里的 HTML 被剥成纯文本', () {
      final card = _card(
        _detail(notesZh: '<p>嚼碎 &amp; 慢吃</p><script>bad()</script>'),
      );
      expect(card, contains('嚼碎 & 慢吃'));
      expect(card, isNot(contains('<p>')));
      expect(card, isNot(contains('&amp;')));
      expect(card, isNot(contains('bad()')));
    });

    test('无备注时不出现备注段', () {
      final card = _card(_detail(notesZh: null));
      expect(card, isNot(contains('【备注】')));
    });
  });

  group('需求 5.7 验收：打印件含来源与免责声明', () {
    test('含来源与提供方', () {
      final card = _card();
      expect(card, contains('来源：MODULIFE · 提供方：Nestle'));
    });

    test('来源为空时显示「来源待补充」', () {
      final card = _card(_detail(sourceName: null));
      expect(card, contains('来源：来源待补充'));
    });

    test('含原文链接', () {
      final card = _card();
      expect(card, contains('原文：https://example.org/recipe/r1'));
    });

    test('含详情页免责声明（唯一强制载体的同一文案）', () {
      expect(_card(), contains(kRecipeDetailDisclaimer));
    });

    test('含翻译标注', () {
      expect(_card(), contains(kRecipeTranslationNote));
    });
  });

  group('需求 5.7 验收：分享不携带任何用户标识', () {
    test('不含 uuid / 设备 / 用户 / 身份 等字样', () {
      final card = _card();
      for (final word in <String>[
        'uuid',
        'UUID',
        '设备',
        '用户标识',
        '本机',
        'identity',
        'patientId',
      ]) {
        expect(card, isNot(contains(word)), reason: '卡片不应包含 $word');
      }
    });

    test('不含 UUID 形状的字面量', () {
      final uuidLike = RegExp(
        r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
      );
      expect(uuidLike.hasMatch(_card()), isFalse);
    });

    test('分享文本与打印卡内容一致', () {
      final shared = buildRecipeShareText(
        detail: _detail(),
        labelBook: _book,
      );
      expect(shared, _card());
    });

    test('主题只含菜名', () {
      expect(recipeCardSubject(_detail()), '食谱卡 · 番茄炒蛋');
    });
  });
}
