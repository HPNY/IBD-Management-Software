// R14-06：趋势页的时间范围与同轴叠加口径（PRD §2.1.3 :298-300）。
//
// 只做纯计算，不依赖 Flutter：时间窗口、窗口内过滤、用药变更节点日期，
// 三件事都能单测，页面只负责画。

/// 时间范围。3M / 6M / 1Y / 全部；[months] 为 null 表示不过滤。
enum TrendWindow {
  m3('3M', 3),
  m6('6M', 6),
  y1('1Y', 12),
  all('全部', null);

  const TrendWindow(this.label, this.months);

  final String label;
  final int? months;
}

/// 同轴叠加的指标上限（PRD 只要求 2–3 个，界面按 3 个封顶）。
const int kTrendMaxOverlayMetrics = 3;

/// 窗口起点（含）。[months] 为 null 时返回 null，表示不过滤。
DateTime? trendWindowStart(TrendWindow window, DateTime now) {
  final months = window.months;
  if (months == null) return null;
  return DateTime(now.year, now.month - months, now.day);
}

/// 只保留窗口内的检验行（含起点当天）；日期无效的行丢弃。
List<Map<String, dynamic>> trendSeriesInWindow(
  Iterable<Map<String, dynamic>> rows,
  TrendWindow window, {
  DateTime? now,
}) {
  final start = trendWindowStart(window, now ?? DateTime.now());
  if (start == null) return rows.toList();
  final out = <Map<String, dynamic>>[];
  for (final row in rows) {
    final date = DateTime.tryParse('${row['date']}');
    if (date == null) continue;
    if (!date.isBefore(start)) out.add(row);
  }
  return out;
}

/// 用药变更节点的日期（升序、去重、丢弃无效日期）。
///
/// 图表上按这些日期画竖线；同一日期多次变更只画一条。
List<DateTime> trendChangeDates(Iterable<Map<String, dynamic>> changes) {
  final set = <String>{};
  final out = <DateTime>[];
  for (final row in changes) {
    final raw = '${row['change_date'] ?? row['date'] ?? ''}';
    final date = DateTime.tryParse(raw);
    if (date == null) continue;
    final key = date.toIso8601String().substring(0, 10);
    if (!set.add(key)) continue;
    out.add(DateTime(date.year, date.month, date.day));
  }
  out.sort((a, b) => a.compareTo(b));
  return out;
}
