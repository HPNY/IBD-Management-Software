import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/features/symptom/symptom_backfill_page.dart';

class _FakeSymptomRepo extends SymptomRepository {
  _FakeSymptomRepo({this.row});

  Map<String, dynamic>? row;
  final List<Map<String, Object?>> patches = [];

  @override
  Future<Map<String, dynamic>?> getByDate(String date) async => row;

  /// P1-2：写入口从 `upsertWellness`（4 列）换成 `upsertPatch`（任意列）。
  @override
  Future<void> upsertPatch({
    required String date,
    required Map<String, Object?> patch,
  }) async {
    patches.add({'date': date, ...patch});
  }
}

void main() {
  Future<_FakeSymptomRepo> pump(
    WidgetTester tester, {
    Map<String, dynamic>? row,
  }) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repo = _FakeSymptomRepo(row: row);
    await tester.pumpWidget(
      MaterialApp(home: SymptomBackfillPage(repo: repo)),
    );
    await tester.pump();
    await tester.pump();
    return repo;
  }

  /// P1-2 之后补录页有 9 个分区，`ListView` 懒加载，
  /// 视口外的控件根本没被 build，必须先滚到它再断言/操作。
  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 400,
    );
    await tester.pump();
  }

  Future<void> tapSave(WidgetTester tester) async {
    await scrollTo(tester, find.text('保存补录'));
    await tester.tap(find.text('保存补录'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('四项控件都渲染，并说明没量过就留空', (tester) async {
    await pump(tester);

    expect(find.text('补录过去某天'), findsOneWidget);
    expect(find.textContaining('补录日期：'), findsOneWidget);
    expect(find.textContaining('这一天还没有打卡记录'), findsOneWidget);

    await scrollTo(tester, find.text('体重（kg，可空）'));
    expect(find.text('体重（kg，可空）'), findsOneWidget);
    expect(find.text('体温（℃，可空）'), findsOneWidget);
    expect(find.text('没量过就留空，不会当成 0'), findsOneWidget);
    expect(find.text('量程 35–42℃；>38℃ 会计入发作预警'), findsOneWidget);
    expect(find.text('未记录'), findsNWidgets(2));

    await scrollTo(tester, find.text('保存补录'));
    expect(find.text('保存补录'), findsOneWidget);
  });

  testWidgets('体温 39.2 立刻提示会计入发作预警', (tester) async {
    await pump(tester);

    await scrollTo(tester, find.text('体温（℃，可空）'));
    await tester.enterText(
      find.widgetWithText(TextField, '体温（℃，可空）'),
      '39.2',
    );
    await tester.pump();

    expect(find.textContaining('发作预警'), findsWidgets);
  });

  testWidgets('体温越界挡住保存并提示量程', (tester) async {
    final repo = await pump(tester);

    await scrollTo(tester, find.text('体温（℃，可空）'));
    await tester.enterText(
      find.widgetWithText(TextField, '体温（℃，可空）'),
      '45',
    );
    await tester.pump();
    await tapSave(tester);

    expect(repo.patches, isEmpty);
    expect(find.textContaining('35–42℃'), findsWidgets);
  });

  testWidgets('四项全空也能保存，补丁不带任何字段', (tester) async {
    final repo = await pump(tester);

    await tapSave(tester);

    expect(repo.patches, hasLength(1));
    expect(repo.patches.single['date'], isNotEmpty);
    expect(repo.patches.single.length, 1);
  });

  testWidgets('已有当天记录时补录只覆盖触碰的字段', (tester) async {
    final repo = await pump(
      tester,
      row: {
        'id': 'r1',
        'date': '2026-12-20',
        'pain_level': 6,
        'weight_kg': 60.0,
        'fever_c': 36.8,
        'flare_flag': 0,
        'nocturnal_symptom': 1,
      },
    );

    expect(find.textContaining('只会更新'), findsOneWidget);

    await scrollTo(tester, find.text('体重（kg，可空）'));
    await tester.enterText(
      find.widgetWithText(TextField, '体重（kg，可空）'),
      '58.5',
    );
    await tester.pump();

    await tapSave(tester);

    expect(repo.patches, hasLength(1));
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    expect(repo.patches.single, {'date': today, 'weight_kg': 58.5});
  });
}
