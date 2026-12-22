/// 疫苗 / 感染筛查的展示与校验（V13-32）。
///
/// 口径：只记录已经发生的接种与筛查，不判断是否需要接种。
/// 所以这里没有任何「该不该打」的推断，也不出现建议类文案。
library;

import '../records/record_entities.dart';

/// 读取一行的类别（兼容 camelCase 与旧列名）。
ImmunizationCategory? immunizationCategoryOfRow(Map<String, dynamic> row) {
  final raw = row['category'] ?? row['record_category'];
  return immunizationCategoryFromCode(raw?.toString());
}

/// 类别标签；认不出时返回「未记录类型」而不是猜成疫苗。
String immunizationCategoryLabelOfRow(Map<String, dynamic> row) =>
    immunizationCategoryOfRow(row)?.label ?? '未记录类型';

String? _text(Map<String, dynamic> row, String key) {
  final raw = row[key];
  if (raw == null) return null;
  final value = raw.toString().trim();
  return value.isEmpty ? null : value;
}

/// 剂次文案：未记录就是未记录，不写成「第 0 剂」。
String immunizationDoseLabel(int? doseNo) {
  if (doseNo == null || doseNo <= 0) return '剂次未记录';
  return '第 $doseNo 剂';
}

int? doseNoOfRow(Map<String, dynamic> row) {
  final raw = row['dose_no'] ?? row['doseNo'];
  if (raw is int) return raw <= 0 ? null : raw;
  if (raw is num) {
    final value = raw.toInt();
    return value <= 0 ? null : value;
  }
  final parsed = int.tryParse('${raw ?? ''}'.trim());
  return (parsed == null || parsed <= 0) ? null : parsed;
}

/// 一行事实摘要：日期 · 类别 · 项目 · 第 n 剂 · 结果：…。
String immunizationFactLine(Map<String, dynamic> row) {
  final parts = <String>[];
  final date = _text(row, 'record_date') ?? _text(row, 'date');
  if (date != null) parts.add(date);
  parts.add(immunizationCategoryLabelOfRow(row));
  final item = _text(row, 'item');
  if (item != null) parts.add(item);
  parts.add(immunizationDoseLabel(doseNoOfRow(row)));
  final result = _text(row, 'result');
  if (result != null) parts.add('结果：$result');
  return parts.join(' · ');
}

/// 备注等补充项；没有就返回空列表，界面不写「无」。
List<String> immunizationExtraFacts(Map<String, dynamic> row) {
  final note = _text(row, 'note');
  return note == null ? const [] : ['备注：$note'];
}

/// 录入校验：日期与项目必填，其余可空。
String? immunizationDraftIssue({
  required String date,
  required String item,
}) {
  if (date.trim().isEmpty) return '请选择日期';
  if (item.trim().isEmpty) return '请填写项目，例如：流感疫苗、结核筛查';
  return null;
}

/// 保存后的提示：只说记录了什么，不给任何接种意见。
String immunizationSavedLabel(ImmunizationCategory category, String item) =>
    '已记录：${item.trim()}（${category.label}）';

/// 中性空态文案：不催促、不暗示缺项。
const String kImmunizationEmptyHint = '暂无记录。\n把已经打过的疫苗、做过的筛查记在这里，复诊时可以直接给医生看。';

/// 固定口径：只记录，不判断。
const String kImmunizationNeutralNote = '这里只记录已经发生的项目，不做「该不该接种」的判断；具体请咨询医生。';
