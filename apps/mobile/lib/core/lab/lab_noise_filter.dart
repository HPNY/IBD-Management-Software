/// V13-26：非检验数值过滤（病案号 / 样本号 / 床号 / 页码 / 日期 / 序号）。
///
/// 解析管线偶尔会把报告抬头里的病案号、样本号当成检验项带回来
/// （AI 引擎尤其容易把「13070186」这种长数字当成某个指标的值）。
/// 这些行入库会变成一条假指标，还会污染趋势与宽表，所以在进入录入表单前过滤掉。
///
/// 规则全部是数据（[kLabNoiseRules]），不在逻辑里硬编码具体指标名；
/// 需要更多规则时往列表里加一条即可，不必改判定代码。
library;

/// 过滤规则编码。前两个与 PRD §2.1.1 `special_rules.filter` 对齐。
enum LabNoiseRuleCode {
  patientId('patient_id_mismatch', '病案号'),
  sampleNo('sample_no', '样本号'),
  bedNo('bed_no', '床号'),
  pageNo('page_no', '页码'),
  dateLike('date_like', '日期'),
  serialNo('serial_no', '序号'),
  longNumeric('long_numeric', '长数字流水号');

  const LabNoiseRuleCode(this.code, this.label);

  /// 落日志/落库的稳定编码。
  final String code;

  /// 界面文案。
  final String label;
}

/// 一条待判定的解析项。判定只看「名称 + 原文值 + 单位 + 参考范围」。
class LabNoiseCandidate {
  const LabNoiseCandidate({
    required this.name,
    required this.valueText,
    this.unit = '',
    this.refMin,
    this.refMax,
  });

  final String name;
  final String valueText;
  final String unit;
  final double? refMin;
  final double? refMax;

  /// 只保留数字，用于与病案号/样本号比对。
  String get digits => valueText.replaceAll(RegExp(r'[^0-9]'), '');

  /// 去掉所有空白，用于整串模式匹配。
  String get compact => valueText.replaceAll(RegExp(r'\s+'), '');
}

/// 一条规则的判定入口。返回 true 表示这一项应被过滤。
typedef LabNoisePredicate = bool Function(
  LabNoiseCandidate candidate,
  LabNoiseFilter filter,
);

class LabNoiseRule {
  const LabNoiseRule({
    required this.code,
    required this.reason,
    required this.test,
  });

  final LabNoiseRuleCode code;

  /// 命中原因，写进解析日志，避免「不知道它为什么被删了」。
  final String reason;

  final LabNoisePredicate test;
}

/// 过滤结果：哪些行被删、为什么、日志怎么显示。
class LabNoiseHit {
  const LabNoiseHit({required this.rule, required this.candidate});

  final LabNoiseRule rule;
  final LabNoiseCandidate candidate;

  String get label => rule.code.label;

  String get matchedText =>
      candidate.valueText.trim().isEmpty ? candidate.name : candidate.valueText;

  /// 一行日志：`病案号「13070186」（项目名：病案号）`。
  String get logLine {
    final name = candidate.name.trim();
    if (name.isEmpty || name == matchedText) {
      return '${rule.code.label}「$matchedText」';
    }
    return '${rule.code.label}「$matchedText」（项目名：$name）';
  }
}

class LabNoiseReport {
  const LabNoiseReport(this.hits);

  static const LabNoiseReport empty = LabNoiseReport([]);

  final List<LabNoiseHit> hits;

  int get count => hits.length;

  bool get isEmpty => hits.isEmpty;

  /// 按规则编码聚合，日志里写成「病案号 ×1、样本号 ×1」。
  Map<LabNoiseRuleCode, int> get byCode {
    final out = <LabNoiseRuleCode, int>{};
    for (final h in hits) {
      out[h.rule.code] = (out[h.rule.code] ?? 0) + 1;
    }
    return out;
  }

  List<String> get logLines => [for (final h in hits) h.logLine];

  String get summary {
    if (isEmpty) return '未过滤非检验数值';
    final parts = [
      for (final e in byCode.entries) '${e.key.label} ×${e.value}',
    ];
    return '已过滤 $count 条非检验数值（${parts.join('、')}），不计入检验项';
  }
}

class LabNoiseFilter {
  const LabNoiseFilter({
    List<LabNoiseRule>? rules,
    this.patientId,
    this.minLongDigits = 8,
  }) : _rules = rules;

  /// null 表示用默认规则集（[kLabNoiseRules] 不是 const，不能当默认值）。
  final List<LabNoiseRule>? _rules;

  List<LabNoiseRule> get rules => _rules ?? kLabNoiseRules;

  /// 用户档案里的病案号；给了就按「值等于病案号」精确过滤（PRD patient_id_mismatch）。
  final String? patientId;

  /// 纯数字且位数 ≥ 该值、又无单位无参考范围的，判为流水号/病案号。
  final int minLongDigits;

  LabNoiseHit? detect(LabNoiseCandidate candidate) {
    for (final rule in rules) {
      if (rule.test(candidate, this)) {
        return LabNoiseHit(rule: rule, candidate: candidate);
      }
    }
    return null;
  }

  bool isNoise(LabNoiseCandidate candidate) => detect(candidate) != null;

  /// 过滤一批解析项，返回保留项与命中报告（命中计数用于解析日志）。
  ({List<Map<String, dynamic>> kept, LabNoiseReport report}) apply(
    Iterable<Map<String, dynamic>> items,
  ) {
    final kept = <Map<String, dynamic>>[];
    final hits = <LabNoiseHit>[];
    for (final item in items) {
      final candidate = LabNoiseCandidate(
        name: '${item['nameNorm'] ?? item['name_norm'] ?? item['name'] ?? ''}'
            .trim(),
        valueText:
            '${item['valueText'] ?? item['value_text'] ?? item['value'] ?? ''}'
                .trim(),
        unit: '${item['unit'] ?? ''}'.trim(),
        refMin: _asDouble(item['refMin'] ?? item['ref_min']),
        refMax: _asDouble(item['refMax'] ?? item['ref_max']),
      );
      final hit = detect(candidate);
      if (hit != null) {
        hits.add(hit);
        continue;
      }
      kept.add(item);
    }
    return (kept: kept, report: LabNoiseReport(hits));
  }
}

double? _asDouble(Object? v) {
  if (v == null) return null;
  final n = v is num ? v.toDouble() : double.tryParse(v.toString().trim());
  return (n != null && n.isFinite) ? n : null;
}

bool _isDigits(String s) => s.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(s);

/// 样本号：`20` + 6 位日期 + `G` + 序号，或 8/10 位以上纯数字、`S` 开头编号。
final RegExp _sampleNoPattern = RegExp(
  r'^(?:20[0-9]{6}G[0-9]+|20[0-9]{8}|S[0-9]{6,}|[0-9]{10,})$',
);

final RegExp _dateWithSeparator =
    RegExp(r'^[0-9]{4}[-/.年][0-9]{1,2}[-/.月][0-9]{1,2}日?$');

final RegExp _eightDigitDate = RegExp(r'^[0-9]{8}$');

bool _looksLikeDate(String compact) {
  if (_dateWithSeparator.hasMatch(compact)) return true;
  if (!_eightDigitDate.hasMatch(compact)) return false;
  final year = int.parse(compact.substring(0, 4));
  final month = int.parse(compact.substring(4, 6));
  final day = int.parse(compact.substring(6, 8));
  if (year < 1900 || year > 2200) return false;
  if (month < 1 || month > 12) return false;
  return day >= 1 && day <= 31;
}

/// 默认规则集（顺序即判定优先级，先命中先记）。
final List<LabNoiseRule> kLabNoiseRules = <LabNoiseRule>[
  LabNoiseRule(
    code: LabNoiseRuleCode.patientId,
    reason: '值等于病案号，按 PRD §2.1.1 patient_id_mismatch 跳过',
    test: (c, f) {
      final id = (f.patientId ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      if (id.length < 4) return false;
      if (c.digits == id) return true;
      final looksLikeIdName = c.name.contains('病案号') ||
          c.name.contains('住院号') ||
          c.name.contains('就诊卡号');
      return looksLikeIdName && _isDigits(c.compact);
    },
  ),
  LabNoiseRule(
    code: LabNoiseRuleCode.sampleNo,
    reason: '值是样本号/条码号格式',
    test: (c, f) {
      if (_sampleNoPattern.hasMatch(c.compact)) return true;
      final looksLikeSampleName = c.name.contains('样本号') ||
          c.name.contains('标本号') ||
          c.name.contains('条码');
      return looksLikeSampleName &&
          _isDigits(c.compact) &&
          c.compact.length >= 6;
    },
  ),
  LabNoiseRule(
    code: LabNoiseRuleCode.bedNo,
    reason: '值是床号（如 3床）',
    test: (c, f) =>
        RegExp(r'^[0-9]{1,3}床$').hasMatch(c.compact) || c.name.contains('床号'),
  ),
  LabNoiseRule(
    code: LabNoiseRuleCode.pageNo,
    reason: '值是页码（如 第2页 / 共5页）',
    test: (c, f) =>
        c.name.contains('页') ||
        RegExp(r'^(第[0-9]+页|共[0-9]+页)$').hasMatch(c.compact),
  ),
  LabNoiseRule(
    code: LabNoiseRuleCode.dateLike,
    reason: '值是日期，不是检验结果',
    test: (c, f) {
      if (!_looksLikeDate(c.compact)) return false;
      return c.name.contains('日期') ||
          c.name.contains('时间') ||
          c.name.isEmpty ||
          c.unit.isEmpty && c.refMin == null && c.refMax == null;
    },
  ),
  LabNoiseRule(
    code: LabNoiseRuleCode.serialNo,
    reason: '序号/编号，不是检验结果',
    test: (c, f) {
      final looksLikeSerial = c.name.contains('序号') || c.name.contains('编号');
      return looksLikeSerial && RegExp(r'^[0-9]{1,4}$').hasMatch(c.compact);
    },
  ),
  LabNoiseRule(
    code: LabNoiseRuleCode.longNumeric,
    reason: '≥8 位纯数字且无单位无参考范围，判为病案号/流水号',
    test: (c, f) {
      if (!_isDigits(c.compact)) return false;
      if (c.compact.length < f.minLongDigits) return false;
      return c.unit.isEmpty && c.refMin == null && c.refMax == null;
    },
  ),
];

/// 便捷入口：一批解析项 → 保留项 + 命中报告。
({List<Map<String, dynamic>> kept, LabNoiseReport report}) applyLabNoiseFilter(
  Iterable<Map<String, dynamic>> items, {
  LabNoiseFilter filter = const LabNoiseFilter(),
}) =>
    filter.apply(items);

/// 日志用：把命中摘要压成一行（空报告返回「未过滤非检验数值」）。
String labNoiseLogLine(LabNoiseReport report) => report.summary;

/// 仅供测试使用：把命中项摊平成可读文本。
String labNoiseDebugText(LabNoiseReport report) =>
    report.hits.map((h) => h.logLine).join('; ');
