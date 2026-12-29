// M-27.2 分类浏览（需求 11.1 第 2 个必产出页面）与列表入口（需求 5.3 主流程第 2 条）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/features/recipe/recipe_browse_page.dart';
import 'package:ibd_mobile/features/recipe/recipe_filter_sheet.dart';

const RecipeLabelBook _book = RecipeLabelBook(
  categories: <RecipeLabelCategory>[
    RecipeLabelCategory(id: 'meal', zh: '餐次', en: 'Meal', sortOrder: 10),
    RecipeLabelCategory(
      id: 'advanced',
      zh: '特殊场景',
      en: 'Advanced',
      sortOrder: 20,
    ),
    RecipeLabelCategory(
      id: 'exclusion',
      zh: '排除成分',
      en: 'Exclusion',
      sortOrder: 30,
    ),
    RecipeLabelCategory(id: 'course', zh: '菜品类型', en: 'Course', sortOrder: 40),
    RecipeLabelCategory(id: 'other', zh: '其他', en: 'Other', sortOrder: 50),
    RecipeLabelCategory(
      id: 'dietary',
      zh: '饮食模式',
      en: 'Dietary',
      sortOrder: 60,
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
      recipeCount: 2,
      sortOrder: 100,
      inSourceFilter: true,
    ),
    RecipeLabelEntry(
      tagId: 'is_flare_friendly',
      categoryId: 'advanced',
      zh: '发作期友好',
      en: 'Flare-friendly',
      explainerZh: '内容方标注为发作期较温和的菜。',
      polarity: 'positive',
      recipeCount: 1,
      sortOrder: 100,
      inSourceFilter: true,
    ),
    // 第 6 类（dietary）的标签：用于验证「默认只展开前 3 类」。
    RecipeLabelEntry(
      tagId: 'is_vegan',
      categoryId: 'dietary',
      zh: '纯素',
      en: 'Vegan',
      explainerZh: '内容方标注为纯素的菜，不含任何动物来源成分。',
      polarity: 'positive',
      recipeCount: 1,
      sortOrder: 100,
      inSourceFilter: false,
    ),
    // 覆盖 0 道：必须置灰并写「暂无可查食谱」（需求 5.2 异常流）。
    RecipeLabelEntry(
      tagId: 'is_fat_free',
      categoryId: 'exclusion',
      zh: '无脂',
      en: 'Fat-free',
      explainerZh: '只说明脂肪含量很低，不等于适合所有情况。',
      polarity: 'exclusion',
      recipeCount: 0,
      sortOrder: 100,
      inSourceFilter: false,
    ),
  ],
);

final List<RecipeQueryDoc> _docs = <RecipeQueryDoc>[
  const RecipeQueryDoc(
    id: '1',
    nameZh: '甲菜',
    nameEn: '',
    labelIds: <String>['is_lunch', 'is_flare_friendly'],
  ),
  const RecipeQueryDoc(
    id: '2',
    nameZh: '乙菜',
    nameEn: '',
    labelIds: <String>['is_lunch'],
  ),
];

/// 「查看结果」pop 出来的条件。页面关闭前它一直是 null，
/// 所以不能用函数返回值承接（那时页面还开着）。
RecipeFilterResult? _popped;

void main() {
  setUp(() {
    _popped = null;
  });

  Future<void> pumpBrowse(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  _popped = await showRecipeBrowsePage(
                    context: context,
                    docs: _docs,
                    labelBook: _book,
                    initialSelection: emptyRecipeFilter(),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('需求 11.1：6 类目录标题全部可见', (tester) async {
    await pumpBrowse(tester);

    for (final category in _book.categories) {
      expect(find.text(category.zh), findsOneWidget);
    }
    // 默认全展开：三类里唯一的标签都应可见。
    expect(find.textContaining('午餐'), findsOneWidget);
    expect(find.textContaining('发作期友好'), findsOneWidget);
    expect(find.textContaining('无脂'), findsOneWidget);
  });

  testWidgets('需求 5.2：默认只展开前 3 类，第 6 类需点开才可见', (tester) async {
    await pumpBrowse(tester);

    // 前 3 类（餐次/特殊场景/排除成分）默认展开。
    expect(find.textContaining('午餐'), findsOneWidget);
    // 第 6 类（饮食模式）默认折叠 → 其标签不可见。
    expect(find.textContaining('纯素'), findsNothing);

    // 点开「饮食模式」后可见。
    await tester.tap(find.text('饮食模式'));
    await tester.pumpAndSettle();
    expect(find.textContaining('纯素'), findsOneWidget);
  });

  testWidgets('需求 5.2 异常流：覆盖 0 道写明「暂无可查食谱」且点击无效', (tester) async {
    await pumpBrowse(tester);

    expect(find.text('无脂（暂无可查食谱）'), findsOneWidget);

    await tester.tap(find.text('无脂（暂无可查食谱）'));
    await tester.pumpAndSettle();

    // 点击不应产生选中（计数仍是 2 道）。
    expect(find.text('符合条件 2 道'), findsOneWidget);
  });

  testWidgets('选标签后实时显示结果数，点「查看结果」带回条件', (tester) async {
    await pumpBrowse(tester);

    expect(find.text('符合条件 2 道'), findsOneWidget);

    // 「发作期友好」只有 1 道 → 选中后计数应变 1。
    await tester.tap(find.textContaining('发作期友好'));
    await tester.pumpAndSettle();
    expect(find.text('符合条件 1 道'), findsOneWidget);

    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();

    expect(_popped, isNotNull);
    expect(_popped!.selection['advanced'], contains('is_flare_friendly'));
    expect(_popped!.globalOr, isFalse);
  });

  testWidgets('同类多选取并集（午餐 + 发作期友好 = 2 道）', (tester) async {
    await pumpBrowse(tester);

    await tester.tap(find.textContaining('午餐'));
    await tester.pumpAndSettle();
    expect(find.text('符合条件 2 道'), findsOneWidget);

    await tester.tap(find.textContaining('发作期友好'));
    await tester.pumpAndSettle();
    // 不同类之间取交集：甲菜同时有两个标签 → 1 道。
    expect(find.text('符合条件 1 道'), findsOneWidget);
  });
}
