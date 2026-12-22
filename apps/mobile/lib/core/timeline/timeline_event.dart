import 'dart:convert';

/// V13-23：统一时间轴事件（PRD §2.4.1）。
///
/// 十一类事件共用一张 `timeline_events` 表，同日多事件按固定权重排序：
/// 用药变更 > 疾病事件 > 注射 > 不良反应 > 就诊 > 检查 > 检验 > 症状 > 疫苗 > 营养 > 心理。
///
/// 设计取舍：
/// - `type` 落十一类稳定编码，旧 App 的 8 类运行时聚合 type 通过 [kLegacyTimelineTypes] 映射，
///   旧数据不丢、也不产生「未知」类。
/// - 唯一性由 `(type, ref_id)` 唯一索引保证：同一源记录重复同步不会重复入轴（增量追加）。
/// - `payload` 存 JSON 摘要，展示字段（title/subtitle）单独落列，避免每次解析 JSON 才能画列表。
enum TimelineEventType {
  medicationChange('medication_change', '用药变更', 90),
  // R14-02：疾病事件（确诊/复发/并发症）——病程里程碑，权重仅次于用药变更。
  disease('disease', '疾病事件', 85),
  injection('injection', '注射', 80),
  // R14-03：不良反应事件（药物相关反应）——接在注射之后、就诊之前。
  adverse('adverse', '不良反应', 75),
  encounter('encounter', '就诊', 70),
  exam('exam', '检查', 60),
  lab('lab', '检验', 50),
  symptom('symptom', '症状', 40),
  immunization('immunization', '疫苗', 30),
  nutrition('nutrition', '营养', 20),
  psych('psych', '心理', 10);

  const TimelineEventType(this.code, this.label, this.sortWeight);

  /// 落库编码（稳定，不随文案调整）。
  final String code;

  /// 界面文案。
  final String label;

  /// 同日排序权重：越大越靠前。
  final int sortWeight;
}

/// 十一类事件（顺序即权重从高到低，测试锁定）。
const List<TimelineEventType> kTimelineEventTypes = TimelineEventType.values;

/// 旧 App 运行时聚合的 8 类 type → 九类映射（PRD §2.4.1 事件类型表）。
///
/// `med`（用药开始）与 `med_end`（停药）都归入「用药变更」；
/// `surgery` 归入「检查」（手术是检查类事件的一种，权重同档）；
/// `qol`（量表）归入「心理」档。
const Map<String, TimelineEventType> kLegacyTimelineTypes = {
  'lab': TimelineEventType.lab,
  'med': TimelineEventType.medicationChange,
  'med_end': TimelineEventType.medicationChange,
  'medication': TimelineEventType.medicationChange,
  'medication_change': TimelineEventType.medicationChange,
  'inj_done': TimelineEventType.injection,
  'inj_plan': TimelineEventType.injection,
  'injection': TimelineEventType.injection,
  'exam': TimelineEventType.exam,
  'surgery': TimelineEventType.exam,
  'encounter': TimelineEventType.encounter,
  'visit': TimelineEventType.encounter,
  'symptom': TimelineEventType.symptom,
  'diary': TimelineEventType.symptom,
  'immunization': TimelineEventType.immunization,
  'vaccine': TimelineEventType.immunization,
  'screening': TimelineEventType.immunization,
  'nutrition': TimelineEventType.nutrition,
  'weight': TimelineEventType.nutrition,
  'psych': TimelineEventType.psych,
  'qol': TimelineEventType.psych,
  // R14-02：疾病事件旧编码（diagnosis/relapse/complication 也归入本类）。
  'disease': TimelineEventType.disease,
  'diagnosis': TimelineEventType.disease,
  'relapse': TimelineEventType.disease,
  'complication': TimelineEventType.disease,
  // R14-03：不良反应旧编码。
  'adverse': TimelineEventType.adverse,
  'adverse_event': TimelineEventType.adverse,
};

/// 默认展示窗口：最近 12 个月（PRD §2.4.1）。
const int kTimelineDefaultMonths = 12;

/// V13-38：历史事件每页条数（滚动/按钮续页，不一次渲染全部历史）。
const int kTimelineOlderPageSize = 10;

String _normalizeTimelineCode(String? raw) =>
    (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'[-_\s]+'), '');

/// 编码 → 九类事件；兼容旧 8 类 type 与大小写/连字符差异，未知返回 null（不猜）。
TimelineEventType? timelineEventTypeFromCode(String? code) {
  final n = _normalizeTimelineCode(code);
  if (n.isEmpty) return null;
  for (final type in TimelineEventType.values) {
    if (_normalizeTimelineCode(type.code) == n) return type;
  }
  for (final entry in kLegacyTimelineTypes.entries) {
    if (_normalizeTimelineCode(entry.key) == n) return entry.value;
  }
  return null;
}

/// 九类事件文案；未知编码原样返回（不吞信息）。
String timelineTypeLabel(String? code) {
  final type = timelineEventTypeFromCode(code);
  if (type != null) return type.label;
  final raw = (code ?? '').trim();
  return raw.isEmpty ? '未分类' : raw;
}

/// 事件时间归一为 `YYYY-MM-DD`（源表大多存日期；存了时间戳也取日期部分）。
String normalizeTimelineAt(String? raw) => (raw ?? '').trim().split('T').first;

/// 构造一行事件（`id` 由调用方或数据库给；`createdAt` 用于同日同权重排序）。
Map<String, dynamic> timelineEventRow({
  required TimelineEventType type,
  required String at,
  required String refId,
  String title = '',
  String subtitle = '',
  Map<String, dynamic>? payload,
  String? id,
  String? createdAt,
}) {
  return {
    'id': (id == null || id.trim().isEmpty) ? newTimelineEventId() : id,
    'type': type.code,
    'at': normalizeTimelineAt(at),
    'ref_id': refId,
    'title': title,
    'subtitle': subtitle,
    'payload': jsonEncode(payload ?? const <String, dynamic>{}),
    'sort_weight': type.sortWeight,
    'created_at': createdAt ?? DateTime.now().toIso8601String(),
  };
}

int _idSeq = 0;

/// 本地事件 ID：时间戳 + 自增序号，避免依赖 uuid 包。
String newTimelineEventId() {
  _idSeq += 1;
  return 'tl_${DateTime.now().microsecondsSinceEpoch}_$_idSeq';
}

/// 时间轴行 → 事件对象（payload 解析失败按空摘要处理，不抛异常）。
class TimelineEvent {
  const TimelineEvent({
    required this.id,
    required this.type,
    required this.at,
    required this.refId,
    required this.title,
    required this.subtitle,
    required this.payload,
    required this.sortWeight,
    required this.createdAt,
  });

  final String id;
  final TimelineEventType type;
  final String at;
  final String refId;
  final String title;
  final String subtitle;
  final Map<String, dynamic> payload;
  final int sortWeight;
  final String createdAt;

  static TimelineEvent? fromRow(Map<String, dynamic> row) {
    final type = timelineEventTypeFromCode('${row['type'] ?? ''}');
    if (type == null) return null;
    final at = normalizeTimelineAt('${row['at'] ?? row['date'] ?? ''}');
    if (at.isEmpty) return null;
    return TimelineEvent(
      id: '${row['id'] ?? ''}',
      type: type,
      at: at,
      refId: '${row['ref_id'] ?? ''}',
      title: '${row['title'] ?? ''}',
      subtitle: '${row['subtitle'] ?? ''}',
      payload: decodeTimelinePayload(row['payload']),
      sortWeight: (row['sort_weight'] as num?)?.toInt() ?? type.sortWeight,
      createdAt: '${row['created_at'] ?? ''}',
    );
  }
}

/// payload 列 → Map；空/坏 JSON 返回空 Map（历史行可能是纯文本）。
Map<String, dynamic> decodeTimelinePayload(Object? raw) {
  if (raw is Map) return raw.map((k, v) => MapEntry('$k', v));
  final text = (raw ?? '').toString().trim();
  if (text.isEmpty) return const {};
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return decoded.map((k, v) => MapEntry('$k', v));
  } catch (_) {
    // 坏数据不阻断时间轴渲染。
  }
  return const {};
}

/// 同日排序：日期倒序 → 权重倒序 → 创建时间正序（先记的在前）。
int compareTimelineEvents(Map<String, dynamic> a, Map<String, dynamic> b) {
  final byAt = normalizeTimelineAt('${b['at']}').compareTo(
    normalizeTimelineAt('${a['at']}'),
  );
  if (byAt != 0) return byAt;
  final weightA = (a['sort_weight'] as num?)?.toInt() ?? 0;
  final weightB = (b['sort_weight'] as num?)?.toInt() ?? 0;
  if (weightA != weightB) return weightB.compareTo(weightA);
  return '${a['created_at'] ?? ''}'.compareTo('${b['created_at'] ?? ''}');
}

/// 展示窗口切分结果：近 [months] 个月与更早的「历史事件」。
class TimelineWindow {
  const TimelineWindow(
      {required this.recent, required this.older, required this.cutoff});

  final List<Map<String, dynamic>> recent;
  final List<Map<String, dynamic>> older;

  /// 窗口下界（含）：`YYYY-MM-DD`。
  final String cutoff;

  bool get isEmpty => recent.isEmpty && older.isEmpty;
}

/// V13-38：窗口下界（含），与 [splitTimelineWindow] 同一算法，供分页查询复用。
String timelineWindowCutoff({
  int months = kTimelineDefaultMonths,
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  return _isoDate(DateTime(today.year, today.month - months, today.day));
}

/// 历史事件分页游标：按「日期倒序 → 权重倒序 → 创建时间正序 → id 正序」定位。
class TimelineCursor {
  const TimelineCursor({
    required this.at,
    required this.sortWeight,
    required this.createdAt,
    required this.id,
  });

  factory TimelineCursor.fromRow(Map<String, dynamic> row) => TimelineCursor(
        at: normalizeTimelineAt('${row['at'] ?? ''}'),
        sortWeight: (row['sort_weight'] as num?)?.toInt() ?? 0,
        createdAt: '${row['created_at'] ?? ''}',
        id: '${row['id'] ?? ''}',
      );

  final String at;
  final int sortWeight;
  final String createdAt;
  final String id;
}

/// 把事件按默认 12 个月窗口切成「近期」与「历史」两组（纯函数，便于单测）。
TimelineWindow splitTimelineWindow(
  Iterable<Map<String, dynamic>> rows, {
  int months = kTimelineDefaultMonths,
  DateTime? now,
}) {
  final cutoff = timelineWindowCutoff(months: months, now: now);
  final sorted = rows.toList()..sort(compareTimelineEvents);
  final recent = <Map<String, dynamic>>[];
  final older = <Map<String, dynamic>>[];
  for (final row in sorted) {
    final at = normalizeTimelineAt('${row['at']}');
    if (at.isEmpty) continue;
    (at.compareTo(cutoff) >= 0 ? recent : older).add(row);
  }
  return TimelineWindow(recent: recent, older: older, cutoff: cutoff);
}

String _isoDate(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// R14-01：视图缩放粒度（列表之外的分组视图）。
enum TimelineZoom {
  month('月'),
  year('年');

  const TimelineZoom(this.label);

  /// 界面文案。
  final String label;
}

/// 分组结果：同一 [key] 下的事件行（组内顺序与传入顺序一致，传入已排序）。
class TimelineGroup {
  const TimelineGroup({
    required this.key,
    required this.label,
    required this.rows,
  });

  final String key;
  final String label;
  final List<Map<String, dynamic>> rows;
}

/// 事件日期 → 分组键：`YYYY-MM`（月）或 `YYYY`（年）；日期无效返回空串。
String timelineGroupKey({required String at, required TimelineZoom zoom}) {
  final day = normalizeTimelineAt(at);
  if (day.length < 7) return '';
  return zoom == TimelineZoom.year ? day.substring(0, 4) : day.substring(0, 7);
}

/// 分组标题：月为 `YYYY-MM`，年为 `YYYY 年`。
String timelineGroupLabel(String key, TimelineZoom zoom) =>
    zoom == TimelineZoom.year ? '$key 年' : key;

/// 按 [zoom] 分组，组按时间倒序；日期无效的行跳过（原始行仍保留在调用方）。
List<TimelineGroup> groupTimelineEvents(
  Iterable<Map<String, dynamic>> rows,
  TimelineZoom zoom,
) {
  final buckets = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    final key = timelineGroupKey(
      at: normalizeTimelineAt('${row['at']}'),
      zoom: zoom,
    );
    if (key.isEmpty) continue;
    buckets.putIfAbsent(key, () => <Map<String, dynamic>>[]).add(row);
  }
  final keys = buckets.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final key in keys)
      TimelineGroup(
        key: key,
        label: timelineGroupLabel(key, zoom),
        rows: buckets[key]!,
      ),
  ];
}

/// payload 常见键 → 中文标签（详情页展示；未收录的键原样显示）。
const Map<String, String> kTimelinePayloadLabels = {
  'hospital': '医院',
  'department': '科室',
  'doctor': '医生',
  'date': '日期',
  'drug': '药品',
  'change_type': '变更类型',
  'from': '原方案',
  'to': '新方案',
  'reason': '原因',
  'deviation': '偏差',
  'deviation_reason': '偏差原因',
  'deviation_days': '偏差天数',
  'note': '备注',
  'planned_date': '计划日期',
  'actual_date': '实际日期',
  'appointment': '预约日期',
  'value': '数值',
  'unit': '单位',
  'ref': '参考范围',
  'flag': '提示',
  'items': '项目',
  'result': '结果',
  'type': '类型',
  'stage': '分期',
  'conclusion': '结论',
  'compare': '对比',
  'score': '得分',
  'band': '分段',
  'severity': '程度',
  'weight_kg': '体重',
  'bmi': 'BMI',
  'mood': '情绪',
  'summary': '摘要',
  'source': '来源',
  'encounter_type': '就诊类型',
  'description': '描述',
  'event_type': '事件类型',
  // R14-03：不良反应。
  'medication': '药物',
  'medication_name': '药物',
  'occurred_at': '发生日期',
  'notes': '备注',
};

/// 键 → 标签；未收录返回原键（不吞信息）。
String timelinePayloadLabel(String key) => kTimelinePayloadLabels[key] ?? key;

/// payload → 可展示的 (标签, 值) 列表，跳过空值。
List<({String label, String value})> timelinePayloadEntries(Object? raw) {
  final map = decodeTimelinePayload(raw);
  final out = <({String label, String value})>[];
  for (final entry in map.entries) {
    final key = entry.key.toString();
    final value = _payloadText(entry.value);
    if (value.isEmpty) continue;
    out.add((label: timelinePayloadLabel(key), value: value));
  }
  return out;
}

String _payloadText(Object? value) {
  if (value == null) return '';
  if (value is String) return value.trim();
  if (value is num || value is bool) return '$value';
  if (value is List) {
    return value.map(_payloadText).where((e) => e.isNotEmpty).join('、');
  }
  if (value is Map) {
    return value.entries
        .map((e) => '${e.key}: ${_payloadText(e.value)}')
        .join('；');
  }
  return '$value'.trim();
}
