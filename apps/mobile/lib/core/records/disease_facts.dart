library;

/// R14-02：疾病事件（确诊 / 复发 / 并发症）的领域口径（PRD §2.4.1）。
///
/// 只记录「发生过什么」这一事实，不做临床判断：
/// - 不给严重度分级、不给预后、不写治疗建议；
/// - 描述由患者自述，原文保留，不推断病因；
/// - 同一天可以有多条事件，时间轴按权重 85 排在用药变更之后、注射之前。

/// 疾病事件类型（PRD §2.4.1：确诊 / 复发 / 并发症）。
enum DiseaseEventType {
  diagnosis('diagnosis', '确诊'),
  relapse('relapse', '复发'),
  complication('complication', '并发症');

  const DiseaseEventType(this.code, this.label);

  /// 落库编码（稳定，不随文案调整）。
  final String code;

  /// 界面文案。
  final String label;
}

const List<DiseaseEventType> kDiseaseEventTypes = DiseaseEventType.values;

/// 未知编码不猜：返回 null，由调用方决定是否落到默认值。
DiseaseEventType? diseaseEventTypeFromCode(String? code) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return null;
  for (final t in kDiseaseEventTypes) {
    if (t.code == c) return t;
  }
  return null;
}

/// 录入用：空/未知一律落到「确诊」（可改），不阻断保存。
DiseaseEventType diseaseEventTypeOrDefault(String? code) =>
    diseaseEventTypeFromCode(code) ?? DiseaseEventType.diagnosis;

/// 时间轴标题：`疾病事件 · 复发`（只含类型事实）。
String diseaseEventTitle(String? typeCode) {
  final t = diseaseEventTypeFromCode(typeCode);
  if (t == null) return '疾病事件';
  return '疾病事件 · ${t.label}';
}

/// 固定边界句：只记录，不给建议。
const String kDiseaseEventAdvice = '只记录事件本身；是否需要处理、如何处理请咨询医生。';

/// 描述最多展示的长度（列表与时间轴副标题截断，详情页显示全文）。
const int kDiseaseEventSummaryLength = 40;

String diseaseEventSummary(String? description) {
  final text = (description ?? '').trim();
  if (text.isEmpty) return '未填写描述';
  if (text.length <= kDiseaseEventSummaryLength) return text;
  return '${text.substring(0, kDiseaseEventSummaryLength)}…';
}
