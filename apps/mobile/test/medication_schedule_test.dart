import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/notify/medication_schedule.dart';

void main() {
  final now = DateTime(2026, 12, 22, 10, 0); // 周二

  group('R14-10 频次解析', () {
    test('从频次文本识别每日/隔日/每周/按需，未知不猜', () {
      expect(medicationCadenceOf('每日一次 · 早08:00'), MedicationCadence.daily);
      expect(medicationCadenceOf('每日两次 · 早08:00 / 午12:00'),
          MedicationCadence.daily);
      expect(medicationCadenceOf('隔日一次 · 早09:00'),
          MedicationCadence.everyOtherDay);
      expect(medicationCadenceOf('每周一次 · 早10:00'), MedicationCadence.weekly);
      expect(medicationCadenceOf('按需'), MedicationCadence.asNeeded);
      expect(medicationCadenceOf('必要时服用'), MedicationCadence.asNeeded);
      expect(medicationCadenceOf(''), MedicationCadence.unknown);
      expect(medicationCadenceOf('qn'), MedicationCadence.unknown);
      expect(medicationCadenceLabel(MedicationCadence.everyOtherDay), '隔日');
    });

    test('解析服药时间点：多槽位升序、去重、非法忽略、无槽位回退', () {
      expect(medicationSlotTimes('每日两次 · 晚20:00 / 早08:00'), [
        (hour: 8, minute: 0),
        (hour: 20, minute: 0),
      ]);
      expect(medicationSlotTimes('每日两次 · 早08:00 / 早08:00'), [
        (hour: 8, minute: 0),
      ]);
      expect(medicationSlotTimes('每日一次 · 早25:00', fallbackHour: 9), [
        (hour: 9, minute: 0),
      ]);
      expect(medicationSlotTimes('每日一次', fallbackHour: 7), [
        (hour: 7, minute: 0),
      ]);
      expect(medicationSlotTimes('每日一次', fallbackHour: 99), [
        (hour: 9, minute: 0),
      ]);
      expect(medicationFallbackHourLabel(6), '06:00');
      expect(medicationFallbackHourLabel(99), '09:00');
    });
  });

  group('R14-10 提醒计划', () {
    test('每日：今日未到点取今日、已过取明日，且按系统每日重复', () {
      final evening = medicationReminderPlan(
        {'frequency': '每日一次 · 晚20:00'},
        now: now,
      )!;
      expect(evening.cadence, MedicationCadence.daily);
      expect(evening.repeating, isTrue);
      expect(evening.times, [DateTime(2026, 12, 22, 20)]);

      final morning = medicationReminderPlan(
        {'frequency': '每日一次 · 早09:00'},
        now: now,
      )!;
      expect(morning.times, [DateTime(2026, 12, 23, 9)]);
    });

    test('未知频次按每日兜底，文案仍标注未标注', () {
      final plan = medicationReminderPlan({'frequency': 'qn'}, now: now)!;
      expect(plan.cadence, MedicationCadence.unknown);
      expect(plan.repeating, isTrue);
      expect(plan.times.single, DateTime(2026, 12, 23, 9));
    });

    test('隔日：从下一个服药日开始每两天一次，不落过去时刻', () {
      final plan = medicationReminderPlan(
        {'frequency': '隔日一次 · 早09:00'},
        now: now,
      )!;
      expect(plan.cadence, MedicationCadence.everyOtherDay);
      expect(plan.repeating, isFalse);
      expect(plan.times.first, DateTime(2026, 12, 24, 9));
      expect(plan.times[1].difference(plan.times.first).inDays, 2);
      expect(plan.times.every((t) => t.isAfter(now)), isTrue);
      expect(plan.times.length, lessThanOrEqualTo(16));
    });

    test('每周：保持同一星期几，间隔 7 天', () {
      final plan = medicationReminderPlan(
        {'frequency': '每周一次 · 早09:00'},
        now: now,
      )!;
      expect(plan.cadence, MedicationCadence.weekly);
      expect(plan.times.first, DateTime(2026, 12, 29, 9));
      expect(plan.times[1].difference(plan.times.first).inDays, 7);
      expect(plan.times.every((t) => t.weekday == DateTime.tuesday), isTrue);
    });

    test('按需不设提醒，多条药物计划跳过按需项', () {
      expect(medicationReminderPlan({'frequency': '按需'}, now: now), isNull);
      final plans = medicationReminderPlans(
        [
          {'frequency': '每日一次 · 早08:00'},
          {'frequency': '按需'},
          {'frequency': '每周一次 · 早09:00'},
        ],
        now: now,
      );
      expect(plans.length, 2);
      expect(plans.first.cadence, MedicationCadence.daily);
      expect(plans.last.cadence, MedicationCadence.weekly);
    });

    test('设置页摘要按频次计数', () {
      expect(medicationReminderSummary(const []), '当前没有在用药物');
      expect(
        medicationReminderSummary([
          {'frequency': '每日一次'},
          {'frequency': '每日两次'},
          {'frequency': '隔日一次'},
          {'frequency': '每周一次'},
          {'frequency': '按需'},
          {'frequency': 'qn'},
        ]),
        '每日 2 条 · 隔日 1 条 · 每周 1 条 · 未标注 1 条（按每日提醒） · 按需 1 条（不提醒）',
      );
    });
  });
}
