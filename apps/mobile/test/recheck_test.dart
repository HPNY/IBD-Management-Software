import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/notify/recheck.dart';

void main() {
  group('R14-09 复查项目解析', () {
    test('项目文本按分隔符拆分为去重列表', () {
      expect(parseRecheckItems('肠镜、粪便钙卫蛋白, 肠镜；血常规'), [
        '肠镜',
        '粪便钙卫蛋白',
        '血常规',
      ]);
      expect(parseRecheckItems('   '), isEmpty);
      expect(recheckItemsOf({'date': '2026-12-25'}), isEmpty);
      expect(
        recheckItemsOf({
          'date': '2026-12-25',
          'items': ['肠镜'],
        }),
        ['肠镜'],
      );
    });

    test('日期校验拒绝非法值', () {
      expect(isRecheckDate('2026-12-25'), isTrue);
      expect(isRecheckDate('2026-1-5'), isFalse);
      expect(isRecheckDate(''), isFalse);
    });

    test('倒计时：逾期为负、今天为 0、未来为正', () {
      final now = DateTime(2026, 12, 22);
      expect(recheckDays('2026-12-18', now: now), -4);
      expect(recheckDays('2026-12-22', now: now), 0);
      expect(recheckDays('2026-12-25', now: now), 3);
      expect(recheckDays('not-a-date', now: now), isNull);
      expect(recheckCountdownLabel(-4), '逾期 4 天');
      expect(recheckCountdownLabel(0), '今天');
      expect(recheckCountdownLabel(3), '3 天');
      expect(
        recheckCountdownOf({'date': '2026-12-25'}, now: now),
        '3 天',
      );
      expect(recheckCountdownOf({'date': 'x'}, now: now), '日期待确认');
    });
  });

  group('R14-09 最近一条复查', () {
    final now = DateTime(2026, 12, 22);

    test('取最近一条未到期，全部过期取最远的一条', () {
      final items = [
        {
          'id': 'a',
          'date': '2026-12-18',
          'items': ['肠镜']
        },
        {
          'id': 'b',
          'date': '2026-12-25',
          'items': ['钙卫蛋白']
        },
        {
          'id': 'c',
          'date': '2026-12-28',
          'items': ['复诊面诊']
        },
      ];
      expect(nearestRecheck(items, now: now)!['id'], 'b');
      expect(recheckOverdue(items.first, now: now), isTrue);
      expect(recheckOverdue(items[1], now: now), isFalse);
      expect(
        nearestRecheck([items.first], now: now)!['id'],
        'a',
      );
      expect(nearestRecheck(const [], now: now), isNull);
    });

    test('首页标题：项目 · 倒计时，无项目时只显示复查', () {
      expect(
        recheckHeadline([
          {
            'id': 'a',
            'date': '2026-12-25',
            'items': ['肠镜']
          },
        ], now: now),
        '肠镜 · 3 天',
      );
      expect(
        recheckHeadline([
          {'id': 'a', 'date': '2026-12-25'}
        ], now: now),
        '复查 · 3 天',
      );
      expect(recheckHeadline(const [], now: now), '');
      expect(
          recheckSummary({
            'date': '2026-12-25',
            'items': ['肠镜']
          }),
          '2026-12-25 · 肠镜');
    });
  });
}
