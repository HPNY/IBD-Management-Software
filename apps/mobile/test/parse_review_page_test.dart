import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/parse/parse_review.dart';
import 'package:ibd_mobile/features/parse/parse_review_page.dart';

class _FakeReviewRepo extends ParseReviewQueueRepository {
  _FakeReviewRepo(this.entries);

  final List<ParseReviewEntry> entries;

  @override
  Future<List<ParseReviewEntry>> list({ParseReviewStatus? status}) async =>
      status == null
          ? List.of(entries)
          : entries.where((e) => e.status == status).toList();

  @override
  Future<int> countPending() async => entries.where((e) => e.isPending).length;

  @override
  Future<void> markManualFixed(String id, {String? note}) async {
    final i = entries.indexWhere((e) => e.id == id);
    entries[i] = entries[i].copyWith(
      status: ParseReviewStatus.manualFixed,
      note: note,
    );
  }

  @override
  Future<void> reopen(String id) async {
    final i = entries.indexWhere((e) => e.id == id);
    entries[i] = entries[i].copyWith(status: ParseReviewStatus.pending);
  }

  @override
  Future<void> remove(String id) async {
    entries.removeWhere((e) => e.id == id);
  }
}

ParseReviewEntry _entry({
  required String id,
  required String fileName,
  ParseReviewStatus status = ParseReviewStatus.pending,
  int failCount = 1,
  List<String> missing = const ['全部指标'],
  String? reason = '未解析出任何检验指标',
}) =>
    ParseReviewEntry(
      id: id,
      fileName: fileName,
      missingFields: missing,
      reason: reason,
      addedAt: DateTime(2026, 12, 21, 10, 30),
      updatedAt: DateTime(2026, 12, 21, 10, 30),
      status: status,
      failCount: failCount,
    );

void main() {
  testWidgets('列出待核对条目并可标记已人工修正', (tester) async {
    final repo = _FakeReviewRepo([
      _entry(id: 'a', fileName: '血常规_2026-12.pdf', failCount: 2),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: ParseReviewPage(repo: repo)),
    );
    await tester.pumpAndSettle();

    expect(find.text('解析待核对'), findsOneWidget);
    expect(find.text('血常规_2026-12.pdf'), findsOneWidget);
    expect(find.textContaining('缺失：全部指标'), findsOneWidget);
    expect(find.textContaining('失败 2 次'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, '待核对'), findsOneWidget);
    expect(find.text('待核对'), findsNWidgets(2));

    await tester.tap(find.text('标记已人工修正'));
    await tester.pumpAndSettle();
    expect(find.text('标记已修正'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '已在录入页补录 7 项');
    await tester.tap(find.text('标记已修正'));
    await tester.pumpAndSettle();

    expect(repo.entries.single.status, ParseReviewStatus.manualFixed);
    expect(repo.entries.single.note, '已在录入页补录 7 项');
    expect(find.widgetWithText(FilterChip, '已人工修正'), findsOneWidget);
    expect(find.text('重新打开'), findsOneWidget);
  });

  testWidgets('空队列显示引导文案', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ParseReviewPage(repo: _FakeReviewRepo([]))),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('暂无待核对记录'), findsOneWidget);
  });

  testWidgets('筛选已修正只显示对应状态', (tester) async {
    final repo = _FakeReviewRepo([
      _entry(id: 'a', fileName: '待核对报告.pdf'),
      _entry(
        id: 'b',
        fileName: '已修正报告.pdf',
        status: ParseReviewStatus.manualFixed,
        missing: const ['日期'],
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: ParseReviewPage(repo: repo)),
    );
    await tester.pumpAndSettle();
    expect(find.text('待核对报告.pdf'), findsOneWidget);
    expect(find.text('已修正报告.pdf'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, '待核对'));
    await tester.pumpAndSettle();
    expect(find.text('待核对报告.pdf'), findsOneWidget);
    expect(find.text('已修正报告.pdf'), findsNothing);
  });
}
