/// R14-03：不良反应事件（AdverseEvent）的领域口径。
///
/// 只记录「发生了什么 + 程度 + 时间」，不判断因果、不给处理建议。
library;

/// 严重程度三值。表默认 `mild`，未知值按轻度呈现，但不改写库里的原值。
enum AdverseSeverity {
  mild('mild', '轻度'),
  moderate('moderate', '中度'),
  severe('severe', '重度');

  const AdverseSeverity(this.code, this.label);

  final String code;
  final String label;
}

const List<AdverseSeverity> kAdverseSeverities = AdverseSeverity.values;

/// 未知/空值返回 null（不猜）。
AdverseSeverity? adverseSeverityFromCode(String? code) {
  final raw = (code ?? '').trim().toLowerCase();
  if (raw.isEmpty) return null;
  for (final v in kAdverseSeverities) {
    if (v.code == raw) return v;
  }
  return null;
}

/// 落库用：空/未知值回落轻度。
AdverseSeverity adverseSeverityOrDefault(String? code) =>
    adverseSeverityFromCode(code) ?? AdverseSeverity.mild;

/// 展示用：未知值显示「轻度」并在括号里保留原码，避免静默丢信息。
String adverseSeverityLabel(String? code) {
  final parsed = adverseSeverityFromCode(code);
  if (parsed != null) return parsed.label;
  final raw = (code ?? '').trim();
  return raw.isEmpty ? '轻度' : '轻度（$raw）';
}

/// 严重程度排序权重，越重越大（用于列表内排序与筛选）。
int adverseSeverityRank(String? code) =>
    adverseSeverityFromCode(code)?.index ?? 0;

const String kAdverseBoundary = '只记录发生了什么、程度和时间；是否需要处理请咨询医生。';

/// 校验反应名称：空值不合法（返回提示），否则 null。
String? adverseEventTitleIssue(String? title) {
  if ((title ?? '').trim().isEmpty) return '请填写反应名称，例如带状疱疹、反复感染';
  return null;
}

/// 校验严重程度：空值合法（回落轻度），枚举外不合法。
String? adverseSeverityIssue(String? code) {
  final raw = (code ?? '').trim();
  if (raw.isEmpty) return null;
  if (adverseSeverityFromCode(raw) == null) {
    return '严重程度不在三值枚举内（mild/moderate/severe）：$raw';
  }
  return null;
}

/// 时间轴标题：只含事实（反应名），不含程度判断词。
String adverseEventTitle(String? title) {
  final t = (title ?? '').trim();
  return t.isEmpty ? '不良反应 · 未填写名称' : '不良反应 · $t';
}

/// 时间轴/列表副标题：程度 + 药物 + 备注，空段自动省略。
String adverseEventSubtitle({
  String? severity,
  String? medication,
  String? notes,
}) {
  final parts = <String>[
    adverseSeverityLabel(severity),
    if ((medication ?? '').trim().isNotEmpty) medication!.trim(),
    if ((notes ?? '').trim().isNotEmpty) '备注：${notes!.trim()}',
  ];
  return parts.join(' · ');
}
