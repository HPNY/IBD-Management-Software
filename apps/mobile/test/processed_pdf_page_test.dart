import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/parse/processed_pdf.dart';
import 'package:ibd_mobile/features/parse/processed_pdf_page.dart';

class _FakeRepo extends ProcessedPdfRepository {
  _FakeRepo(this._rows);

  final List<ProcessedPdfEntry> _rows;

  final List<String> marked = [];
  final List<String> removed = [];

  @override
  Future<List<ProcessedPdfEntry>> list({
    ProcessedPdfStatus? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final filtered = status == null
        ? _rows
        : _rows.where((e) => e.status == status).toList();
    return filtered.skip(offset).take(limit).toList();
  }

  @override
  Future<void> markStatus(String id, ProcessedPdfStatus status,
      {String? note}) async {
    marked
        .add('${_rows.firstWhere((e) => e.id == id).fileName}:${status.code}');
  }

  @override
  Future<void> remove(String id) async {
    removed.add(id);
  }
}

ProcessedPdfEntry _entry(String id, String name, ProcessedPdfStatus status) =>
    ProcessedPdfEntry(
      id: id,
      fileName: name,
      fileSize: 2048,
      reportDate: '2026-12-01',
      kind: ProcessedPdfKind.lab,
      dedupeKey: 'lab|2026-12-01|CRP',
      processedAt: DateTime(2026, 12, 1, 9, 30),
      status: status,
      resultSummary: '[{"name":"超敏C反应蛋白","value":"3.1"}]',
      note: null,
    );

void main() {
  testWidgets('列出清单：状态、去重键、解析结果都可查', (tester) async {
    final repo = _FakeRepo([
      _entry('1', 'a.pdf', ProcessedPdfStatus.done),
      _entry('2', 'b.pdf', ProcessedPdfStatus.skippedDuplicate),
    ]);
    await tester.pumpWidget(MaterialApp(home: ProcessedPdfPage(repo: repo)));
    await tester.pumpAndSettle();

    expect(find.text('a.pdf'), findsOneWidget);
    expect(find.text('b.pdf'), findsOneWidget);
    // 每个状态名出现两次：筛选 chip 一次、条目状态徽标一次。
    expect(find.text('已完成'), findsNWidgets(2));
    expect(find.text('重复跳过'), findsNWidgets(2));
    expect(find.textContaining('去重键：lab|2026-12-01|CRP'), findsNWidgets(2));
    expect(find.textContaining('超敏C反应蛋白 3.1'), findsNWidgets(2));
    expect(find.textContaining('2.0 KB'), findsNWidgets(2));
  });

  testWidgets('筛选「解析失败」只显示对应状态', (tester) async {
    final repo = _FakeRepo([
      _entry('1', 'a.pdf', ProcessedPdfStatus.done),
      _entry('2', 'c.pdf', ProcessedPdfStatus.failed),
    ]);
    await tester.pumpWidget(MaterialApp(home: ProcessedPdfPage(repo: repo)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '解析失败'));
    await tester.pumpAndSettle();
    expect(find.text('c.pdf'), findsOneWidget);
    expect(find.text('a.pdf'), findsNothing);
  });

  testWidgets('空清单给出引导文案', (tester) async {
    final repo = _FakeRepo(const []);
    await tester.pumpWidget(MaterialApp(home: ProcessedPdfPage(repo: repo)));
    await tester.pumpAndSettle();

    expect(find.textContaining('暂无已处理记录'), findsOneWidget);
  });

  testWidgets('菜单可改状态与删除记录', (tester) async {
    final repo = _FakeRepo([_entry('1', 'a.pdf', ProcessedPdfStatus.done)]);
    await tester.pumpWidget(MaterialApp(home: ProcessedPdfPage(repo: repo)));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标记为「待处理」').last);
    await tester.pumpAndSettle();
    expect(repo.marked, ['a.pdf:pending']);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除这条记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(repo.removed, ['1']);
  });
}
