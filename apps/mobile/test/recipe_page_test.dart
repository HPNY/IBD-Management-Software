// M-27.3 列表 / M-27.5 搜索 / 大字体降级 / 内容包不可用态的 widget 测试。
//
// 用构造的小型数据集（真实数据的字段口径由 recipe_query_test / recipe_models_test 覆盖），
// 这样 widget 测试快且断言聚焦在「页面行为」上。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/features/recipe/recipe_disclaimer.dart';
import 'package:ibd_mobile/features/recipe/recipe_page.dart';

RecipeQueryDoc _doc(
  String id,
  String name, {
  List<String> labels = const <String>[],
  List<String> ingredients = const <String>[],
  num? minutes = 10,
  num? servings = 2,
}) =>
    RecipeQueryDoc(
      id: id,
      nameZh: name,
      nameEn: '',
      labelIds: labels,
      ingredientsZh: ingredients,
      totalMinutes: minutes,
      servings: servings,
      imageUrl: 'https://example.com/$id.jpg',
    );

const RecipeLabelBook _book = RecipeLabelBook(
  categories: <RecipeLabelCategory>[
    RecipeLabelCategory(id: 'meal', zh: '餐次', en: 'Meal', sortOrder: 10),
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
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    required List<RecipeQueryDoc> docs,
    bool largeFont = false,
    RecipeContentLoadResult? loadResult,
  }) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final a11y = AccessibilityPrefs();
    await a11y.load();
    await a11y.setLargeFont(largeFont);

    await tester.pumpWidget(
      ChangeNotifierProvider<AccessibilityPrefs>.value(
        value: a11y,
        child: MaterialApp(
          home: RecipePage(
            loadData: () async => RecipePageData(
              docs: docs,
              labelBook: _book,
              loadResult: loadResult,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('列表渲染每道食谱的名称与时长', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[
        _doc('1', '番茄炒蛋', minutes: 15),
        _doc('2', '清蒸鱼', minutes: 20),
      ],
    );

    expect(find.text('番茄炒蛋'), findsOneWidget);
    expect(find.text('清蒸鱼'), findsOneWidget);
    expect(find.textContaining('15 分钟'), findsOneWidget);
    expect(find.textContaining('共 2 道'), findsOneWidget);
  });

  testWidgets('无时长显示「时长未知」，无标签显示「标签整理中」', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[_doc('1', '神秘菜', minutes: null)],
    );

    expect(find.textContaining('时长未知'), findsOneWidget);
    expect(find.text('标签整理中'), findsOneWidget);
  });

  testWidgets('搜索「鸡」只留含该词的食谱', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[
        _doc('1', '番茄炒蛋'),
        _doc('2', '香煎鸡胸', ingredients: <String>['鸡胸肉']),
      ],
    );

    await tester.enterText(find.byType(TextField), '鸡');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('香煎鸡胸'), findsOneWidget);
    expect(find.text('番茄炒蛋'), findsNothing);
  });

  testWidgets('只命中配料时卡片标注「匹配配料：」（需求 5.5 主流程第 3 条）', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[
        // 名称不含「鸡」，只有配料含 → 必须走 ingredientOnly 分支并标注来源。
        _doc('1', '家常小炒', ingredients: <String>['鸡腿肉 200克']),
      ],
    );

    await tester.enterText(find.byType(TextField), '鸡');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('家常小炒'), findsOneWidget);
    expect(find.textContaining('匹配配料：'), findsOneWidget);
    expect(find.textContaining('鸡腿肉'), findsOneWidget);
  });

  testWidgets('搜索无结果给空态与「清空」入口', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[_doc('1', '番茄炒蛋')],
    );

    await tester.enterText(find.byType(TextField), '不存在的菜');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.textContaining('没有找到含'), findsOneWidget);
    expect(find.text('清空'), findsOneWidget);
  });

  testWidgets('大字体降级：隐藏份数与标签数，只留名称与时长', (tester) async {
    await pumpPage(
      tester,
      largeFont: true,
      docs: <RecipeQueryDoc>[
        _doc('1', '番茄炒蛋', labels: <String>['is_lunch'], minutes: 15),
      ],
    );

    expect(find.textContaining('15 分钟'), findsOneWidget);
    expect(find.textContaining('份'), findsNothing);
    expect(find.textContaining('个标签'), findsNothing);
  });

  testWidgets('列表页底部常驻 M-27 免责（需求 6.1）', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[_doc('1', '番茄炒蛋')],
    );

    expect(find.text(kRecipeListDisclaimer), findsOneWidget);
    expect(find.textContaining('非诊断、非治疗建议'), findsNothing);
  });

  testWidgets('需求 5.3：顶部有「按分类浏览」入口', (tester) async {
    await pumpPage(
      tester,
      docs: <RecipeQueryDoc>[_doc('1', '番茄炒蛋')],
    );

    expect(find.text('按分类浏览'), findsOneWidget);
  });

  testWidgets('内容包损坏时给修复入口，而不是空白页', (tester) async {
    await pumpPage(
      tester,
      docs: const <RecipeQueryDoc>[],
      loadResult: const RecipeContentLoadResult(
        status: RecipeContentStatus.corrupted,
      ),
    );

    expect(find.text('食谱内容已损坏'), findsOneWidget);
    expect(find.textContaining('重新导入'), findsOneWidget);
  });
}
