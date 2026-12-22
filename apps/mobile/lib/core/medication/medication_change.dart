/// V13-22：用药变更史（七类变更枚举）与时间轴归并。
///
/// 口径（PRD §2.2.5）：变更史记「方案变化」，与「每一次给药」的注射记录区分；
/// 先写变更史，再更新「当前用药」；原因/依据原文摘录，不改写。
/// 服务端历史编码只有 adjust/pause/resume/stop/switch 五值（以「停旧建新 + reason
/// 文本」实现，且 adjust 不支持 route 变更），本文件把它们映射到七类；映射只用于
/// 读取与展示，旧原值另存 `legacyCode` 留档，不覆盖。
library;

/// 七类变更（PRD §2.2.5 顺序）。
enum MedicationChangeType {
  start('start', '开始'),
  stop('stop', '停止'),
  doseChange('dose_change', '剂量调整'),
  routeChange('route_change', '途径变更'),
  frequencyChange('frequency_change', '频率变更'),
  hold('hold', '暂停'),
  resume('resume', '恢复');

  const MedicationChangeType(this.code, this.label);

  /// 稳定编码，落库用；不要改已有值。
  final String code;

  /// 中文标签，界面用。
  final String label;
}

const List<MedicationChangeType> kMedicationChangeTypes =
    MedicationChangeType.values;

/// 服务端旧编码 → 七类（V13-22 兼容映射）。
const Map<String, MedicationChangeType> kLegacyMedicationChangeTypes = {
  'adjust': MedicationChangeType.doseChange,
  'pause': MedicationChangeType.hold,
  'resume': MedicationChangeType.resume,
  'stop': MedicationChangeType.stop,
  'switch': MedicationChangeType.routeChange,
};

List<String> get kLegacyMedicationChangeCodes =>
    kLegacyMedicationChangeTypes.keys.toList(growable: false);

/// 解析变更类型：先认七类新编码（忽略大小写、`-` 与空白），再认服务端旧编码。
///
/// 未知或空返回 null —— 不猜类型，避免把「其他」悄悄算成「剂量调整」。
MedicationChangeType? medicationChangeTypeFromCode(String? raw) {
  final normalized = _normalizeChangeCode(raw);
  if (normalized == null) return null;
  for (final type in kMedicationChangeTypes) {
    if (type.code == normalized) return type;
  }
  return kLegacyMedicationChangeTypes[normalized];
}

/// 是否为服务端旧编码（用于来源标注与迁移审计）。
bool isLegacyMedicationChangeCode(String? raw) {
  final normalized = _normalizeChangeCode(raw);
  return normalized != null &&
      kLegacyMedicationChangeTypes.containsKey(normalized);
}

/// 旧编码原始值留档；新编码或空返回 null。
String? legacyMedicationChangeCodeOf(String? raw) {
  final normalized = _normalizeChangeCode(raw);
  if (normalized == null) return null;
  return kLegacyMedicationChangeTypes.containsKey(normalized)
      ? normalized
      : null;
}

String? _normalizeChangeCode(String? raw) {
  final text = (raw ?? '').trim().toLowerCase();
  if (text.isEmpty) return null;
  return text.replaceAll('-', '_').replaceAll(' ', '');
}

/// 时间轴上的一条变更。
class MedicationChangeEntry {
  MedicationChangeEntry({
    required this.date,
    required this.type,
    required this.drug,
    this.before,
    this.after,
    this.reason,
    this.source,
    this.note,
    this.legacyCode,
    this.fromLegacyRecord = false,
  });

  final String date;
  final MedicationChangeType type;
  final String drug;
  final String? before;
  final String? after;
  final String? reason;
  final String? source;
  final String? note;
  final String? legacyCode;
  final bool fromLegacyRecord;

  String get typeLabel => type.label;

  String get sourceLabel => (source ?? '').trim().isNotEmpty
      ? source!
      : (fromLegacyRecord ? '旧用药记录' : '患者记录');

  String get changeSummary {
    final b = (before ?? '').trim();
    final a = (after ?? '').trim();
    if (b.isEmpty && a.isEmpty) return '未记录变更前后';
    return '变更前 ${b.isEmpty ? '未记录' : b} → 变更后 ${a.isEmpty ? '未记录' : a}';
  }

  /// 变更表行 → 时间轴条目；类型无法识别时返回 null（不塞进「其他」类）。
  static MedicationChangeEntry? fromRow(Map<String, dynamic> row) {
    final rawType = '${row['change_type'] ?? row['changeType'] ?? ''}';
    final type = medicationChangeTypeFromCode(rawType);
    if (type == null) return null;
    final date = '${row['change_date'] ?? row['date'] ?? ''}'.trim();
    if (date.isEmpty) return null;
    final drug = '${row['drug'] ?? ''}'.trim();
    return MedicationChangeEntry(
      date: date,
      type: type,
      drug: drug.isEmpty ? '未记录药物' : drug,
      before: _text(row['before_text'] ?? row['before']),
      after: _text(row['after_text'] ?? row['after']),
      reason: _text(row['reason']),
      source: _text(row['source']),
      note: _text(row['note']),
      legacyCode: legacyMedicationChangeCodeOf(rawType),
      fromLegacyRecord: isLegacyMedicationChangeCode(rawType),
    );
  }
}

String? _text(Object? raw) {
  final text = (raw ?? '').toString().trim();
  return text.isEmpty ? null : text;
}

/// 时间轴：按日期倒序；无法识别类型的行被丢弃（调用方可用 `skipped` 计数审计）。
List<MedicationChangeEntry> medicationChangeTimeline(
  Iterable<Map<String, dynamic>> rows,
) {
  final entries = <MedicationChangeEntry>[];
  for (final row in rows) {
    final entry = MedicationChangeEntry.fromRow(row);
    if (entry != null) entries.add(entry);
  }
  entries.sort((a, b) => b.date.compareTo(a.date));
  return entries;
}

/// 每个变更类型的条目数（固定七键，缺类为 0）。
///
/// 用于「七类均可写入并在时间轴各占一类」的自检：写满七类后每个键都应 ≥ 1。
Map<String, int> countByMedicationChangeType(
  Iterable<MedicationChangeEntry> entries,
) {
  final counts = <String, int>{
    for (final type in kMedicationChangeTypes) type.code: 0,
  };
  for (final entry in entries) {
    counts[entry.type.code] = (counts[entry.type.code] ?? 0) + 1;
  }
  return counts;
}

/// 比对变更史与当前用药（[medications] 为 `medications` 表行）。
///
/// 规则（PRD §2.2.5）：先写变更史，再更新「当前用药」，当前用药只保留最新方案。
/// 因此：最近一次变更是「停止」而当前用药仍是用在/暂停 → 不一致；
/// 最近一次变更是开始/恢复/调整而当前用药没有该药 → 也不一致。
List<MedicationPlanIssue> medicationPlanIssues(
  Iterable<MedicationChangeEntry> changes,
  Iterable<Map<String, dynamic>> medications,
) {
  final latest = latestChangeByDrug(changes);
  final activeKeys = <String>{};
  final issues = <MedicationPlanIssue>[];
  for (final row in medications) {
    final status = '${row['status'] ?? ''}'.trim();
    if (status != 'active' && status != 'paused') continue;
    final drug = '${row['drug_name'] ?? row['drugName'] ?? ''}'.trim();
    if (drug.isEmpty) continue;
    final key = medicationNameKey(drug);
    activeKeys.add(key);
    final entry = latest[key];
    if (entry == null) continue;
    if (entry.type == MedicationChangeType.stop) {
      issues.add(
        MedicationPlanIssue(
          drug: entry.drug,
          kind: MedicationPlanIssueKind.stoppedStillActive,
          latest: entry,
          medicationStatus: status,
        ),
      );
    }
  }
  for (final entry in latest.values) {
    if (entry.type == MedicationChangeType.stop) continue;
    if (activeKeys.contains(medicationNameKey(entry.drug))) continue;
    issues.add(
      MedicationPlanIssue(
        drug: entry.drug,
        kind: MedicationPlanIssueKind.missingCurrentRecord,
        latest: entry,
      ),
    );
  }
  issues.sort((a, b) => a.drug.compareTo(b.drug));
  return issues;
}

/// 据变更史推出的当前方案（每个药名一条，按药名排序）。
List<MedicationChangeEntry> currentPlanFromChanges(
  Iterable<MedicationChangeEntry> entries,
) {
  final list = latestChangeByDrug(entries).values.toList()
    ..sort((a, b) => a.drug.compareTo(b.drug));
  return list;
}

/// 一行变更的展示文案：`日期 · 药物 · 类型`。
String medicationChangeDisplay(MedicationChangeEntry entry) =>
    '${entry.date} · ${entry.drug} · ${entry.typeLabel}';

/// 该类型是否必须填写原因（V13-30，PRD §2.2.5 规则 1 的落地口径）。
///
/// 只有「停止」强制：停药是方案的终点事件，没有原因就无法解释指标波动与换药；
/// 其余六类允许原因为空（患者可能只记得调了量，不记得当时医嘱原文）。
bool medicationChangeRequiresReason(MedicationChangeType type) =>
    type == MedicationChangeType.stop;

/// 校验原因；返回错误文案，合法则 null。
String? medicationChangeReasonIssue(MedicationChangeType type, String? reason) {
  if (!medicationChangeRequiresReason(type)) return null;
  if ((reason ?? '').trim().isNotEmpty) return null;
  return '停药需填写原因（例如：不良反应、医嘱调整、手术、药物供应等），否则无法保存';
}

/// 药名归一：去空白、拉丁字母转小写，用于变更史与当前用药比对。
String medicationNameKey(String? raw) =>
    (raw ?? '').trim().toLowerCase().replaceAll(RegExp('\\s+'), '');

/// 变更史推出的「当前方案」状态。
enum MedicationPlanState {
  using('using', '在用'),
  paused('paused', '暂停'),
  stopped('stopped', '已停止');

  const MedicationPlanState(this.code, this.label);

  final String code;
  final String label;
}

MedicationPlanState medicationPlanStateOf(MedicationChangeType type) {
  switch (type) {
    case MedicationChangeType.stop:
      return MedicationPlanState.stopped;
    case MedicationChangeType.hold:
      return MedicationPlanState.paused;
    case MedicationChangeType.start:
    case MedicationChangeType.resume:
    case MedicationChangeType.doseChange:
    case MedicationChangeType.routeChange:
    case MedicationChangeType.frequencyChange:
      return MedicationPlanState.using;
  }
}

/// 变更史与「当前用药」不一致的类型。
enum MedicationPlanIssueKind {
  stoppedStillActive('stopped_still_active', '已停药但当前用药仍在用'),
  missingCurrentRecord('missing_current_record', '变更史显示在用但当前用药无记录');

  const MedicationPlanIssueKind(this.code, this.label);

  final String code;
  final String label;
}

/// 一条不一致：药名 + 类型 + 依据的最近一次变更。
class MedicationPlanIssue {
  const MedicationPlanIssue({
    required this.drug,
    required this.kind,
    required this.latest,
    this.medicationStatus,
  });

  final String drug;
  final MedicationPlanIssueKind kind;
  final MedicationChangeEntry latest;
  final String? medicationStatus;

  String get statusLabel {
    switch ((medicationStatus ?? '').trim()) {
      case 'active':
        return '在用';
      case 'paused':
        return '暂停';
      case 'stopped':
        return '停用';
      default:
        return '未记录';
    }
  }

  /// 一行文案，界面直接用。
  String get label {
    if (kind == MedicationPlanIssueKind.stoppedStillActive) {
      return '${latest.drug}：${latest.date} 已「${latest.typeLabel}」，但当前用药仍标为「$statusLabel」';
    }
    return '${latest.drug}：${latest.date} 起为「${latest.typeLabel}」，但当前用药里没有这条药';
  }
}

/// 每个药名最近一次变更（同日按传入顺序后者优先，调用方已按日期倒序）。
Map<String, MedicationChangeEntry> latestChangeByDrug(
  Iterable<MedicationChangeEntry> entries,
) {
  final latest = <String, MedicationChangeEntry>{};
  for (final entry in entries) {
    latest.putIfAbsent(medicationNameKey(entry.drug), () => entry);
  }
  return latest;
}
