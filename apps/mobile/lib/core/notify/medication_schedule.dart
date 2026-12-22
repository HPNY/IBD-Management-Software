// R14-10：给药频次 ↔ 用药提醒联动（纯函数，不依赖 Flutter，便于单测）。
//
// 口径：提醒按每条在用药物「frequency」文本里记录的给药频次生成——
// 每日（一次/两次/三次）按当天的服药时间点重复；隔日按两天一次；
// 每周一次按同一星期几；按需不设提醒（只记录）。
// 频次文本由用药编辑页生成（如「每日两次 · 早08:00 / 午12:00」），
// 文本里没有可识别频次时按「每日」兜底，保持既有提醒行为不变。

/// 给药频次（从 `medications.frequency` 文本解析）。
enum MedicationCadence {
  daily('daily', '每日'),
  everyOtherDay('every_other_day', '隔日'),
  weekly('weekly', '每周'),
  asNeeded('as_needed', '按需'),
  unknown('unknown', '未标注');

  const MedicationCadence(this.code, this.label);

  final String code;
  final String label;
}

/// 频次文本 → 给药频次；无法识别返回 [MedicationCadence.unknown]（不猜）。
MedicationCadence medicationCadenceOf(String? frequency) {
  final text = (frequency ?? '').trim();
  if (text.isEmpty) return MedicationCadence.unknown;
  if (text.contains('隔日')) return MedicationCadence.everyOtherDay;
  if (text.contains('每周')) return MedicationCadence.weekly;
  if (text.contains('按需') || text.contains('必要时') || text.contains('prn')) {
    return MedicationCadence.asNeeded;
  }
  if (text.contains('每日') || text.contains('每天')) {
    return MedicationCadence.daily;
  }
  return MedicationCadence.unknown;
}

/// 展示用文案：未知频次按「每日」提醒，但文案要说明是兜底。
String medicationCadenceLabel(MedicationCadence cadence) => cadence.label;

/// 从频次文本里解析服药时间点（「早08:00 / 午12:00」）；无有效时间点时
/// 回退为单个 [fallbackHour]:00（与既有「用药提醒时刻」设置一致）。
List<({int hour, int minute})> medicationSlotTimes(
  String? frequency, {
  int fallbackHour = 9,
}) {
  final text = frequency ?? '';
  final pattern = RegExp(r'[早午晚夜]\s*(\d{1,2})[:：](\d{2})');
  final seen = <String>{};
  final slots = <({int hour, int minute})>[];
  for (final m in pattern.allMatches(text)) {
    final hour = int.tryParse(m.group(1) ?? '');
    final minute = int.tryParse(m.group(2) ?? '');
    if (hour == null || minute == null) continue;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) continue;
    final key = '$hour:$minute';
    if (!seen.add(key)) continue;
    slots.add((hour: hour, minute: minute));
  }
  if (slots.isEmpty) {
    final h = (fallbackHour < 0 || fallbackHour > 23) ? 9 : fallbackHour;
    return [(hour: h, minute: 0)];
  }
  slots
      .sort((a, b) => a.hour == b.hour ? a.minute - b.minute : a.hour - b.hour);
  return slots;
}

/// 一条用药提醒计划：频次、时间点、触发时刻（已过滤掉不晚于 now 的时刻）。
class MedicationReminderPlan {
  const MedicationReminderPlan({
    required this.cadence,
    required this.hour,
    required this.minute,
    required this.times,
    required this.repeating,
  });

  final MedicationCadence cadence;
  final int hour;
  final int minute;
  final List<DateTime> times;

  /// true = 每日重复（交给系统按「时刻」重复，无需排满未来若干天）。
  final bool repeating;

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

/// 计算某条用药的提醒计划。
///
/// - 每日：返回下一次该时间点，`repeating = true`（系统按时刻每日重复）。
/// - 隔日 / 每周：返回 [horizonDays] 天内的一次性时刻，`repeating = false`。
/// - 按需：不返回计划（不设提醒，只记录）。
MedicationReminderPlan? medicationReminderPlan(
  Map<String, dynamic> medication, {
  DateTime? now,
  int fallbackHour = 9,
  int horizonDays = 30,
}) {
  final anchor = now ?? DateTime.now();
  final frequency = '${medication['frequency'] ?? ''}';
  final cadence = medicationCadenceOf(frequency);
  if (cadence == MedicationCadence.asNeeded) return null;
  final slots = medicationSlotTimes(frequency, fallbackHour: fallbackHour);
  final slot = slots.first;

  if (cadence == MedicationCadence.daily ||
      cadence == MedicationCadence.unknown) {
    var next =
        DateTime(anchor.year, anchor.month, anchor.day, slot.hour, slot.minute);
    if (!next.isAfter(anchor)) next = next.add(const Duration(days: 1));
    return MedicationReminderPlan(
      cadence: cadence,
      hour: slot.hour,
      minute: slot.minute,
      times: [next],
      repeating: true,
    );
  }

  final times = <DateTime>[];
  final step = cadence == MedicationCadence.everyOtherDay ? 2 : 7;
  for (var d = 0; d <= horizonDays; d += step) {
    final day = DateTime(anchor.year, anchor.month, anchor.day + d);
    final fire = DateTime(day.year, day.month, day.day, slot.hour, slot.minute);
    if (fire.isAfter(anchor)) times.add(fire);
    if (times.length >= 30) break;
  }
  return MedicationReminderPlan(
    cadence: cadence,
    hour: slot.hour,
    minute: slot.minute,
    times: times,
    repeating: false,
  );
}

/// 多条用药的提醒计划（顺序与传入一致，按需药物不产生计划）。
List<MedicationReminderPlan> medicationReminderPlans(
  Iterable<Map<String, dynamic>> medications, {
  DateTime? now,
  int fallbackHour = 9,
  int horizonDays = 30,
}) {
  final plans = <MedicationReminderPlan>[];
  for (final m in medications) {
    final plan = medicationReminderPlan(
      m,
      now: now,
      fallbackHour: fallbackHour,
      horizonDays: horizonDays,
    );
    if (plan != null) plans.add(plan);
  }
  return plans;
}

/// 设置页摘要：各频次各几条（按需只提示不提醒）。
String medicationReminderSummary(
  Iterable<Map<String, dynamic>> medications, {
  int fallbackHour = 9,
}) {
  var daily = 0;
  var everyOther = 0;
  var weekly = 0;
  var asNeeded = 0;
  var unknown = 0;
  var count = 0;
  for (final m in medications) {
    count++;
    switch (medicationCadenceOf('${m['frequency'] ?? ''}')) {
      case MedicationCadence.daily:
        daily++;
      case MedicationCadence.everyOtherDay:
        everyOther++;
      case MedicationCadence.weekly:
        weekly++;
      case MedicationCadence.asNeeded:
        asNeeded++;
      case MedicationCadence.unknown:
        unknown++;
    }
  }
  if (count == 0) return '当前没有在用药物';
  final parts = <String>[];
  if (daily > 0) parts.add('每日 $daily 条');
  if (everyOther > 0) parts.add('隔日 $everyOther 条');
  if (weekly > 0) parts.add('每周 $weekly 条');
  if (unknown > 0) parts.add('未标注 $unknown 条（按每日提醒）');
  if (asNeeded > 0) parts.add('按需 $asNeeded 条（不提醒）');
  return parts.join(' · ');
}

/// 兜底时刻文案（设置页展示用）：非法小时按 9 点。
String medicationFallbackHourLabel(int fallbackHour) {
  final h = (fallbackHour < 0 || fallbackHour > 23) ? 9 : fallbackHour;
  return '${h.toString().padLeft(2, '0')}:00';
}
