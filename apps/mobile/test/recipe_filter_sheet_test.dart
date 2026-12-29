// M-27.2 筛选面板：白话说明缺失时回落英文原名（需求 5.2 异常流）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/features/recipe/recipe_filter_sheet.dart';

/// 第二项**没有**白话说明（explainerZh 为空）——模拟内容侧漏填。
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
      explainerZh: '内容方标注为「午餐」这一餐次的菜。',
      polarity: 'positive',
      recipeCount: 1,
      sortOrder: 100,
      inSourceFilter: true,
    ),
    RecipeLabelEntry(
      tagId: 'is_snack',
      categoryId: 'meal',
      zh: '加餐',
      en: 'Snack',
      explainerZh: '',
      polarity: 'positive',
      recipeCount: 1,
      sortOrder: 110,
      inSourceFilter: true,
    ),
  ],
);

const List<RecipeQueryDoc> _docs = <RecipeQueryDoc>[
  RecipeQueryDoc(
    id: '1',
    nameZh: '甲菜',
    nameEn: '',
    labelIds: <String>['is_lunch', 'is_snack'],
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('白话说明缺失时显示英文原名，不出现空白气泡', (tester) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showRecipeFilterSheet(
                  context: context,
                  docs: _docs,
                  labelBook: _book,
                  initialSelection: emptyRecipeFilter(),
                  initialGlobalOr: false,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 长按缺说明的标签 → 弹窗里应是英文原名而不是空白。
    await tester.longPress(find.textContaining('加餐'));
    await tester.pumpAndSettle();

    expect(find.text('Snack'), findsOneWidget);
    expect(find.text('加餐（Snack）'), findsOneWidget);
  });

  testWidgets('有白话说明时显示中文说明，不回落英文', (tester) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showRecipeFilterSheet(
                  context: context,
                  docs: _docs,
                  labelBook: _book,
                  initialSelection: emptyRecipeFilter(),
                  initialGlobalOr: false,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.longPress(find.textContaining('午餐'));
    await tester.pumpAndSettle();

    expect(find.textContaining('内容方标注为「午餐」'), findsOneWidget);
    expect(find.text('Lunch'), findsNothing);
  });
}
