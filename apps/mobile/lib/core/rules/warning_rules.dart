/// PRD §2.11 预警规则表（V13-36）：10 类规则的**唯一口径**。
///
/// 设计约束：
/// - 规则只提示、不给诊疗建议；文案禁令由 [warningCopyIssue] 统一校验。
/// - FCP 用分层界值（≤50 阴性 / 50–150 灰区 / >150 提示活动性炎症），
///   不写死 200（D-1），也**不写「缓解」**。
/// - 症状趋势只展示、不判「上升/恶化」。
library;

import '../db/repositories.dart';
import '../injection/injection_schedule.dart';
import '../lab/lab_value.dart';
import '../medication/medication_history_repositories.dart';
import '../medication/monitoring_frequency.dart';
import '../parse/parse_review.dart';
import '../records/record_repositories.dart';
import '../records/record_entities.dart';

/// 10 类规则编码（与 PRD §2.11 表内编号一一对应）。
enum WarningRuleCode {
  infectionRisk('infection_risk', '感染风险'),
  inflammationActivity('inflammation_activity', '炎症活动'),
  injectionAppointment('injection_appointment', '注射预约'),
  injectionOverdue('injection_overdue', '注射逾期'),
  monitoringOverdue('monitoring_overdue', '监测逾期'),
  parseFailed('parse_failed', '解析失败'),
  weightDrop('weight_drop', '体重下降'),
  newAbnormal('new_abnormal', '单指标新发异常'),
  persistentAbnormal('persistent_abnormal', '单指标连续异常'),
  symptomTrend('symptom_trend', '症状趋势');

  const WarningRuleCode(this.code, this.label);

  final String code;
  final String label;
}

/// 一条规则的定义：编号 / 触发条件 / 数据源 / 输出 / 文案禁令。
class WarningRule {
  const WarningRule({
    required this.code,
    required this.no,
    required this.title,
    required this.trigger,
    required this.source,
    required this.output,
    required this.forbidden,
  });

  final WarningRuleCode code;
  final int no;
  final String title;
  final String trigger;
  final String source;
  final String output;

  /// 该规则文案里禁止出现的词（医疗建议、结论性判断）。
  final String forbidden;
}

/// PRD §2.11 规则表（唯一口径；界面与测试都读这张表）。
const List<WarningRule> kWarningRules = [
  WarningRule(
    code: WarningRuleCode.infectionRisk,
    no: 1,
    title: '感染风险',
    trigger: '淋巴细胞绝对值 < 1.1×10⁹/L',
    source: '检验表',
    output: '淋巴细胞偏低，可在复诊时告知医生',
    forbidden: '建议 / 应该 / 必须',
  ),
  WarningRule(
    code: WarningRuleCode.inflammationActivity,
    no: 2,
    title: '炎症活动',
    trigger: 'CRP ≥ 5 mg/L 且 FCP 高于报告参考上限；无报告参考时按分层 >150 μg/g 提示，50–150 只记灰区',
    source: '检验表',
    output: '炎症指标有活动，请与医生沟通（灰区只记录、不作结论）',
    forbidden: '缓解 / 建议 / 确诊',
  ),
  WarningRule(
    code: WarningRuleCode.injectionAppointment,
    no: 3,
    title: '注射预约',
    trigger: '距下次注射（预约优先）≤ 7 天且未到',
    source: '注射记录',
    output: '请确认 {日期} 的注射预约',
    forbidden: '建议 / 必须',
  ),
  WarningRule(
    code: WarningRuleCode.injectionOverdue,
    no: 4,
    title: '注射逾期',
    trigger: '今天 > 下次注射（预约优先）日期且该针未完成',
    source: '注射记录',
    output: '{日期} 已过，请核对是否已注射并更新记录',
    forbidden: '建议 / 必须',
  ),
  WarningRule(
    code: WarningRuleCode.monitoringOverdue,
    no: 5,
    title: '监测逾期',
    trigger: '监测频率到期且无对应最近结果（`as_directed` 与「不设频率」不判逾期）',
    source: '用药监测',
    output: '该监测项已到计划时间，请按医嘱安排',
    forbidden: '建议 / 应该',
  ),
  WarningRule(
    code: WarningRuleCode.parseFailed,
    no: 6,
    title: '解析失败',
    trigger: '报告解析失败或关键字段缺失，进入待核对队列',
    source: '解析待核对队列',
    output: '该文件待人工核对',
    forbidden: '建议 / 必须',
  ),
  WarningRule(
    code: WarningRuleCode.weightDrop,
    no: 7,
    title: '体重下降',
    trigger: '近 4 周 ≥2 条且间隔 ≥7 天，较 4 周最高值下降 ≥5%',
    source: '营养记录',
    output: '体重下降，可在复诊时提及',
    forbidden: '建议 / 应该 / 必须',
  ),
  WarningRule(
    code: WarningRuleCode.newAbnormal,
    no: 8,
    title: '单指标新发异常',
    trigger: '核心指标此前连续 3 次正常、本次异常',
    source: '检验表',
    output: '{指标} 新发异常，复诊时提及',
    forbidden: '建议 / 恶化 / 确诊',
  ),
  WarningRule(
    code: WarningRuleCode.persistentAbnormal,
    no: 9,
    title: '单指标连续异常',
    trigger: '同一核心指标连续 2 次异常（同一指标只提示一次）',
    source: '检验表',
    output: '{指标} 连续异常，复诊时提及',
    forbidden: '建议 / 恶化 / 确诊',
  ),
  WarningRule(
    code: WarningRuleCode.symptomTrend,
    no: 10,
    title: '症状趋势',
    trigger: '每次更新输出近 4 周排便次数 / 腹痛趋势',
    source: '症状日记',
    output: '趋势摘要（只展示，不作结论）',
    forbidden: '上升 / 恶化 / 加重',
  ),
];

WarningRule warningRuleOf(WarningRuleCode code) =>
    kWarningRules.firstWhere((r) => r.code == code);

/// 全局文案禁令词（任何预警文案都不应出现）。
const List<String> kWarningForbiddenWords = [
  '建议',
  '应该',
  '必须',
  '恶化',
  '上升',
  '加重',
  '确诊',
  '缓解',
  '治疗方案',
];

/// 返回文案里命中的禁令词；干净返回 null。
String? warningCopyIssue(String text) {
  for (final word in kWarningForbiddenWords) {
    if (text.contains(word)) return word;
  }
  return null;
}

/// 预警级别：info 只记录 / watch 提醒核对 / alert 优先看。
enum WarningLevel { info, watch, alert }

class WarningHit {
  const WarningHit({
    required this.rule,
    required this.level,
    required this.message,
    this.evidence = '',
    this.eventKey = '',
  });

  final WarningRuleCode rule;
  final WarningLevel level;
  final String message;

  /// 触发依据（日期 / 数值 / 条数），只读展示。
  final String evidence;

  /// 事件身份：同一事件重复触发时复用同一条待办（V13-37 去重键的一部分）。
  final String eventKey;

  String get label => '${warningRuleOf(rule).no}. ${warningRuleOf(rule).title}';
}

/// FCP 分层（PRD §2.1.7 / D-1）：≤50 阴性、50–150 灰区、>150 提示活动性炎症。
enum FcpTier { negative, gray, elevated }

FcpTier fcpTierOf(double value) {
  if (value <= 50) return FcpTier.negative;
  if (value <= 150) return FcpTier.gray;
  return FcpTier.elevated;
}

String fcpTierLabel(FcpTier tier) => switch (tier) {
      FcpTier.negative => '≤50 μg/g（阴性范围）',
      FcpTier.gray => '50–150 μg/g（灰区，只记录）',
      FcpTier.elevated => '>150 μg/g（提示活动性炎症）',
    };

/// 规则输入：全部来自本机表，调用方负责装配。
class WarningInputs {
  const WarningInputs({
    this.labs = const [],
    this.injections = const [],
    this.monitoring = const [],
    this.nutrition = const [],
    this.symptoms = const [],
    this.pendingReviewCount = 0,
    this.now,
  });

  final List<Map<String, dynamic>> labs;
  final List<Map<String, dynamic>> injections;
  final List<Map<String, dynamic>> monitoring;
  final List<Map<String, dynamic>> nutrition;
  final List<Map<String, dynamic>> symptoms;
  final int pendingReviewCount;
  final DateTime? now;
}

const double kCrpActiveThreshold = 5.0;
const double kLymphLowThreshold = 1.1;

/// 评估 10 类规则；返回按规则编号排序的命中列表。
List<WarningHit> evaluateWarningRules(WarningInputs inputs) {
  final now = inputs.now ?? DateTime.now();
  final hits = <WarningHit>[
    ..._rule1(inputs, now),
    ..._rule2(inputs),
    ..._rule3And4(inputs, now),
    ..._rule5(inputs, now),
    ..._rule6(inputs),
    ..._rule7(inputs, now),
    ..._rule8And9(inputs),
    ..._rule10(inputs, now),
  ];
  hits.sort((a, b) {
    final na = warningRuleOf(a.rule).no;
    final nb = warningRuleOf(b.rule).no;
    return na.compareTo(nb);
  });
  return hits;
}

List<Map<String, dynamic>> _labRowsNamed(
  WarningInputs inputs,
  Set<String> names,
) {
  return inputs.labs.where((r) {
    final name = '${r['name_norm'] ?? r['nameNorm'] ?? r['name'] ?? ''}'.trim();
    return names.contains(name);
  }).toList();
}

Map<String, dynamic>? _latestLab(WarningInputs inputs, Set<String> names) {
  final rows = _labRowsNamed(inputs, names);
  if (rows.isEmpty) return null;
  rows.sort((a, b) => '${a['lab_date'] ?? a['date'] ?? ''}'
      .compareTo('${b['lab_date'] ?? b['date'] ?? ''}'));
  return rows.last;
}

double? _labValue(Map<String, dynamic>? row) {
  if (row == null) return null;
  final v = LabValue.ofRow(row);
  return v.canCompare ? v.value : null;
}

List<WarningHit> _rule1(WarningInputs inputs, DateTime now) {
  final row = _latestLab(inputs, const {'淋巴细胞', 'LYM', '淋巴细胞绝对值'});
  final v = _labValue(row);
  if (v == null || v >= kLymphLowThreshold) return const [];
  return [
    WarningHit(
      rule: WarningRuleCode.infectionRisk,
      level: WarningLevel.alert,
      message: '淋巴细胞 ${_fmt(v)}×10⁹/L 偏低，可在复诊时告知医生。',
      evidence: '${row!['lab_date'] ?? row['date'] ?? ''}'.trim(),
      eventKey: 'lym:${row['lab_date'] ?? row['date'] ?? ''}',
    ),
  ];
}

List<WarningHit> _rule2(WarningInputs inputs) {
  final crpRow = _latestLab(inputs, const {'超敏C反应蛋白', 'CRP', 'C反应蛋白'});
  final fcpRow = _latestLab(inputs, const {'粪便钙卫蛋白', 'FCP'});
  final crp = _labValue(crpRow);
  final fcp = _labValue(fcpRow);
  if (crp == null || fcp == null) return const [];
  final tier = fcpTierOf(fcp);
  final hits = <WarningHit>[];
  if (crp >= kCrpActiveThreshold && tier == FcpTier.elevated) {
    hits.add(
      WarningHit(
        rule: WarningRuleCode.inflammationActivity,
        level: WarningLevel.alert,
        message: 'CRP ${_fmt(crp)} mg/L、FCP ${_fmt(fcp)} μg/g 均有活动，请与医生沟通。',
        evidence: '${fcpRow!['lab_date'] ?? fcpRow['date'] ?? ''}'.trim(),
        eventKey: 'inflammation:${fcpRow['lab_date'] ?? fcpRow['date'] ?? ''}',
      ),
    );
  } else if (tier == FcpTier.gray) {
    hits.add(
      WarningHit(
        rule: WarningRuleCode.inflammationActivity,
        level: WarningLevel.info,
        message: 'FCP ${_fmt(fcp)} μg/g 处于灰区（50–150），只记录、不作结论。',
        evidence: fcpTierLabel(tier),
        eventKey:
            'inflammation-gray:${fcpRow!['lab_date'] ?? fcpRow['date'] ?? ''}',
      ),
    );
  }
  return hits;
}

List<WarningHit> _rule3And4(WarningInputs inputs, DateTime now) {
  final next = resolveNextInjection(inputs.injections, now: now);
  if (next == null) return const [];
  final day = DateTime.tryParse(next.date);
  if (day == null) return const [];
  final diff = DateTime(day.year, day.month, day.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  if (diff < 0) {
    return [
      WarningHit(
        rule: WarningRuleCode.injectionOverdue,
        level: WarningLevel.alert,
        message: '${next.date} 已过，请核对是否已注射并更新记录。',
        evidence: '逾期 ${-diff} 天',
        eventKey: 'injection-overdue:${next.date}',
      ),
    ];
  }
  if (diff <= 7) {
    return [
      WarningHit(
        rule: WarningRuleCode.injectionAppointment,
        level: WarningLevel.watch,
        message: '请确认 ${next.date} 的注射预约。',
        evidence: next.fromAppointment ? '来自预约' : '来自计划日期',
        eventKey: 'injection-appointment:${next.date}',
      ),
    ];
  }
  return const [];
}

List<WarningHit> _rule5(WarningInputs inputs, DateTime now) {
  final hits = <WarningHit>[];
  for (final row in inputs.monitoring) {
    final status = monitoringStatus(
      lastDate: row['last_date'] == null ? null : '${row['last_date']}',
      frequencyCode: row['planned_frequency'] == null
          ? null
          : '${row['planned_frequency']}',
      now: now,
    );
    if (!status.overdue) continue;
    hits.add(
      WarningHit(
        rule: WarningRuleCode.monitoringOverdue,
        level: WarningLevel.watch,
        message: '${row['drug'] ?? ''} · ${row['item'] ?? ''} 已到计划时间，请按医嘱安排。',
        evidence: '逾期 ${status.daysOverdue ?? 0} 天',
        eventKey: 'monitor:${row['drug'] ?? ''}|${row['item'] ?? ''}',
      ),
    );
  }
  return hits;
}

List<WarningHit> _rule6(WarningInputs inputs) {
  if (inputs.pendingReviewCount <= 0) return const [];
  return [
    WarningHit(
      rule: WarningRuleCode.parseFailed,
      level: WarningLevel.watch,
      message: '${inputs.pendingReviewCount} 份报告待人工核对。',
      evidence: '待核对队列',
      eventKey: 'parse-queue',
    ),
  ];
}

List<WarningHit> _rule7(WarningInputs inputs, DateTime now) {
  final signal = weightDropSignal(inputs.nutrition, now: now);
  if (signal == null) return const [];
  return [
    WarningHit(
      rule: WarningRuleCode.weightDrop,
      level: WarningLevel.info,
      message:
          '近 4 周体重从 ${_fmt(signal.peakKg)} kg 降到 ${_fmt(signal.latestKg)} kg（下降 ${_fmt(signal.dropPercent)}%），可在复诊时提及。',
      evidence: '4 周窗口',
      eventKey: 'weight:${_latestRecordDate(inputs.nutrition, now)}',
    ),
  ];
}

bool _isAbnormal(Map<String, dynamic> row) {
  final flag = '${row['flag'] ?? ''}'.trim();
  if (flag == 'high' || flag == 'low') return true;
  final v = LabValue.ofRow(row);
  if (!v.canCompare) return false;
  final min = _asDouble(row['ref_min'] ?? row['refMin']);
  final max = _asDouble(row['ref_max'] ?? row['refMax']);
  if (min != null && v.value! < min) return true;
  if (max != null && v.value! > max) return true;
  return false;
}

double? _asDouble(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse('$v');
}

List<WarningHit> _rule8And9(WarningInputs inputs) {
  final hits = <WarningHit>[];
  final byName = <String, List<Map<String, dynamic>>>{};
  for (final row in inputs.labs) {
    final name =
        '${row['name_norm'] ?? row['nameNorm'] ?? row['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    byName.putIfAbsent(name, () => []).add(row);
  }
  final names = byName.keys.toList()..sort();
  for (final name in names) {
    final rows = byName[name]!;
    rows.sort((a, b) => '${a['lab_date'] ?? a['date'] ?? ''}'
        .compareTo('${b['lab_date'] ?? b['date'] ?? ''}'));
    if (rows.length < 2) continue;
    final last = rows.last;
    if (!_isAbnormal(last)) continue;
    final prev = rows[rows.length - 2];
    if (_isAbnormal(prev)) {
      hits.add(
        WarningHit(
          rule: WarningRuleCode.persistentAbnormal,
          level: WarningLevel.watch,
          message: '$name 连续异常，复诊时提及。',
          evidence: '${last['lab_date'] ?? last['date'] ?? ''}'.trim(),
          eventKey: 'lab:$name:${last['lab_date'] ?? last['date'] ?? ''}',
        ),
      );
      continue;
    }
    final before = rows.take(rows.length - 1).toList();
    final normalStreak =
        before.reversed.takeWhile((r) => !_isAbnormal(r)).length;
    if (normalStreak >= 3) {
      hits.add(
        WarningHit(
          rule: WarningRuleCode.newAbnormal,
          level: WarningLevel.watch,
          message: '$name 新发异常，复诊时提及。',
          evidence: '此前 $normalStreak 次正常',
          eventKey: 'lab:$name:${last['lab_date'] ?? last['date'] ?? ''}',
        ),
      );
    }
  }
  return hits;
}

List<WarningHit> _rule10(WarningInputs inputs, DateTime now) {
  final windowStart = now.subtract(const Duration(days: 28));
  var days = 0;
  var stools = 0.0;
  var painDays = 0;
  var painSum = 0.0;
  for (final row in inputs.symptoms) {
    final day = DateTime.tryParse('${row['date'] ?? ''}');
    if (day == null || day.isBefore(windowStart) || day.isAfter(now)) continue;
    days += 1;
    final stool = _asDouble(row['diarrhea_count'] ?? row['diarrheaCount']);
    if (stool != null) stools += stool;
    final pain = _asDouble(row['pain_level'] ?? row['painLevel']);
    if (pain != null) {
      painDays += 1;
      painSum += pain;
    }
  }
  if (days == 0) return const [];
  final stoolAvg = stools / days;
  final painAvg = painDays == 0 ? null : painSum / painDays;
  final painText =
      painAvg == null ? '腹痛未记录' : '腹痛日均 ${_fmt(painAvg)} 分（$painDays 天）';
  return [
    WarningHit(
      rule: WarningRuleCode.symptomTrend,
      level: WarningLevel.info,
      message: '近 4 周：排便记录 $days 天、日均 ${_fmt(stoolAvg)} 次；$painText（只展示，不作结论）。',
      evidence: '近 28 天',
      eventKey: 'symptom-trend',
    ),
  ];
}

/// 营养记录里最近一条日期（无有效日期返回空串），用于体重下降的待办去重键。
String _latestRecordDate(List<Map<String, dynamic>> rows, DateTime now) {
  var latest = '';
  for (final r in rows) {
    final raw = '${r['record_date'] ?? ''}'.trim();
    final day = DateTime.tryParse(raw);
    if (day == null || day.isAfter(now)) continue;
    if (raw.compareTo(latest) > 0) latest = raw;
  }
  return latest;
}

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toStringAsFixed(1);
}

/// 规则表自检：编号 1–10 连续、编码唯一、文案无禁令词。
String? warningRuleTableIssue() {
  final seen = <WarningRuleCode>{};
  for (var i = 0; i < kWarningRules.length; i++) {
    final rule = kWarningRules[i];
    if (rule.no != i + 1) return '规则编号不连续：第 ${i + 1} 条编号为 ${rule.no}';
    if (!seen.add(rule.code)) return '规则编码重复：${rule.code.code}';
    final issue = warningCopyIssue(rule.output);
    if (issue != null) return '规则 ${rule.no} 输出含禁令词「$issue」';
  }
  if (kWarningRules.length != 10) {
    return '规则表应为 10 类，当前 ${kWarningRules.length}';
  }
  return null;
}

/// 命中列表的纯展示摘要（首页/规则页共用）。
String warningHitSummary(List<WarningHit> hits) {
  if (hits.isEmpty) return '当前没有命中任何预警规则。';
  final alert = hits.where((h) => h.level == WarningLevel.alert).length;
  final watch = hits.where((h) => h.level == WarningLevel.watch).length;
  return '命中 ${hits.length} 条（需优先看 $alert 条、待核对 $watch 条）。';
}

/// 从本机各表装配规则输入；单个数据源失败只丢该源，不影响其他规则。
Future<WarningInputs> loadWarningInputs({
  LabSeriesRepository? labs,
  InjectionRepository? injections,
  MonitoringItemRepository? monitoring,
  ParseReviewQueueRepository? reviews,
  NutritionRepository? nutrition,
  SymptomRepository? symptoms,
  DateTime? now,
}) async {
  Future<List<Map<String, dynamic>>> safe(
    Future<List<Map<String, dynamic>>> Function() run,
  ) async {
    try {
      return await run();
    } catch (_) {
      return const [];
    }
  }

  var pending = 0;
  try {
    pending = await (reviews ?? ParseReviewQueueRepository()).countPending();
  } catch (_) {
    pending = 0;
  }

  return WarningInputs(
    labs: await safe(() => (labs ?? LabSeriesRepository()).allRowsWithMeta()),
    injections:
        await safe(() => (injections ?? InjectionRepository()).listAll()),
    monitoring:
        await safe(() => (monitoring ?? MonitoringItemRepository()).listAll()),
    nutrition: await safe(() => (nutrition ?? NutritionRepository()).listAll()),
    symptoms: await safe(() => (symptoms ?? SymptomRepository()).listAll()),
    pendingReviewCount: pending,
    now: now,
  );
}
