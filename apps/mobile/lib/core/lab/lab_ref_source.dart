/// 参考范围来源优先级（V13-09）：PDF 报告原文 > 映射表默认值。
///
/// 口径：docs/PRD-v1.3-工作清单.md:57（V13-09）。
/// - PDF 自带范围时 refSource=pdf，且展示值等于报告原文；
/// - PDF 未提供时 refSource=mapping，回退 lab_panels/lab_dictionary 的默认区间；
/// - 两者并存时展示 PDF 值，UI 标「报告原文」；映射表值仍保留在映射侧，
///   只有 PDF 只给了一侧边界时才用映射值补齐（partialPdf=true）。
/// - 定性结果（阴性/阳性等）不参与数值比较，参考范围留空。
library;

/// 参考范围来源：pdf=报告原文；mapping=映射表（lab_panels/lab_dictionary 常量）。
enum RefSource {
  pdf,
  mapping;

  /// 入库值（lab_items.ref_source）。
  String get storageValue => name;

  /// UI 展示用来源标记。
  String get label => this == RefSource.pdf ? '报告原文' : '来自映射表';

  /// 短标记，用于 Chip/角标。
  String get shortLabel => this == RefSource.pdf ? '原文' : '映射';

  static RefSource parse(Object? raw) {
    final s = raw?.toString().trim().toLowerCase();
    if (s == 'pdf' || s == '报告原文' || s == '原文') return RefSource.pdf;
    return RefSource.mapping;
  }
}

/// 报告原文给出的参考范围（解析层产出，仅拆 min/max 与原文文本）。
class PdfRefRange {
  const PdfRefRange({this.min, this.max, this.text, this.qualitative = false});

  final double? min;
  final double? max;

  /// 原文区间文本，如 `0–5`、`<200`、`阴性`。
  final String? text;

  /// 定性结果：不做数值比较。
  final bool qualitative;

  /// 是否给出了任何可用的数值边界。
  bool get hasRange => min != null || max != null;

  /// 是否只给了一侧边界（另一侧需映射值补齐）。
  bool get isPartial => (min == null) != (max == null);

  String get displayText {
    if (hasRange) return formatRefRange(min, max);
    final t = text?.trim();
    return (t == null || t.isEmpty) ? '' : t;
  }
}

/// 参考范围解析结果：展示值 + 来源 + 兜底信息。
class ResolvedRefRange {
  const ResolvedRefRange({
    required this.refMin,
    required this.refMax,
    required this.source,
    this.pdfText,
    this.mappingMin,
    this.mappingMax,
    this.partialPdf = false,
    this.qualitative = false,
  });

  final double? refMin;
  final double? refMax;
  final RefSource source;

  /// 报告原文区间文本（source=pdf 时用于 UI 原样展示）。
  final String? pdfText;

  /// 映射表默认值，便于 UI 说明「映射表另有参考」。
  final double? mappingMin;
  final double? mappingMax;

  /// PDF 只给一侧、另一侧沿用映射值。
  final bool partialPdf;

  /// 定性结果：不参与数值比较。
  final bool qualitative;

  String get displayRef => formatRefRange(refMin, refMax);

  String get sourceLabel => source.label;

  /// UI 提示：来源 + 是否用映射值补齐。
  String get note {
    if (qualitative) return '定性结果，不参与数值比较';
    if (source == RefSource.mapping) {
      return displayRef.isEmpty ? '无参考范围' : '参考范围来自映射表（报告未提供）';
    }
    if (partialPdf) return '参考范围取自报告原文，缺省一侧沿用映射表';
    return '参考范围取自报告原文';
  }
}

/// 区间展示：`a–b` / `<b` / `>a` / 空串。与 LabItemSpec.displayRef 同格式。
String formatRefRange(double? min, double? max) {
  if (min != null && max != null) return '${_num(min)}–${_num(max)}';
  if (max != null) return '<${_num(max)}';
  if (min != null) return '>${_num(min)}';
  return '';
}

/// 解析优先级：PDF 有数值边界 → PDF；否则映射表。
///
/// [pdf] 为 null 或未给出数值边界时，回落到 [mappingMin]/[mappingMax]，
/// 此时 source=mapping，展示值等于映射表默认值。
ResolvedRefRange resolveRefRange({
  double? mappingMin,
  double? mappingMax,
  PdfRefRange? pdf,
}) {
  final p = pdf;
  if (p != null && p.qualitative) {
    return ResolvedRefRange(
      refMin: null,
      refMax: null,
      source: RefSource.pdf,
      pdfText: p.text,
      mappingMin: mappingMin,
      mappingMax: mappingMax,
      qualitative: true,
    );
  }
  if (p == null || !p.hasRange) {
    return ResolvedRefRange(
      refMin: mappingMin,
      refMax: mappingMax,
      source: RefSource.mapping,
      mappingMin: mappingMin,
      mappingMax: mappingMax,
    );
  }
  return ResolvedRefRange(
    refMin: p.min ?? mappingMin,
    refMax: p.max ?? mappingMax,
    source: RefSource.pdf,
    pdfText: p.text,
    mappingMin: mappingMin,
    mappingMax: mappingMax,
    partialPdf: p.isPartial,
  );
}

String _num(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return '$v';
}
