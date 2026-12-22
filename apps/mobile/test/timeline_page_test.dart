import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/timeline/timeline_event.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/analysis/timeline_page.dart';

/// 假件：不碰 SQLCipher（widget 测试跑在 FakeAsync 里，真实 I/O 不会返回）。
class _FakeTimelineRepo extends TimelineEventRepository {
  _FakeTimelineRepo(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<int> syncIncremental() async => 0;

  @override
  Future<int> rebuild() async => rows.length;

  /// 记录 olderPage 的调用（limit/cursor），供分页测试断言。
  final List<({int limit, TimelineCursor? cursor})> pageCalls = [];

  @override
  Future<TimelineWindow> window({
    int months = kTimelineDefaultMonths,
    TimelineEventType? type,
    int? limit,
    DateTime? now,
  }) async {
    final filtered = type == null
        ? rows
        : rows.where((r) => '${r['type']}' == type.code).toList();
    return splitTimelineWindow(filtered, months: months, now: now);
  }

  @override
  Future<TimelineOlderPage> olderPage({
    required int limit,
    int months = kTimelineDefaultMonths,
    TimelineEventType? type,
    TimelineCursor? cursor,
    DateTime? now,
  }) async {
    pageCalls.add((limit: limit, cursor: cursor));
    var filtered = type == null
        ? rows.toList()
        : rows.where((r) => '${r['type']}' == type.code).toList();
    final cutoff = timelineWindowCutoff(months: months, now: now);
    filtered = filtered
        .where((r) => '${r['at']}'.compareTo(cutoff) < 0)
        .toList()
      // 与 kTimelineOrderBy 同序：日期倒序 → 权重倒序 → 创建时间 → id。
      ..sort((a, b) {
        final c = '${b['at']}'.compareTo('${a['at']}');
        if (c != 0) return c;
        final w = (b['sort_weight'] as num).compareTo(a['sort_weight'] as num);
        if (w != 0) return w;
        final cr = '${a['created_at']}'.compareTo('${b['created_at']}');
        if (cr != 0) return cr;
        return '${a['id']}'.compareTo('${b['id']}');
      });
    var start = 0;
    if (cursor != null) {
      final idx = filtered.indexWhere((r) => '${r['id']}' == cursor.id);
      start = idx < 0 ? filtered.length : idx + 1;
    }
    final rest = filtered.skip(start).toList();
    final page = rest.take(limit).toList();
    return TimelineOlderPage(rows: page, hasMore: rest.length > limit);
  }
}

String day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> event(
    TimelineEventType type, DateTime at, String refId, String title,
    {Map<String, dynamic>? payload}) {
  return timelineEventRow(
    type: type,
    at: day(at),
    refId: refId,
    title: title,
    payload: payload,
    id: 'id_$refId',
    createdAt: '2026-01-01T00:00:00.000',
  );
}

void main() {
  testWidgets('时间线按九类权重渲染，并把更早事件归入历史', (tester) async {
    final now = DateTime.now();
    final recent = now.subtract(const Duration(days: 3));
    final older = DateTime(now.year - 2, 1, 10);
    final repo = _FakeTimelineRepo([
      // 同日两条：注射（80）应排在检验（50）之前。
      event(TimelineEventType.lab, recent, 'lab:X1', '检验 · 本院'),
      event(TimelineEventType.injection, recent, 'injection:I1', '注射 · 乌司奴单抗'),
      event(TimelineEventType.lab, older, 'lab:X0', '检验 · 旧院'),
    ]);

    await tester.pumpWidget(
      MaterialApp(theme: buildIbdTheme(), home: TimelinePage(repo: repo)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('近 12 个月'), findsOneWidget);
    expect(find.textContaining('历史事件（>12 个月'), findsOneWidget);
    expect(find.text('注射 · 乌司奴单抗'), findsOneWidget);
    expect(find.text('检验 · 本院'), findsOneWidget);
    expect(find.text('检验 · 旧院'), findsOneWidget);
    // 权重顺序：注射在检验之上。
    final injY = tester.getTopLeft(find.text('注射 · 乌司奴单抗')).dy;
    final labY = tester.getTopLeft(find.text('检验 · 本院')).dy;
    expect(injY, lessThan(labY));

    // 类型筛选：只看检验时注射事件消失。
    await tester.tap(find.widgetWithText(ChoiceChip, '检验'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('检验 · 本院'), findsOneWidget);
    expect(find.text('注射 · 乌司奴单抗'), findsNothing);
  });

  testWidgets('历史事件分页：首屏一页，续页不重复不丢', (tester) async {
    final now = DateTime.now();
    final repo = _FakeTimelineRepo([
      event(TimelineEventType.lab, now.subtract(const Duration(days: 2)),
          'lab:R1', '检验 · 近期'),
      event(TimelineEventType.lab, DateTime(now.year - 2, 1, 5), 'lab:O1',
          '检验 · 旧一'),
      event(TimelineEventType.lab, DateTime(now.year - 2, 2, 5), 'lab:O2',
          '检验 · 旧二'),
      event(TimelineEventType.lab, DateTime(now.year - 2, 3, 5), 'lab:O3',
          '检验 · 旧三'),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildIbdTheme(),
        home: TimelinePage(repo: repo, olderPageSize: 1),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 首屏只渲染第一页一条历史事件（最近的那条旧事件）。
    expect(find.text('检验 · 旧三'), findsOneWidget);
    expect(find.text('检验 · 旧二'), findsNothing);
    expect(find.text('检验 · 旧一'), findsNothing);
    expect(find.textContaining('加载更多历史事件（还剩 2 条）'), findsOneWidget);

    // 续页两次：游标依次推进，逐条补上且不重复。
    for (final title in ['检验 · 旧二', '检验 · 旧一']) {
      await tester.tap(find.textContaining('加载更多历史事件'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('检验 · 旧三'), findsOneWidget);
    expect(find.textContaining('已加载全部 3 条历史事件'), findsOneWidget);
    // 首屏取第一页不算 olderPage 调用；两次续页共 2 次。
    expect(repo.pageCalls.length, 2);
    expect(repo.pageCalls.map((c) => c.limit), everyElement(1));
    // 首屏已从 window 拿到 O3，续页游标从它开始，再推到 O2。
    expect(repo.pageCalls.first.cursor?.id, 'id_lab:O3');
    expect(repo.pageCalls.last.cursor?.id, 'id_lab:O2');
  });

  testWidgets('空库显示空态文案', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildIbdTheme(),
        home: TimelinePage(repo: _FakeTimelineRepo(const [])),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('暂无病程事件'), findsOneWidget);
  });

  testWidgets('R14-01：点击事件看详情，按月/按年分组不丢不重', (tester) async {
    final now = DateTime.now();
    final repo = _FakeTimelineRepo([
      event(TimelineEventType.injection, now.subtract(const Duration(days: 2)),
          'injection:I1', '注射 · 乌司奴单抗',
          payload: {'planned_date': '2026-11-01', 'note': '门诊完成'}),
      event(
          TimelineEventType.lab, DateTime(now.year, 1, 8), 'lab:X1', '检验 · 年初'),
      event(TimelineEventType.exam, DateTime(now.year - 1, 5, 6), 'exam:E1',
          '检查 · 去年'),
    ]);

    await tester.pumpWidget(
      MaterialApp(theme: buildIbdTheme(), home: TimelinePage(repo: repo)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 详情：点击卡片弹出底部面板，显示来源记录与 payload 字段。
    await tester.tap(find.text('注射 · 乌司奴单抗'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('来源记录：injection:I1'), findsOneWidget);
    expect(find.text('计划日期'), findsOneWidget);
    expect(find.text('门诊完成'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // 按年分组：同年两条 + 去年一条，事件本身不丢。
    await tester.tap(find.text('按年'));
    await tester.pump();
    expect(find.text('${now.year} 年'), findsOneWidget);
    expect(find.text('${now.year - 1} 年'), findsOneWidget);
    expect(find.text('2 条'), findsOneWidget);
    expect(find.text('注射 · 乌司奴单抗'), findsOneWidget);
    expect(find.text('检验 · 年初'), findsOneWidget);
    expect(find.text('检查 · 去年'), findsOneWidget);

    // 按月分组：近期事件所在月独立成组，仍只有一份。
    await tester.tap(find.text('按月'));
    await tester.pump();
    final monthKey = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    expect(find.text(monthKey), findsOneWidget);
    expect(find.text('注射 · 乌司奴单抗'), findsOneWidget);
    expect(find.text('检验 · 年初'), findsOneWidget);
  });
}
