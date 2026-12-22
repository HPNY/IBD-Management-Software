/// 将解析管线返回的检验项规范为本地录入/入库结构。
Map<String, dynamic> normalizeParseLabItem(Map<dynamic, dynamic> raw) {
  final nameNorm = _str(raw['nameNorm']) ??
      _str(raw['name_norm']) ??
      _str(raw['name']) ??
      '';
  final nameRaw = _str(raw['nameRaw']) ??
      _str(raw['name_raw']) ??
      _str(raw['alias']) ??
      nameNorm;
  final parsed = raw['value'] is num
      ? (raw['value'] as num).toDouble()
      : double.tryParse('${raw['value'] ?? ''}'.trim());
  // C4：NaN/Infinity 不是合法检验值；定性结果保留原文（value_text）。
  final valueNum = (parsed != null && parsed.isFinite) ? parsed : null;
  // V13-10：解析层没给原文时，用原始 value 文本兜底（如 `>1800`），
  // 否则这类值会被当成空值丢掉。
  final valueText = _str(raw['value_text']) ??
      _str(raw['valueText']) ??
      (valueNum == null ? _str(raw['value']) : null);
  final unit = _str(raw['unit']) ?? '';
  final refMin = _num(raw['refMin'] ?? raw['ref_min']);
  final refMax = _num(raw['refMax'] ?? raw['ref_max']);
  return {
    'nameNorm': nameNorm,
    'nameRaw': nameRaw,
    'value': valueNum,
    'valueText': valueNum == null ? (valueText ?? '') : _fmt(valueNum),
    'qualitative': valueNum == null,
    'unit': unit,
    'refMin': refMin,
    'refMax': refMax,
    // V13-11：解析追溯字段（引擎未给则为 null，不填 0）。
    'confidence': _num(raw['confidence']),
    'aliasesHit': _str(raw['aliasesHit'] ?? raw['aliases_hit']),
    'sourcePdf': _str(raw['sourcePdf'] ?? raw['source_pdf']),
    'corrected': raw['corrected'] == true || raw['corrected'] == 1,
  };
}

List<Map<String, dynamic>> normalizeParseLabItems(List<dynamic> raw) {
  return raw
      .whereType<Map>()
      .map(normalizeParseLabItem)
      .where((e) => (e['nameNorm'] as String).isNotEmpty)
      .toList();
}

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

double? _num(Object? v) {
  if (v == null) return null;
  final n = v is num ? v.toDouble() : double.tryParse(v.toString().trim());
  return (n != null && n.isFinite) ? n : null;
}

String _fmt(double v) {
  if (v == v.roundToDouble() && !v.isNaN && v.abs() < 1e15) {
    return v.toInt().toString();
  }
  return '$v';
}
