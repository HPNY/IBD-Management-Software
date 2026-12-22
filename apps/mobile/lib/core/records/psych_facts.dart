/// 轻量心理筛查（PHQ-2 / GAD-2 + 受影响天数）的展示、校验与月度到期口径。
///
/// 口径（PRD §2.7.4）：PHQ-2 与 GAD-2 各 2 题、0–6 分，**≥3 提示需进一步评估**
/// （阳性应转完整量表），提示语只做提示、不给诊断结论；「月度」是产品节奏，
/// 不是指南要求，到期只提示、不强制，也不会阻塞任何其他操作。
library;

/// PHQ-2 / GAD-2 量程：各 2 题、每题 0–3，合计 0–6。
const int kPhq2Max = 6;
const int kGad2Max = 6;

/// 受影响天数：近一个月内因身体或情绪原因影响工作/日常活动的天数，0–31。
///
/// PRD §3.1 模型块原写 0–7，与「月度」口径不符（一个月最多 31 天），
/// 按工作清单 V13-34 验收改为 0–31；0 表示「这个月没有受影响的天」。
const int kWorkAffectedDaysMax = 31;

/// ≥3 分提示需要进一步评估（阳性应转完整量表）。
const int kPsychPositiveThreshold = 3;

/// 固定文案：只说「需要进一步评估 / 请咨询医生」，不说「建议/应该」。
const String kPsychPositiveNote =
    '本次 PHQ-2 或 GAD-2 有 ≥3 分的条目，提示需要进一步评估（阳性应转完整量表），具体请咨询医生。';
const String kPsychScoreNote = '各 2 题、0–6 分；≥3 分提示需要进一步评估。';
const String kPsychDaysNote = '近一个月内因身体或情绪原因影响工作或日常活动的天数（0–31）。';
const String kPsychEmptyHint = '暂无心理筛查记录。\n想记的时候记一条 PHQ-2 / GAD-2 就行，不必等满一个月。';
const String kPsychNeutralNote = '这里只做记录与自评，不做诊断；有困扰时请咨询医生或心理专业人员。';

/// 月度提醒：到期只提示，可随时关闭。
const String kPsychMonthlyNote = '每月一次的轻量筛查是产品节奏，不是指南要求；到期只提醒，不强制，也不会影响其他功能。';

int? _int(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw.toString().trim());
}

int? phq2OfRow(Map<String, dynamic> row) => _int(row['phq2']);

int? gad2OfRow(Map<String, dynamic> row) => _int(row['gad2']);

int? workAffectedDaysOfRow(Map<String, dynamic> row) =>
    _int(row['work_affected_days']);

String psychScoreLabel(int? score) => score == null ? '未记录' : '$score/6';

String psychDaysLabel(int? days) => days == null ? '未记录' : '$days 天';

/// 是否达到「提示进一步评估」的阈值（≥3 分）。
bool psychPositive(int? score) =>
    score != null && score >= kPsychPositiveThreshold;

/// 本次是否需要提示进一步评估：PHQ-2 或 GAD-2 任一 ≥3。
bool psychPositiveEither({int? phq2, int? gad2}) =>
    psychPositive(phq2) || psychPositive(gad2);

/// 一行事实摘要：日期 · PHQ-2 n/6 · GAD-2 n/6 · 影响 n 天。
String psychFactLine(Map<String, dynamic> row) {
  final parts = <String>[];
  final date = '${row['check_date'] ?? row['date'] ?? ''}'.trim();
  if (date.isNotEmpty) parts.add(date);
  parts.add('PHQ-2 ${psychScoreLabel(phq2OfRow(row))}');
  parts.add('GAD-2 ${psychScoreLabel(gad2OfRow(row))}');
  parts.add('影响 ${psychDaysLabel(workAffectedDaysOfRow(row))}');
  return parts.join(' · ');
}

/// 录入校验：日期必填；至少填一项；量程越界拒绝。
String? psychDraftIssue({
  required String date,
  int? phq2,
  int? gad2,
  int? workAffectedDays,
}) {
  if (date.trim().isEmpty) return '请选择日期';
  if (phq2 == null && gad2 == null && workAffectedDays == null) {
    return '至少填写一项（PHQ-2 / GAD-2 / 受影响天数），否则这条记录没有内容';
  }
  if (phq2 != null && (phq2 < 0 || phq2 > kPhq2Max)) {
    return 'PHQ-2 需在 0–$kPhq2Max 分之间，请确认输入';
  }
  if (gad2 != null && (gad2 < 0 || gad2 > kGad2Max)) {
    return 'GAD-2 需在 0–$kGad2Max 分之间，请确认输入';
  }
  if (workAffectedDays != null &&
      (workAffectedDays < 0 || workAffectedDays > kWorkAffectedDaysMax)) {
    return '受影响天数需在 0–$kWorkAffectedDaysMax 天之间，请确认输入';
  }
  return null;
}

String psychSavedLabel({
  required String date,
  int? phq2,
  int? gad2,
  int? workAffectedDays,
}) {
  final parts = <String>[];
  if (phq2 != null) parts.add('PHQ-2 $phq2/6');
  if (gad2 != null) parts.add('GAD-2 $gad2/6');
  if (workAffectedDays != null) parts.add('影响 $workAffectedDays 天');
  return '$date 已记录：${parts.join('、')}';
}

DateTime? parsePsychDay(String? raw) {
  final text = (raw ?? '').trim();
  if (text.length < 10) return null;
  return DateTime.tryParse(text.substring(0, 10));
}

DateTime _isoDay(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addOneMonthClamped(DateTime from) {
  final targetMonth = from.month + 1;
  final year = from.year + (targetMonth > 12 ? 1 : 0);
  final month = targetMonth > 12 ? 1 : targetMonth;
  final lastDay = DateTime(year, month + 1, 0).day;
  final day = from.day <= lastDay ? from.day : lastDay;
  return DateTime(year, month, day);
}

/// 月度到期状态：只提示，不阻断。
class PsychMonthlyStatus {
  const PsychMonthlyStatus({
    required this.due,
    required this.lastDate,
    required this.dueDate,
    required this.hint,
  });

  final bool due;
  final DateTime? lastDate;
  final DateTime? dueDate;
  final String hint;
}

/// 月度节奏：上次记录 + 1 个月（夹到目标月最后一天）即到期。
///
/// 还没有任何记录时不判「逾期」，只提示可以记一条——没记过不等于逾期。
PsychMonthlyStatus psychMonthlyStatus({String? lastCheckDate, DateTime? now}) {
  final today = _isoDay(now ?? DateTime.now());
  final last = parsePsychDay(lastCheckDate);
  if (last == null) {
    return const PsychMonthlyStatus(
      due: false,
      lastDate: null,
      dueDate: null,
      hint: '还没有心理筛查记录。想记的时候记一条，不必等满一个月。',
    );
  }
  final dueDate = _addOneMonthClamped(_isoDay(last));
  final due = today.isAfter(dueDate) || today.isAtSameMomentAs(dueDate);
  final y = dueDate.year;
  final m = dueDate.month.toString().padLeft(2, '0');
  final d = dueDate.day.toString().padLeft(2, '0');
  final dueText = '$y-$m-$d';
  return PsychMonthlyStatus(
    due: due,
    lastDate: _isoDay(last),
    dueDate: dueDate,
    hint: due
        ? '距上次筛查已到一个月的节奏（上次 ${lastCheckDate!.substring(0, 10)}，到期 $dueText）。想记就记一条，不记也不影响其他功能。'
        : '距下次月度节奏还有几天（上次 ${lastCheckDate!.substring(0, 10)}，到期 $dueText）。',
  );
}
