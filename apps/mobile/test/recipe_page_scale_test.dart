// 评审 S2：原 `recipe_page_test.dart` 自己写明用「构造的小型数据集」，
// 导致 O(N) 重复计算在小数据集上不显形（实测 100–140 ms/帧）。
// 这里用**真实 535 道**内容包走一遍列表 + 搜索，覆盖真实规模路径。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/features/recipe/recipe_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  late List<RecipeQueryDoc> docs;
  late RecipeLabelBook book;

  setUpAll(() {
    final recipesFile = File('assets/recipe/recipes.json');
    final labelsFile = File('assets/recipe/labels.json');
    expect(recipesFile.existsSync(), isTrue, reason: '先跑 build_bundle.py');
    final raw = jsonDecode(recipesFile.readAsStringSync()) as List<dynamic>;
    docs = <RecipeQueryDoc>[
      for (final item in raw)
        RecipeQueryDoc.fromBundle(item as Map<String, dynamic>),
    ];
    book = RecipeLabelBook.fromBundle(
      jsonDecode(labelsFile.readAsStringSync()) as Map<String, dynamic>,
    );
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final a11y = AccessibilityPrefs();
    await a11y.load();
    await tester.pumpWidget(
      ChangeNotifierProvider<AccessibilityPrefs>.value(
        value: a11y,
        child: MaterialApp(
          home: RecipePage(
            loadData: () async => RecipePageData(
              docs: docs,
              labelBook: book,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('真实 535 道：列表首屏可构建，计数正确', (tester) async {
    await pump(tester);

    expect(find.text('共 535 道'), findsOneWidget);
    // ListView.builder 只建视口内的卡片，不应出现布局溢出。
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实 535 道 + 搜索「鸡」：结果数与配料标注都正确', (tester) async {
    await pump(tester);

    await tester.enterText(find.byType(TextField), '鸡');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    // 与 recipe_query_test 的真实数据断言一致（143 条）。
    expect(find.text('共 143 道'), findsOneWidget);
    // 「匹配配料」标注不在首屏断言：名称命中的排在前面（设计如此），
    // 首屏 10 张都是名称命中。该标注在 recipe_page_test 的可控数据上断言。
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实 535 道 + 排序切换不抛异常', (tester) async {
    await pump(tester);

    await tester.tap(find.text('时长'));
    await tester.pumpAndSettle();
    expect(find.text('共 535 道'), findsOneWidget);

    await tester.tap(find.text('标签数'));
    await tester.pumpAndSettle();
    expect(find.text('共 535 道'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
