/// V13-12：检查活动度评分三拆与口径。
///
/// PRD §2.1.4 / §3.1：不得把自由文本与数值混存，拆为
/// `score_type / score_value / score_raw`（另加 `score_table_version`）。
///
/// 口径要点：
/// - SES-CD 总分 **0–56**（不是 0–60）；0–2 / 3–6 / 7–15 / ≥16 为文献常用分类，
///   **仅作展示**，不给「好转/加重」结论。
/// - 输入超出 0–56 时**不拒绝保存**（原文是临床事实），但标 `outOfRange`，
///   界面显示「超出量程」——行为固定，可测。
/// - 其他评分（IBUS-SAS / Limberg / 其他）无统一分段 → 显示「分段缺失」。
library;

/// 评分类型（V1.3 枚举，兼容旧自由文本）。
enum ExamScoreType { sesCd, ibusSas, limberg, other }

extension ExamScoreTypeX on ExamScoreType {
  /// 落库编码（稳定，不随文案改）。
  String get code => switch (this) {
        ExamScoreType.sesCd => 'SES-CD',
        ExamScoreType.ibusSas => 'IBUS-SAS',
        ExamScoreType.limberg => 'Limberg',
        ExamScoreType.other => 'OTHER',
      };

  /// 界面文案。
  String get label => switch (this) {
        ExamScoreType.sesCd => 'SES-CD（肠镜）',
        ExamScoreType.ibusSas => 'IBUS-SAS（超声）',
        ExamScoreType.limberg => 'Limberg（血流分级）',
        ExamScoreType.other => '其他评分',
      };
}

/// SES-CD 总分上限（4 变量×5 肠段，每项 0–3；狭窄项小计上限 11）。
const double kSesCdMax = 56;

/// SES-CD 总分下限。
const double kSesCdMin = 0;

/// SES-CD 文献常用分段（仅展示，不作诊断结论）。
const List<({double max, String label})> kSesCdTiers = [
  (max: 2, label: '0–2 静止/缓解'),
  (max: 6, label: '3–6 轻度'),
  (max: 15, label: '7–15 中度'),
  (max: kSesCdMax, label: '≥16 重度'),
];

/// 无分段可给时的固定文案。
const String kScoreBandMissing = '分段缺失';

/// 超出量程时的固定文案。
const String kScoreOutOfRange = '超出量程';

/// 按存储编码解析评分类型；未知/空编码回落 [ExamScoreType.other]。
ExamScoreType examScoreTypeFromCode(String? code) {
  switch ((code ?? '').trim().toUpperCase()) {
    case 'SES-CD':
    case 'SESCD':
    case 'SES_CD':
      return ExamScoreType.sesCd;
    case 'IBUS-SAS':
    case 'IBUSSAS':
    case 'IBUS_SAS':
      return ExamScoreType.ibusSas;
    case 'LIMBERG':
      return ExamScoreType.limberg;
    default:
      return ExamScoreType.other;
  }
}

final RegExp _sesCdRe = RegExp(
  r'SES\s*-?\s*CD\s*[：:]?\s*([0-9]+(?:\.[0-9]+)?)',
  caseSensitive: false,
);

final RegExp _ibusRe = RegExp(
  r'IBUS\s*-?\s*SAS[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)?',
  caseSensitive: false,
);

final RegExp _limbergRe = RegExp(
  r'Limberg\s*[：:]?\s*([0-4]|[IViv]{1,4})',
  caseSensitive: false,
);

final RegExp _plainNumber = RegExp(r'[0-9]+(?:\.[0-9]+)?');

/// SES-CD 分段文案；超出 0–56 返回 [kScoreOutOfRange]；非 SES-CD 返回 null。
String? sesCdBand(double? value) {
  if (value == null) return null;
  if (value < kSesCdMin || value > kSesCdMax) return kScoreOutOfRange;
  for (final t in kSesCdTiers) {
    if (value <= t.max) return t.label;
  }
  return kScoreOutOfRange;
}

/// 一条检查的活动度评分（V13-12 三拆后的内存形态）。
class ActivityScore {
  const ActivityScore({
    required this.type,
    this.value,
    this.raw,
    this.tableVersion,
  });

  final ExamScoreType type;

  /// 数值/分级。原文无法数值化时为 null（原文仍保留在 [raw]）。
  final double? value;

  /// 报告原文，**必须保留**，原样展示。
  final String? raw;

  final String? tableVersion;

  bool get hasValue => value != null;

  /// SES-CD 且数值在 0–56 之外。
  bool get outOfRange =>
      type == ExamScoreType.sesCd &&
      value != null &&
      (value! < kSesCdMin || value! > kSesCdMax);

  /// 分段文案；无分段可给时返回 [kScoreBandMissing]。
  String get bandLabel {
    if (type == ExamScoreType.sesCd) {
      if (value == null) return kScoreBandMissing;
      return sesCdBand(value) ?? kScoreBandMissing;
    }
    return kScoreBandMissing;
  }

  /// 仪表盘/摘要用的一行文案：`SES-CD 12 · 7–15 中度`。
  String get display {
    final v = value == null
        ? (raw ?? '').trim()
        : (value! == value!.roundToDouble()
            ? value!.toStringAsFixed(0)
            : value!.toString());
    return '${type.code} $v · $bandLabel';
  }

  /// 从数据库行构造；无任何评分信息时返回 null（不报错、不伪造）。
  static ActivityScore? ofRow(Map<String, dynamic> row) {
    final raw = _text(row['score_raw']) ?? _text(row['score']);
    final findings = _text(row['findings']);
    final code = _text(row['score_type']);
    final value = _num(row['score_value']);
    if (raw == null && value == null && (code == null || code.isEmpty)) {
      return null;
    }
    final type = (code == null || code.isEmpty)
        ? inferType(raw, findings)
        : examScoreTypeFromCode(code);
    return ActivityScore(
      type: type,
      value: value ?? _valueFromRaw(type, raw),
      raw: raw,
      tableVersion: _text(row['score_table_version']),
    );
  }

  /// 从用户输入构造：原文必填，类型可空（空 = 无法判断）。
  static ActivityScore? fromInput(
    String? rawText, {
    ExamScoreType? type,
    String? tableVersion,
  }) {
    final raw = _text(rawText);
    if (raw == null) return null;
    final resolved = type ?? inferType(raw, null);
    return ActivityScore(
      type: resolved,
      value: _valueFromRaw(resolved, raw),
      raw: raw,
      tableVersion: _text(tableVersion),
    );
  }
}

/// 按原文关键词推断评分类型（旧数据/未选类型时用）。
ExamScoreType inferType(String? raw, String? findings) {
  final text = '${raw ?? ''} ${findings ?? ''}';
  if (_sesCdRe.hasMatch(text)) return ExamScoreType.sesCd;
  if (_ibusRe.hasMatch(text)) return ExamScoreType.ibusSas;
  if (_limbergRe.hasMatch(text)) return ExamScoreType.limberg;
  return ExamScoreType.other;
}

/// 从原文取数值：SES-CD/IBUS-SAS 取紧随关键词的数字，其余取第一个数字。
double? _valueFromRaw(ExamScoreType type, String? raw) {
  final text = raw ?? '';
  if (text.trim().isEmpty) return null;
  RegExpMatch? m;
  switch (type) {
    case ExamScoreType.sesCd:
      m = _sesCdRe.firstMatch(text);
    case ExamScoreType.ibusSas:
      m = _ibusRe.firstMatch(text);
    case ExamScoreType.limberg:
      final lm = _limbergRe.firstMatch(text);
      if (lm == null) return null;
      return _romanToNumber(lm.group(1)!)?.toDouble();
    case ExamScoreType.other:
      m = _plainNumber.firstMatch(text);
  }
  if (m == null) return null;
  // _plainNumber 没有捕获组（其他评分取第一个数字），其余正则取 group(1)。
  final g = m.groupCount >= 1 ? m.group(1) : m.group(0);
  if (g == null) return null;
  return double.tryParse(g);
}

double? _romanToNumber(String s) {
  switch (s.toUpperCase()) {
    case 'I':
      return 1;
    case 'II':
      return 2;
    case 'III':
      return 3;
    case 'IV':
      return 4;
    default:
      return double.tryParse(s);
  }
}

String? _text(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

double? _num(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim());
}
