library;

/// V13-21：记录型实体的领域口径（PRD §2.8–§2.10、§2.7.4、§3.1）。
///
/// 只记录事实，不做临床判断：
/// - 就诊只记时间/科室/主诉/处理/去向，不写诊断结论与治疗建议；
/// - 疫苗与筛查只记录项目/剂次/结果，文案固定「具体请咨询医生」；
/// - BMI 身高缺失时留空，不估算；
/// - 心理筛查只记录分值，不给出诊断。

/// 就诊类型（PRD §3.1 Encounter.encounterType 三值）。
enum EncounterType {
  outpatient('outpatient', '门诊'),
  inpatient('inpatient', '住院'),
  emergency('emergency', '急诊');

  const EncounterType(this.code, this.label);

  final String code;
  final String label;
}

const List<EncounterType> kEncounterTypes = EncounterType.values;

/// 未知编码不猜：返回 null，由调用方决定是否落到默认值。
EncounterType? encounterTypeFromCode(String? code) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return null;
  for (final t in kEncounterTypes) {
    if (t.code == c) return t;
  }
  return null;
}

/// 录入用：空/未知一律落到门诊（可改），不阻断保存。
EncounterType encounterTypeOrDefault(String? code) =>
    encounterTypeFromCode(code) ?? EncounterType.outpatient;

/// 疫苗 / 感染筛查（PRD §3.1 共用一张表，category 区分）。
enum ImmunizationCategory {
  vaccine('vaccine', '疫苗'),
  screening('screening', '感染筛查');

  const ImmunizationCategory(this.code, this.label);

  final String code;
  final String label;
}

const List<ImmunizationCategory> kImmunizationCategories =
    ImmunizationCategory.values;

ImmunizationCategory? immunizationCategoryFromCode(String? code) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return null;
  for (final v in kImmunizationCategories) {
    if (v.code == c) return v;
  }
  return null;
}

/// 疫苗与筛查共用表：疫苗记剂次，筛查记结果，两者都允许为空。
ImmunizationCategory immunizationCategoryOrDefault(String? code) =>
    immunizationCategoryFromCode(code) ?? ImmunizationCategory.vaccine;

const String kImmunizationAdvice = '只作记录，是否需要接种请咨询医生。';

/// BMI = 体重 / 身高²（身高单位 cm）。
///
/// 身高缺失或非法时返回 null——**不估算**（PRD §2.9 明文要求）。
double? bmiFrom({required double? weightKg, required double? heightCm}) {
  final w = weightKg;
  final h = heightCm;
  if (w == null || h == null) return null;
  if (w <= 0 || h <= 0) return null;
  final m = h / 100;
  final bmi = w / (m * m);
  if (!bmi.isFinite) return null;
  return bmi;
}

/// BMI 展示：null → 「未记录（缺身高）」，不显示 0。
String bmiLabel(double? bmi) {
  if (bmi == null) return '未记录（缺身高）';
  return bmi.toStringAsFixed(1);
}

/// 体重下降信号（PRD §2.9）：近 4 周内至少 2 条记录、间隔 ≥7 天，
/// 且最新值较这 4 周最高值下降 ≥5%。
class WeightDropSignal {
  const WeightDropSignal({
    required this.latestKg,
    required this.peakKg,
    required this.dropPercent,
    required this.note,
  });

  final double latestKg;
  final double peakKg;
  final double dropPercent;
  final String note;
}

WeightDropSignal? weightDropSignal(
  Iterable<Map<String, dynamic>> rows, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final windowStart = today.subtract(const Duration(days: 28));
  final points = <({DateTime day, double kg})>[];
  for (final r in rows) {
    final day = DateTime.tryParse('${r['record_date'] ?? ''}');
    final raw = r['weight_kg'];
    final kg = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (day == null || kg == null || kg <= 0) continue;
    if (day.isBefore(windowStart) || day.isAfter(today)) continue;
    points.add((day: DateTime(day.year, day.month, day.day), kg: kg));
  }
  if (points.length < 2) return null;
  points.sort((a, b) => a.day.compareTo(b.day));
  var peak = points.first;
  for (final p in points) {
    if (p.kg > peak.kg) peak = p;
  }
  final latest = points.last;
  if (peak.kg <= latest.kg) return null;
  final span = latest.day.difference(peak.day).inDays;
  if (span < 7) return null;
  final drop = (peak.kg - latest.kg) / peak.kg * 100;
  if (drop < 5) return null;
  final shown = drop.toStringAsFixed(1);
  return WeightDropSignal(
    latestKg: latest.kg,
    peakKg: peak.kg,
    dropPercent: drop,
    note: '近 4 周体重从 ${peak.kg.toStringAsFixed(1)}kg 降到 '
        '${latest.kg.toStringAsFixed(1)}kg（下降 $shown%），可在复诊时提及。',
  );
}

/// 心理筛查分值范围（PHQ-2 / GAD-2 均为 0–6；受影响天数 0–7）。
const int kPsychScoreMax = 6;
const int kWorkAffectedDaysMax = 7;

/// 分值越界提示；正常返回 null（不阻断保存，只提示核对）。
String? psychScoreIssue({int? phq2, int? gad2, int? workAffectedDays}) {
  final issues = <String>[];
  if (phq2 != null && (phq2 < 0 || phq2 > kPsychScoreMax)) {
    issues.add('PHQ-2 应在 0–$kPsychScoreMax');
  }
  if (gad2 != null && (gad2 < 0 || gad2 > kPsychScoreMax)) {
    issues.add('GAD-2 应在 0–$kPsychScoreMax');
  }
  if (workAffectedDays != null &&
      (workAffectedDays < 0 || workAffectedDays > kWorkAffectedDaysMax)) {
    issues.add('受影响天数应在 0–$kWorkAffectedDaysMax');
  }
  if (issues.isEmpty) return null;
  return issues.join('；');
}
