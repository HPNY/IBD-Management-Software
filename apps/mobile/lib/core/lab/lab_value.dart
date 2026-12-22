/// V13-10：检验值语义——运算符（> / <）与定性原文。
///
/// 口径（docs/PRD-v1.3-工作清单.md V13-10）：
/// 1. 带运算符的值（如 `>1800`）原文保留在 `value_text`，`value` 可为空并
///    记录 `value_operator`；**不得做数值比较**，不得出现「偏高/偏低」。
/// 2. 解析不出数值的文本（如「阴性」「弱阳性」）视为定性结果，只保留原文，
///    不参与数值排序、趋势曲线与异常判定。
/// 3. 只有纯数值（含小数、正负号）才参与参考范围比较与趋势曲线。
///
/// 本文件是上述规则的唯一判定入口（`LabValue.parse` / `LabValue.fromStorage` /
/// `labNumericFlag`），录入页、趋势页、宽表写入与导出都从这里取值，避免各处
/// 各写一套 `double.tryParse` 而漏掉运算符。
library;

/// 报告原文中的比较运算符。
enum LabValueOperator {
  /// 无运算符（纯数值或定性文本）。
  none(''),

  /// `>` / `>=` / 全角 `＞`：低于该值（如 `<0.5` 之外的「大于」语义）。
  gt('>'),

  /// `<` / `<=` / 全角 `＜`。
  lt('<');

  const LabValueOperator(this.symbol);

  /// 入库符号（`lab_items.value_operator`）。
  final String symbol;

  /// 从任意文本里识别运算符；识别不到返回 [LabValueOperator.none]。
  static LabValueOperator parse(String? raw) {
    final t = (raw ?? '').trim();
    if (t.contains('>') || t.contains('＞')) return LabValueOperator.gt;
    if (t.contains('<') || t.contains('＜')) return LabValueOperator.lt;
    return LabValueOperator.none;
  }
}

/// 一条检验值的语义化表示：数值 + 运算符 + 原文 + 是否定性。
class LabValue {
  const LabValue({
    required this.value,
    required this.raw,
    required this.operator,
    required this.qualitative,
    this.numericText,
  });

  /// 空值（输入框为空）。
  static const LabValue empty = LabValue(
    value: null,
    raw: '',
    operator: LabValueOperator.none,
    qualitative: false,
  );

  /// 数值部分；带运算符或定性时为空（不把 `>1800` 当 1800 用）。
  final double? value;

  /// 报告/录入原文，逐字保留（`>1800`、`阴性`、`2.5`）。
  final String raw;

  /// 识别到的运算符。
  final LabValueOperator operator;

  /// 是否为定性结果（无运算符且无有效数值的原文）。
  final bool qualitative;

  /// 原文中的数字片段（如 `>1800` → `1800`），仅用于展示与追溯。
  final String? numericText;

  /// 是否有运算符。
  bool get hasOperator => operator != LabValueOperator.none;

  /// 是否解析出数值。
  bool get isNumeric => value != null;

  /// 是否为空输入。
  bool get isEmpty => raw.trim().isEmpty;

  /// 能否参与数值比较（异常判定 / 趋势曲线 / 排序）。
  ///
  /// 仅「纯数值」为 true；带运算符或定性原文一律 false。
  bool get canCompare => value != null && !hasOperator;

  /// 展示文本：优先原文，其次数值。
  String get displayText {
    final t = raw.trim();
    if (t.isNotEmpty) return t;
    final v = value;
    return v == null ? '' : formatLabNumber(v);
  }

  /// 解析录入/报告原文。
  ///
  /// 规则：`>1800` / `<0.5` / `>=7` 识别为运算符 + 数值；纯数字为数值；
  /// 其余非空文本一律视为定性原文（`value` 为空），不做二次猜测。
  static LabValue parse(String? text) {
    final raw = (text ?? '').trim();
    if (raw.isEmpty) return LabValue.empty;
    final normalized = raw
        .replaceAll('＞', '>')
        .replaceAll('＜', '<')
        .replaceAll('＝', '=')
        .replaceAll('，', ',');
    final m = RegExp(r'^(>=|<=|>|<)?\s*([+-]?\d+(?:\.\d+)?)$').firstMatch(
      normalized,
    );
    if (m != null) {
      final numText = m.group(2)!;
      final v = double.tryParse(numText);
      if (v != null) {
        return LabValue(
          value: v,
          raw: raw,
          operator: LabValueOperator.parse(m.group(1)),
          qualitative: false,
          numericText: numText,
        );
      }
    }
    return LabValue(
      value: null,
      raw: raw,
      operator: LabValueOperator.none,
      qualitative: true,
    );
  }

  /// 从数据库行（`lab_items`）还原；兼容旧行只有 `value` 列的情况。
  static LabValue fromStorage({
    Object? value,
    Object? text,
    Object? operator,
    Object? qualitative,
  }) {
    final numValue = _asDouble(value);
    final raw = (text ?? '').toString().trim();
    final op = LabValueOperator.parse(operator?.toString());
    final qual = _asBool(qualitative);
    if (raw.isEmpty) {
      return LabValue(
        value: numValue,
        raw: numValue == null ? '' : formatLabNumber(numValue),
        operator: op,
        qualitative: qual || numValue == null,
        numericText: numValue == null ? null : formatLabNumber(numValue),
      );
    }
    final parsed = parse(raw);
    return LabValue(
      // 历史行可能只有数值列；原文解析不出数值时保留旧数值。
      value: parsed.value ?? numValue,
      raw: raw,
      operator: parsed.hasOperator ? parsed.operator : op,
      qualitative: parsed.qualitative || qual,
      numericText: parsed.numericText,
    );
  }

  /// 从 `lab_items` 行（snake_case 或 camelCase）还原。
  static LabValue ofRow(Map<String, dynamic> row) => fromStorage(
        value: row['value'],
        text: row['value_text'] ?? row['valueText'],
        operator: row['value_operator'] ?? row['valueOperator'],
        qualitative: row['value_qualitative'] ?? row['valueQualitative'],
      );

  /// 入库字段：带运算符/定性时 `value` 落 NULL，原文与语义另列保存。
  Map<String, Object?> toStorage() => {
        'value': canCompare ? value : null,
        'valueText': raw.trim().isEmpty ? null : raw.trim(),
        'valueOperator': operator.symbol,
        'valueQualitative': qualitative ? 1 : 0,
      };
}

/// 数值格式化：整数不带 `.0`（`2.0` → `2`）。
String formatLabNumber(double v) {
  if (v.isNaN || v.isInfinite) return '$v';
  if (v == v.roundToDouble() && v.abs() < 1e15) {
    return v.toStringAsFixed(0);
  }
  return v.toString();
}

/// 异常判定：**只对纯数值**生效。
///
/// 带运算符（`>1800`）或定性（`阴性`）的值调用前应先判 [LabValue.canCompare]；
/// 传 null 直接返回 null，保证不会出现「高于参考上限」这类数值判断。
String? labNumericFlag(
  double? value, {
  double? refMin,
  double? refMax,
}) {
  if (value == null || !value.isFinite) return null;
  if (refMax != null && value > refMax) return 'high';
  if (refMin != null && value < refMin) return 'low';
  return null;
}

/// 该行是否可参与数值比较（趋势/排序）。
bool labRowComparable(Map<String, dynamic> row) =>
    LabValue.ofRow(row).canCompare;

/// 该行展示文本：原样显示原文（`>1800` / `阴性`），旧行显示数值。
String labValueDisplay(Map<String, dynamic> row) {
  final v = LabValue.ofRow(row);
  if (v.raw.trim().isNotEmpty) return v.raw.trim();
  final value = v.value;
  return value == null ? '' : formatLabNumber(value);
}

double? _asDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.trim());
}

bool _asBool(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0;
  final t = '$v'.trim().toLowerCase();
  return t == '1' || t == 'true' || t == 'yes';
}
