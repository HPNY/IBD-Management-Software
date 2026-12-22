import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_dictionary.dart';
import 'package:ibd_mobile/core/lab/lab_panels.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

class _FakeLabRepository extends LabRepository {
  final List<Map<String, dynamic>> saved = [];

  @override
  Future<String> insert({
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
    return 'lab-dict-1';
  }
}

Future<void> _pumpEntry(WidgetTester tester, LabEntryPage page) async {
  tester.view.physicalSize = const Size(390, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
  await tester.pump();
}

/// V13-07 UI 验收：录入面板可选指标数＝字典可选数，勾选后走同一保存链路。
void main() {
  testWidgets('录入面板可选指标数＝字典可选 26 项', (tester) async {
    await _pumpEntry(tester, LabEntryPage(labRepo: _FakeLabRepository()));

    // 套餐 6 个 + 字典可选 26 个 FilterChip
    expect(find.byType(FilterChip), findsNWidgets(kLabPanels.length + 26));
    expect(find.text('已选 0 / 26 项'), findsOneWidget);
    for (final m in kOptionalLabMetrics) {
      expect(find.text(m.name), findsWidgets, reason: '缺少可选指标 ${m.code}');
    }
  });

  testWidgets('勾选字典指标生成输入行并随保存入库', (tester) async {
    final repo = _FakeLabRepository();
    await _pumpEntry(tester, LabEntryPage(labRepo: repo));

    await tester.tap(find.widgetWithText(FilterChip, '甘油三酯'));
    await tester.pump();
    expect(find.text('已选 1 / 26 项'), findsOneWidget);
    // chip + 输入行标题各一处
    expect(find.text('甘油三酯'), findsNWidgets(2));

    final row = find.ancestor(
      of: find.text('甘油三酯'),
      matching: find.byType(Card),
    );
    expect(row, findsOneWidget);
    await tester.enterText(
      find.descendant(of: row, matching: find.byType(TextFormField)),
      '2.5',
    );
    await tester.pump();

    await tester.tap(find.text('保存本次检验到本机'));
    await tester.pumpAndSettle();

    expect(repo.saved, hasLength(1));
    final items = repo.saved.single['items'] as List<Map<String, dynamic>>;
    expect(items, hasLength(1));
    expect(items.single['nameNorm'], '甘油三酯');
    expect(items.single['value'], 2.5);
    expect(items.single['unit'], 'mmol/L');
  });
}
