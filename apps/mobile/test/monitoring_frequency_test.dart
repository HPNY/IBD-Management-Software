import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/medication/monitoring_frequency.dart';

void main() {
  test('六值频率：编码唯一、标签齐备', () {
    expect(kMonitoringFrequencies.length, 6);
    expect(
      kMonitoringFrequencies.map((f) => f.code).toList(),
      ['as_directed', 'P1M', 'P3M', 'P6M', 'P12M', 'per_injection'],
    );
    expect(kMonitoringFrequencies.map((f) => f.label).toSet().length, 6);
    expect(kMonitoringFrequencies.where((f) => f.judgesOverdue).length, 4);
  });

  test('频率解析忽略大小写与连字符，未知不猜', () {
    expect(monitoringFrequencyFromCode('p1m'), MonitoringFrequency.p1m);
    expect(monitoringFrequencyFromCode('P-1M'), MonitoringFrequency.p1m);
    expect(monitoringFrequencyFromCode(' per_injection '),
        MonitoringFrequency.perInjection);
    expect(monitoringFrequencyFromCode('P2M'), isNull);
    expect(monitoringFrequencyFromCode(''), isNull);
    expect(monitoringFrequencyLabel('P3M'), '每 3 个月');
    expect(monitoringFrequencyLabel(''), '未设置频率');
    expect(monitoringFrequencyLabel('P2M'), '未识别频率（P2M）');
  });

  test('as_directed 永不逾期，只提示按医嘱复查', () {
    final status = monitoringStatus(
      lastDate: '2020-01-01',
      frequencyCode: 'as_directed',
      now: DateTime(2026, 12, 21),
    );
    expect(status.overdue, isFalse);
    expect(status.dueDate, isNull);
    expect(status.hint, contains('按医嘱复查'));
  });

  test('per_injection 不按日期判逾期', () {
    final status = monitoringStatus(
      lastDate: '2020-01-01',
      frequencyCode: 'per_injection',
      now: DateTime(2026, 12, 21),
    );
    expect(status.overdue, isFalse);
    expect(status.hint, contains('每次注射后核对'));
  });

  test('P1M：到期日当天不逾期，过期第 1 天即逾期', () {
    final onDue = monitoringStatus(
      lastDate: '2026-11-21',
      frequencyCode: 'P1M',
      now: DateTime(2026, 12, 21),
    );
    expect(onDue.dueDate, DateTime(2026, 12, 21));
    expect(onDue.overdue, isFalse);

    final oneDayLate = monitoringStatus(
      lastDate: '2026-11-21',
      frequencyCode: 'P1M',
      now: DateTime(2026, 12, 22),
    );
    expect(oneDayLate.overdue, isTrue);
    expect(oneDayLate.daysOverdue, 1);
    expect(oneDayLate.hint, contains('已逾期 1 天'));
  });

  test('P3M/P6M/P12M 月数换算正确', () {
    expect(
        monitoringStatus(
                lastDate: '2026-09-01',
                frequencyCode: 'P3M',
                now: DateTime(2026, 12, 21))
            .overdue,
        isTrue);
    expect(
        monitoringStatus(
                lastDate: '2026-09-01',
                frequencyCode: 'P3M',
                now: DateTime(2026, 12, 1))
            .overdue,
        isFalse);
    expect(
      monitoringStatus(
              lastDate: '2026-06-01',
              frequencyCode: 'P6M',
              now: DateTime(2026, 12, 2))
          .dueDate,
      DateTime(2026, 12, 1),
    );
    expect(
      monitoringStatus(
              lastDate: '2025-12-01',
              frequencyCode: 'P12M',
              now: DateTime(2026, 12, 2))
          .dueDate,
      DateTime(2026, 12, 1),
    );
  });

  test('加月夹到目标月最后一天（1/31 + 1M = 2/28，闰年 2/29）', () {
    expect(addMonthsClamped(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
    expect(addMonthsClamped(DateTime(2024, 1, 31), 1), DateTime(2024, 2, 29));
    expect(addMonthsClamped(DateTime(2026, 12, 31), 1), DateTime(2027, 1, 31));
  });

  test('频率未知或缺最近日期时不判逾期（数据不全不算逾期）', () {
    expect(
      monitoringStatus(
              lastDate: '2026-01-01',
              frequencyCode: null,
              now: DateTime(2026, 12, 21))
          .overdue,
      isFalse,
    );
    expect(
      monitoringStatus(
              lastDate: '2026-01-01',
              frequencyCode: 'P2M',
              now: DateTime(2026, 12, 21))
          .overdue,
      isFalse,
    );
    final noDate =
        monitoringStatus(frequencyCode: 'P1M', now: DateTime(2026, 12, 21));
    expect(noDate.overdue, isFalse);
    expect(noDate.hint, contains('无法判断逾期'));
  });

  test('状态文案带频率与逾期天数', () {
    expect(
      monitoringStatusLabel(monitoringStatus(
        lastDate: '2026-11-21',
        frequencyCode: 'P1M',
        now: DateTime(2026, 12, 25),
      )),
      '每 1 个月 · 逾期 4 天',
    );
    expect(
      monitoringStatusLabel(monitoringStatus(frequencyCode: 'as_directed')),
      '按医嘱',
    );
    expect(monitoringStatusLabel(monitoringStatus(frequencyCode: '')), '未设频率');
  });
}
