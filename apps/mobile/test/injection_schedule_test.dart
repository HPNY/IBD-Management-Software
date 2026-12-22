import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/injection/injection_schedule.dart';

Map<String, dynamic> row({
  required String planned,
  String? actual,
  String? appointment,
}) =>
    {
      'planned_date': planned,
      'actual_date': actual,
      'next_appointment': appointment,
    };

void main() {
  test('偏差原因 7 值固定且未知码不猜', () {
    expect(kDeviationReasons.length, 7);
    expect(kDeviationReasons.map((e) => e.code).toSet().length, 7);
    expect(deviationReasonLabel('illness'), '身体不适或感染');
    expect(deviationReasonLabel(' doctor_adjusted '), '医嘱调整');
    expect(deviationReasonLabel('unknown_code'), isNull);
    expect(deviationReasonLabel(''), isNull);
    expect(deviationReasonLabel(null), isNull);
    // V13-44：空 = 未填（合法），枚举外必须报错，不猜。
    expect(deviationReasonIssue(null), isNull);
    expect(deviationReasonIssue('  '), isNull);
    expect(deviationReasonIssue('illness'), isNull);
    expect(deviationReasonIssue('unknown_code'), contains('7 值'));
  });

  test('V13-44：偏差天数正负与 0 天（计划 11-14、实际 11-19 → +5）', () {
    expect(
      deviationDaysBetween(plannedDate: '2026-11-14', actualDate: '2026-11-19'),
      5,
    );
    expect(deviationLabel(5), '延后 5 天');
    expect(
      deviationDaysBetween(
        plannedDate: '2026-01-01',
        appointmentDate: '2026-01-05',
        actualDate: '2026-01-10',
      ),
      5,
      reason: '基准取预约',
    );
    expect(deviationLabel(0), '准时');
  });

  test('偏差天数：实际 − 计划/预约，预约优先', () {
    expect(
      deviationDaysBetween(plannedDate: '2026-01-01', actualDate: '2026-02-01'),
      31,
    );
    expect(
      deviationDaysBetween(
        plannedDate: '2026-01-01',
        appointmentDate: '2026-01-20',
        actualDate: '2026-02-01',
      ),
      12,
    );
    expect(
      deviationDaysBetween(
        plannedDate: '2026-01-01',
        appointmentDate: '2026-01-20',
        actualDate: '2026-01-18',
      ),
      -2,
    );
    // 解析失败不臆造 0。
    expect(
      deviationDaysBetween(plannedDate: 'not-a-date', actualDate: '2026-02-01'),
      isNull,
    );
    expect(
      deviationDaysBetween(plannedDate: '2026-01-01', actualDate: ''),
      isNull,
    );
  });

  test('偏差文案：未记录 / 准时 / 延后 / 提前', () {
    expect(deviationLabel(null), '偏差未记录');
    expect(deviationLabel(0), '准时');
    expect(deviationLabel(3), '延后 3 天');
    expect(deviationLabel(-2), '提前 2 天');
  });

  test('下次注射：预约优先，未设预约回退计划日期', () {
    final rows = [
      row(planned: '2026-05-01'),
      row(planned: '2026-03-01', appointment: '2026-03-06'),
      row(planned: '2026-02-01', actual: '2026-02-01'),
    ];
    final next = resolveNextInjection(rows);
    expect(next, isNotNull);
    expect(next!.date, '2026-03-06');
    expect(next.fromAppointment, isTrue);
    expect(next.sourceLabel, '来自预约（医嘱优先）');
    expect(next.referenceNote, isNotNull);
    expect(next.referenceNote, contains('未改动医嘱'));

    final fallback = resolveNextInjection([
      row(planned: '2026-03-01'),
    ]);
    expect(fallback!.date, '2026-03-01');
    expect(fallback.fromAppointment, isFalse);
    expect(fallback.sourceLabel, '按 8 周计划推算');

    expect(
        resolveNextInjection(
            [row(planned: '2026-02-01', actual: '2026-02-01')]),
        isNull);
    expect(resolveNextInjection(const []), isNull);
  });

  test('8 周参考值：一致不提示，不一致只提示位移', () {
    // 2026-03-01 + 56 天 = 2026-04-26
    expect(
      referenceShiftNote(
          lastActualDate: '2026-03-01', nextAppointment: '2026-04-26'),
      isNull,
    );
    final later = referenceShiftNote(
      lastActualDate: '2026-03-01',
      nextAppointment: '2026-05-03',
    );
    expect(later, contains('相差 7 天'));
    expect(later, contains('预约延后'));
    final earlier = referenceShiftNote(
      lastActualDate: '2026-03-01',
      nextAppointment: '2026-04-23',
    );
    expect(earlier, contains('相差 3 天'));
    expect(earlier, contains('预约提前'));
    expect(
      referenceShiftNote(lastActualDate: null, nextAppointment: '2026-04-23'),
      isNull,
    );
  });
}
