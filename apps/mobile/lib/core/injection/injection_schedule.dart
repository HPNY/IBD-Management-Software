library;

/// V13-20：注射排期「医嘱/预约优先」（PRD §2.2.3）。
///
/// 三条不可改写的边界（改这里必须先改 PRD）：
/// 1. next_appointment 存在时它就是下次注射日期，产品不改写医嘱；
/// 2. 上次实际日期 + 56 天（每 8 周）只是参考值，与预约不一致时
///    保留预约日期、只提示「参考位移 N 天」，不改日期；
/// 3. 旧数据没有预约字段时回退到最早未完成计划日期，不报错。

/// 唯一合法的排期规则：医嘱/预约优先。
const String kScheduleRuleDoctorPriority = 'doctor_order_priority';

/// 旧数据 / 未设预约时使用的派生规则（只读，不落库）。
const String kScheduleRuleDerived = 'derived';

/// 8 周参考间隔（天）。只用于校验提示，不用于改写日期。
const int kReferenceIntervalDays = 56;

/// 偏差原因枚举（PRD §3.1 Injection.deviationReason，7 值 + 不填）。
class DeviationReasonOption {
  const DeviationReasonOption(this.code, this.label);

  final String code;
  final String label;
}

const List<DeviationReasonOption> kDeviationReasons = [
  DeviationReasonOption('doctor_adjusted', '医嘱调整'),
  DeviationReasonOption('appointment_conflict', '预约或门诊冲突'),
  DeviationReasonOption('illness', '身体不适或感染'),
  DeviationReasonOption('travel_work', '出差·出行·工作学习'),
  DeviationReasonOption('forgot', '忘记或错过'),
  DeviationReasonOption('supply', '药物供应或取药'),
  DeviationReasonOption('other', '其他'),
];

/// 偏差原因码 → 中文标签；未知或空返回 null（不猜）。
String? deviationReasonLabel(String? code) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return null;
  for (final r in kDeviationReasons) {
    if (r.code == c) return r.label;
  }
  return null;
}

/// 偏差原因码自检（V13-44）：空 = 未填，合法；7 值之外返回错误文案。
///
/// 只校验编码，不猜语义：未知码必须由调用方拒绝，不能落库。
String? deviationReasonIssue(String? code) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return null;
  for (final r in kDeviationReasons) {
    if (r.code == c) return null;
  }
  return '偏差原因不在 7 值枚举内：$c';
}

/// 偏差天数 = 实际日期 − 计划/预约日期（正=延后、负=提前）。
///
/// 基准优先取预约日期（医嘱优先）；没有预约才用计划日期。
/// 任一侧日期解析失败返回 null（不臆造 0）。
int? deviationDaysBetween({
  required String plannedDate,
  String? appointmentDate,
  required String actualDate,
}) {
  final appt = (appointmentDate ?? '').trim();
  final base = _parseDay(appt.isEmpty ? plannedDate : appt);
  final actual = _parseDay(actualDate);
  if (base == null || actual == null) return null;
  return actual.difference(base).inDays;
}

/// 偏差天数 → 文案；0 = 准时。
String deviationLabel(int? days) {
  if (days == null) return '偏差未记录';
  if (days == 0) return '准时';
  if (days > 0) return '延后 $days 天';
  return '提前 ${-days} 天';
}

/// 下次注射的解析结果：日期 + 来源 + 参考位移提示。
class NextInjection {
  const NextInjection({
    required this.date,
    required this.fromAppointment,
    this.referenceNote,
  });

  /// ISO 日期（yyyy-MM-dd）。
  final String date;

  /// true = 来自医嘱/预约；false = 由计划日期派生。
  final bool fromAppointment;

  /// 与 8 周参考值不一致时的提示（一致或无法计算时为 null）。
  final String? referenceNote;

  String get sourceLabel => fromAppointment ? '来自预约（医嘱优先）' : '按 8 周计划推算';
}

/// 从注射记录里解析「下次注射」。
///
/// 规则：
/// - 只看未完成（actual_date 为空）的行；
/// - 其中最早的一行是下次注射；若该行有 next_appointment 就用它；
/// - 没有未完成行返回 null（由调用方决定文案，不猜日期）；
/// - 有上一次实际注射日期时，额外给出「+56 天参考值」差异提示。
NextInjection? resolveNextInjection(
  Iterable<Map<String, dynamic>> rows, {
  DateTime? now,
}) {
  final pending = rows
      .where((r) => (r['actual_date'] ?? '').toString().trim().isEmpty)
      .toList()
    ..sort((a, b) => (a['planned_date'] ?? '')
        .toString()
        .compareTo((b['planned_date'] ?? '').toString()));
  if (pending.isEmpty) return null;

  final first = pending.first;
  final appointment = (first['next_appointment'] ?? '').toString().trim();
  final planned = (first['planned_date'] ?? '').toString().trim();

  // 参考基准：上一次实际注射日期（没有则用本行计划日期，仅作提示）。
  String? lastActual;
  for (final r in rows) {
    final a = (r['actual_date'] ?? '').toString().trim();
    if (a.isEmpty) continue;
    if (a.compareTo(planned) <= 0) {
      if (lastActual == null || a.compareTo(lastActual) > 0) {
        lastActual = a;
      }
    }
  }

  if (appointment.isNotEmpty) {
    return NextInjection(
      date: appointment,
      fromAppointment: true,
      referenceNote: referenceShiftNote(
        lastActualDate: lastActual,
        nextAppointment: appointment,
      ),
    );
  }
  if (planned.isEmpty) return null;
  return NextInjection(
    date: planned,
    fromAppointment: false,
    referenceNote: referenceShiftNote(
      lastActualDate: lastActual,
      nextAppointment: planned,
    ),
  );
}

/// 「上次实际 + 56 天」参考值与预约/计划日期不一致时的提示。
///
/// 一致返回 null（不刷屏）；只描述差异，不改任何日期。
String? referenceShiftNote({
  required String? lastActualDate,
  required String nextAppointment,
}) {
  final last = _parseDay(lastActualDate ?? '');
  final appt = _parseDay(nextAppointment);
  if (last == null || appt == null) return null;
  final reference = last.add(const Duration(days: kReferenceIntervalDays));
  final shift = appt.difference(reference).inDays;
  if (shift == 0) return null;
  final dir = shift > 0 ? '预约延后' : '预约提前';
  final ref = _iso(reference);
  return '与 8 周参考值（$ref）相差 ${shift.abs()} 天，已按$dir记录，未改动医嘱';
}

DateTime? _parseDay(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final d = DateTime.tryParse(s);
  if (d == null) return null;
  return DateTime(d.year, d.month, d.day);
}

const String _digitZero = '0';

String _pad2(int n) {
  final s = n.toString();
  return s.length >= 2 ? s : _digitZero + s;
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, _digitZero)}-${_pad2(d.month)}-${_pad2(d.day)}';
