import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/lab/trend_window.dart';

void main() {
  group('R14-06 时间窗口', () {
    test('四档标签与月数：3M/6M/1Y/全部', () {
      expect(TrendWindow.values.map((w) => w.label).toList(),
          ['3M', '6M', '1Y', '全部']);
      expect(
          TrendWindow.values.map((w) => w.months).toList(), [3, 6, 12, null]);
    });

    test('窗口起点按自然月回退，全部为 null', () {
      final now = DateTime(2026, 12, 22);
      expect(trendWindowStart(TrendWindow.m3, now), DateTime(2026, 9, 22));
      expect(trendWindowStart(TrendWindow.m6, now), DateTime(2026, 6, 22));
      expect(trendWindowStart(TrendWindow.y1, now), DateTime(2025, 12, 22));
      expect(trendWindowStart(TrendWindow.all, now), isNull);
    });

    test('窗口过滤含起点当天、丢弃无效日期', () {
      final rows = [
        {'date': '2025-12-21', 'value': 1.0},
        {'date': '2025-12-22', 'value': 2.0},
        {'date': '2026-06-01', 'value': 3.0},
        {'date': 'not-a-date', 'value': 4.0},
      ];
      final kept = trendSeriesInWindow(
        rows,
        TrendWindow.y1,
        now: DateTime(2026, 12, 22),
      );
      expect(kept.map((r) => r['date']).toList(), ['2025-12-22', '2026-06-01']);
      expect(trendSeriesInWindow(rows, TrendWindow.all).length, 4);
    });

    test('用药变更节点去重、升序，兼容 date 列', () {
      final dates = trendChangeDates([
        {'change_date': '2026-05-01'},
        {'change_date': '2026-03-01'},
        {'change_date': '2026-05-01'},
        {'date': '2026-04-15'},
        {'change_date': ''},
      ]);
      expect(dates.map((d) => d.toIso8601String().substring(0, 10)).toList(),
          ['2026-03-01', '2026-04-15', '2026-05-01']);
    });
  });
}
