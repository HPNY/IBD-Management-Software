// M-27.6 详情页 / M-27.8 署名 / M-27.11 冲突说明的 widget 测试。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/features/recipe/recipe_card_sheet.dart';
import 'package:ibd_mobile/features/recipe/recipe_detail_page.dart';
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
      tagId: 'is_shellfish_free',
      categoryId: 'exclusion',
      zh: '无贝类',
      en: 'Shellfish-free',
      explainerZh: '只说明配料里没有贝类，不等于适合所有情况。',
      polarity: 'exclusion',
      recipeCount: 1,
      sortOrder: 100,
      inSourceFilter: true,
    ),
  ],
);

const RecipeNutrientBook _nutrients = RecipeNutrientBook(
  items: <RecipeNutrientItem>[
    RecipeNutrientItem(
      key: 'Energy',
      zh: '能量',
      unit: 'kcal',
      coverage: 1,
      count: 1,
      isDefault: true,
    ),
    RecipeNutrientItem(
      key: 'Protein',
      zh: '蛋白质',
      unit: 'g',
      coverage: 1,
      count: 1,
      isDefault: true,
    ),
    RecipeNutrientItem(
      key: 'Cholesterol',
      zh: '胆固醇',
      unit: 'mg',
      coverage: 0.83,
      count: 1,
      isDefault: false,
    ),
  ],
);

RecipeDetail _detail({
  List<String> labels = const <String>['is_lunch'],
  List<RecipeConflictFlag> flags = const <RecipeConflictFlag>[],
  String? sourceName = 'MODULIFE',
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
      notesZh: '嚼碎一点更好消化。',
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
      ],
      nutrients: const <RecipeNutrient>[
        RecipeNutrient(key: 'Energy', value: 229.82, unit: 'kcal'),
        RecipeNutrient(key: 'Protein', value: 6.81, unit: 'g'),
        RecipeNutrient(key: 'Cholesterol', value: 0, unit: 'mg'),
      ],
      conflictFlags: flags,
    );

void main() {
  Future<void> pumpDetail(
    WidgetTester tester, {
    required RecipeDetail detail,
    List<RecipeRelatedHit> related = const <RecipeRelatedHit>[],
    RecipeShareCallback? onShareCard,
  }) async {
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: RecipeDetailPage(
          recipeId: 'r1',
          onShareCard: onShareCard,
          loadDetail: (_) async => RecipeDetailData(
            detail: detail,
            labelBook: _book,
            nutrientBook: _nutrients,
            related: related,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('名称、中英对照、份数与时长都展示', (tester) async {
    await pumpDetail(tester, detail: _detail());

    // 名称同时出现在 AppBar 标题与正文标题两处。
    expect(find.text('番茄炒蛋'), findsNWidgets(2));
    expect(find.text('Tomato and Egg'), findsOneWidget);
    expect(find.textContaining('15 分钟'), findsOneWidget);
    expect(find.textContaining('2 份'), findsOneWidget);
  });

  testWidgets('配料与步骤照录原文', (tester) async {
    await pumpDetail(tester, detail: _detail());

    expect(find.textContaining('番茄切块'), findsOneWidget);
    expect(find.textContaining('配料（共 1 项）'), findsOneWidget);
    expect(find.textContaining('做法（共 1 步）'), findsOneWidget);
  });

  testWidgets('营养默认展示、折叠项可展开', (tester) async {
    await pumpDetail(tester, detail: _detail());

    expect(find.textContaining('营养（每份）'), findsOneWidget);
    expect(find.text('能量'), findsOneWidget);
    // 折叠项默认不展示
    expect(find.text('胆固醇'), findsNothing);

    await tester.tap(find.textContaining('更多营养'));
    await tester.pumpAndSettle();

    expect(find.text('胆固醇'), findsOneWidget);
  });

  testWidgets('缺失营养项整行不显示（不显示 0 或「未知」）', (tester) async {
    await pumpDetail(
      tester,
      detail: const RecipeDetail(
        id: 'r2',
        nameZh: '只有能量',
        nameEn: '',
        labelIds: <String>['is_lunch'],
        nutrients: <RecipeNutrient>[
          RecipeNutrient(key: 'Energy', value: 100, unit: 'kcal'),
        ],
      ),
    );

    expect(find.text('能量'), findsOneWidget);
    expect(find.text('蛋白质'), findsNothing);
  });

  testWidgets('冲突食谱显示角标与命中的配料原文', (tester) async {
    await pumpDetail(
      tester,
      detail: _detail(
        labels: const <String>['is_lunch', 'is_shellfish_free'],
        flags: const <RecipeConflictFlag>[
          RecipeConflictFlag(
            tagId: 'is_shellfish_free',
            level: 'allergen',
            evidence: <String>['16 tiger prawns'],
          ),
        ],
      ),
    );

    expect(find.text('标签与配料可能不一致'), findsOneWidget);
    expect(find.textContaining('16 tiger prawns'), findsOneWidget);
    expect(find.textContaining('无贝类'), findsWidgets);
  });

  testWidgets('无标签食谱标签区显示「标签整理中」', (tester) async {
    await pumpDetail(
      tester,
      detail: _detail(labels: const <String>[]),
    );

    expect(find.text('标签整理中'), findsOneWidget);
  });

  testWidgets('来源为空显示「来源待补充」，并给原文链接', (tester) async {
    await pumpDetail(tester, detail: _detail(sourceName: null));

    expect(find.textContaining('来源待补充'), findsOneWidget);
    expect(find.text('查看官网原文'), findsOneWidget);
    expect(find.textContaining('内容已翻译'), findsOneWidget);
  });

  testWidgets('M-27.7 显示「带同样标签的菜」与共同标签数', (tester) async {
    await pumpDetail(
      tester,
      detail: _detail(),
      related: const <RecipeRelatedHit>[
        RecipeRelatedHit(
          doc: RecipeQueryDoc(
            id: 'r2',
            nameZh: '番茄蛋汤',
            nameEn: '',
            labelIds: <String>['is_lunch'],
          ),
          sharedLabelCount: 12,
        ),
        RecipeRelatedHit(
          doc: RecipeQueryDoc(
            id: 'r3',
            nameZh: '炒番茄',
            nameEn: '',
            labelIds: <String>['is_lunch'],
          ),
          sharedLabelCount: 3,
        ),
      ],
    );

    expect(find.text('带同样标签的菜'), findsOneWidget);
    expect(find.text('番茄蛋汤'), findsOneWidget);
    expect(find.text('共同标签 12'), findsOneWidget);
    expect(find.text('共同标签 3'), findsOneWidget);
  });

  testWidgets('M-27.7 无共同标签时不渲染该区块', (tester) async {
    await pumpDetail(tester, detail: _detail());

    expect(find.text('带同样标签的菜'), findsNothing);
  });

  testWidgets('M-27.10 食谱卡预览含来源与免责，分享不含用户标识', (tester) async {
    String? shared;
    String? subject;
    await pumpDetail(
      tester,
      detail: _detail(),
      onShareCard: (text, subj) async {
        shared = text;
        subject = subj;
      },
    );

    await tester.tap(find.byTooltip('食谱卡'));
    await tester.pumpAndSettle();

    expect(find.text('食谱卡'), findsWidgets);
    expect(find.textContaining('来源：MODULIFE'), findsWidgets);

    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();

    expect(shared, isNotNull);
    expect(shared, contains(kRecipeDetailDisclaimer));
    expect(shared, contains('来源：MODULIFE · 提供方：Nestle'));
    expect(shared, isNot(contains('uuid')));
    expect(subject, '食谱卡 · 番茄炒蛋');
  });

  testWidgets('详情页底部常驻 M-27 免责（需求 6.1 唯一强制载体）', (tester) async {
    await pumpDetail(tester, detail: _detail());

    expect(find.text(kRecipeDetailDisclaimer), findsOneWidget);
    expect(find.text(kRecipeNutrientDisclaimer), findsOneWidget);
    expect(find.text(kRecipeNotesDisclaimer), findsOneWidget);
    // 不得误用三边界页脚：那是 6 个解读页的，由 boundary_copy_test 守护。
    expect(find.textContaining('非诊断、非治疗建议'), findsNothing);
  });
}
