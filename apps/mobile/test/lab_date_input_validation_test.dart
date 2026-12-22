import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_record_key.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

/// P0-4：录入页「检验日期」的归一 / 校验 / 选择器回归。
///
/// 三条不变量：
/// 1. 合法变体（`2024/3/5`）归一成 `2024-03-05` 再入库，用户看得见实际值；
/// 2. 非法值（`2024-13-45`、`2024-02-30`、空串）一律拦截，**同时**给行内错误与 SnackBar
///    （日期框在列表顶部、`_error` 在保存按钮下方，可能不同屏）；
/// 3. 解析带入的日期不被 `onChanged` 误清成 `manual`（来源仍是 `filename`）。
void main() {
  const seed = [
    {
      'nameNorm': '超敏C反应蛋白',
      'nameRaw': 'hs-CRP',
      'value': 3.1,
      'valueText': '3.1',
      'unit': 'mg/L',
      'refMax': 5.0,
    },
  ];

  Future<void> pump(WidgetTester tester, LabEntryPage page) async {
    tester.view.physicalSize = const Size(420, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump();
  }

  Future<void> tapSave(WidgetTester tester) async {
    final btn = find.text('保存本次检验到本机');
    await tester.scrollUntilVisible(
      btn,
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 200,
    );
    await tester.tap(btn);
    await tester.pumpAndSettle();
  }

  Future<void> setDate(WidgetTester tester, String value) async {
    await tester.enterText(find.byKey(const Key('lab-entry-date-field')), value);
    await tester.pump();
  }

  testWidgets('A 合法变体 2024/3/5 归一成 2024-03-05 入库', (tester) async {
    final repo = _FakeLabRepo();
    await pump(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedItems: seed,
      ),
    );
    await setDate(tester, '2024/3/5');
    await tapSave(tester);

    expect(repo.saved, hasLength(1));
    expect(repo.saved.single['date'], '2024-03-05');
    // 输入框回写成规范值，用户看见的就是入库值。
    expect(find.text('2024-03-05'), findsWidgets);
  });

  testWidgets('B 2024-13-45 被拦截：不入库 + 行内错误 + SnackBar', (tester) async {
    final repo = _FakeLabRepo();
    await pump(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedItems: seed,
      ),
    );
    await setDate(tester, '2024-13-45');
    await tapSave(tester);

    expect(repo.saved, isEmpty);
    // _error 行内 + SnackBar 各一处。
    expect(find.textContaining('检验日期无效'), findsWidgets);
  });

  testWidgets('B2 2024-02-30 被拦截：数字合法但日期不存在，不入库', (tester) async {
    // 与 B 的 2024-13-45 不同：月/日都落在 1–12 / 1–31 内，但这一天不存在。
    // Dart 的 DateTime(2024, 2, 30) 会静默归一成 2024-03-01，
    // 所以只能靠 lab_date.dart:167 的回读比对（dt.day != d）挡住。
    final repo = _FakeLabRepo();
    await pump(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedItems: seed,
      ),
    );
    await setDate(tester, '2024-02-30');
    await tapSave(tester);

    expect(repo.saved, isEmpty);
    expect(find.textContaining('检验日期无效'), findsWidgets);
  });

  testWidgets('C 清空日期被拦截，不入库', (tester) async {
    final repo = _FakeLabRepo();
    await pump(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedItems: seed,
      ),
    );
    await setDate(tester, '');
    await tapSave(tester);

    expect(repo.saved, isEmpty);
    expect(find.textContaining('检验日期无效'), findsWidgets);
  });

  testWidgets('D 点日历图标打开日期选择器', (tester) async {
    await pump(
      tester,
      const LabEntryPage(
        emphasizeParse: true,
        seedParsedItems: seed,
      ),
    );
    await tester.tap(find.byTooltip('选择日期'));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
    // 关掉选择器，避免残留路由影响后续断言。
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
  });

  testWidgets('E 解析带入的日期直存：来源仍是 filename（未被 onChanged 误清）', (tester) async {
    final repo = _FakeLabRepo();
    await pump(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedItems: seed,
        seedFileName: '血常规_2024.03.05.pdf',
      ),
    );
    // 不碰日期框，直接保存。
    await tapSave(tester);

    expect(repo.saved.single['date'], '2024-03-05');
    expect(repo.dateSources, ['filename']);
  });
}

class _FakeLabRepo extends LabRepository {
  final List<Map<String, dynamic>> saved = [];
  final List<String> dateSources = [];

  @override
  Future<RecordInsertResult> insertWithDedupe({
    required String date,
    String? hospital,
    String source = 'manual',
    required List<Map<String, dynamic>> items,
  }) async {
    saved.add({
      'date': date,
      'hospital': hospital,
      'source': source,
      'items': items,
    });
    return const RecordInsertResult.created('lab-test');
  }

  @override
  Future<void> setDateSource(String labId, String source) async {
    dateSources.add(source);
  }
}
