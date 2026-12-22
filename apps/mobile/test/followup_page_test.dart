import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/features/settings/followup_page.dart';

Future<void> _pump(WidgetTester tester, List<Map<String, dynamic>> rows,
    List<List<Map<String, dynamic>>> saved) async {
  await tester.pumpWidget(
    MaterialApp(
      home: FollowupPage(
        load: () async => rows,
        persist: (entries) async => saved.add(entries),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('R14-09：空态可新增复查项目，按日期升序落库', (tester) async {
    final saved = <List<Map<String, dynamic>>>[];
    await _pump(tester, const [], saved);
    expect(find.textContaining('还没有复查提醒'), findsOneWidget);
    expect(find.text('添加复查提醒'), findsWidgets);

    await tester.tap(find.text('添加复查提醒').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(find.byType(TextField), '肠镜、粪便钙卫蛋白');
    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(saved, hasLength(1));
    expect(saved.single.single['items'], ['肠镜', '粪便钙卫蛋白']);
    expect(saved.single.single['hour'], 9);
    expect(find.text('肠镜、粪便钙卫蛋白'), findsOneWidget);
    expect(find.textContaining('已添加复查提醒'), findsOneWidget);
  });

  testWidgets('R14-09：已过期复查标红提示，不阻断删除', (tester) async {
    final saved = <List<Map<String, dynamic>>>[];
    await _pump(
      tester,
      [
        {
          'id': 'a',
          'date': '2020-01-01',
          'hour': 9,
          'items': ['肠镜'],
        },
      ],
      saved,
    );
    expect(find.text('肠镜'), findsOneWidget);
    expect(find.textContaining('已到期，只作提示'), findsOneWidget);
    expect(find.textContaining('逾期'), findsWidgets);

    await tester.tap(find.byTooltip('删除复查提醒'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('删除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(saved.last, isEmpty);
    expect(find.textContaining('还没有复查提醒'), findsOneWidget);
  });
}
