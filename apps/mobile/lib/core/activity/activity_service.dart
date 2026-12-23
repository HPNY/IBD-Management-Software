/// 疾病活动度仪表盘（G1 PRD §2.6.1）：状态灯 / 倒计时 / 评分提取。
library;

import '../lab/lab_value.dart';

/// 炎症三联：规范名 → 展示名。
const kInflammationTrio = <MapEntry<String, String>>[
  MapEntry('超敏C反应蛋白', 'CRP'),
  MapEntry('血沉', 'ESR'),
  MapEntry('粪便钙卫蛋白', '钙卫蛋白'),
];

/// 单指标灯态：green=正常 · red=偏高 · gray=无数据。
///
/// 按检验项判定，「有数值且正常」与「没这项/无数值」必须分开：
/// [labNumericFlag] 对参考范围内的正常值返回 `null`，不能仅凭 flag 判灯。
/// - item 为空、无有效数值或无数值口径（带运算符、定性原文）→ gray；
/// - 有数值且 flag == 'high' → red；
/// - 其余有数值（flag 为 null / 'low' 等）→ green；low 视为非炎症升高。
String inflammationLightOfItem(Map<String, dynamic>? item) {
  if (item == null) return 'gray';
  final lv = LabValue.ofRow(item);
  final value = lv.value;
  if (value == null || !value.isFinite || !lv.canCompare || lv.qualitative) {
    return 'gray';
  }
  if (item['flag'] == 'high') return 'red';
  return 'green';
}

/// 灯态的文字表达：颜色之外的第二重编码（WCAG 1.4.1）。
///
/// 只靠颜色区分状态，色盲与灰度打印下信息会丢失；状态灯必须同时给文字。
String inflammationStateText(String light) => switch (light) {
      'red' => '偏高',
      'green' => '正常',
      _ => '未测',
    };

/// 从最近检验行列表挑出某规范名的最新一条 item 及其所在检验日期。
/// labs: 每项含 items: List，item 含 nameNorm/value/unit/flag；按 date 降序传入更稳妥。
({Map<String, dynamic> item, String date})? latestLabItemWithDate(
  List<Map<String, dynamic>> labs,
  String nameNorm,
) {
  final sorted = [...labs]
    ..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
  for (final lab in sorted) {
    final items = lab['items'];
    if (items is! List) continue;
    for (final raw in items) {
      if (raw is! Map) continue;
      final n = '${raw['nameNorm'] ?? raw['name_norm'] ?? ''}';
      if (n == nameNorm) {
        return (
          item: Map<String, dynamic>.from(raw),
          date: '${lab['date']}',
        );
      }
    }
  }
  return null;
}

/// 从最近检验行列表挑出某规范名的最新一条 item。
/// labs: 每项含 items: List，item 含 nameNorm/value/unit/flag；按 date 降序传入更稳妥。
Map<String, dynamic>? latestLabItem(
  List<Map<String, dynamic>> labs,
  String nameNorm,
) =>
    latestLabItemWithDate(labs, nameNorm)?.item;

/// 距下一次计划注射的天数（可为负=已过期未打）。无待打返回 null。
int? daysUntilInjection(String? plannedDate, {DateTime? now}) {
  if (plannedDate == null || plannedDate.isEmpty) return null;
  final planned = DateTime.tryParse(plannedDate);
  if (planned == null) return null;
  final ref = (now ?? DateTime.now());
  final today = DateTime(ref.year, ref.month, ref.day);
  final target = DateTime(planned.year, planned.month, planned.day);
  return target.difference(today).inDays;
}

/// 从检查 score/findings 自由文本提取 Limberg 分级（0–4 / I–IV）。
/// 匹配失败返回 null，不抛错。
String? extractLimberg(String? score, String? findings) {
  final text = '${score ?? ''} ${findings ?? ''}';
  final m = RegExp(
    r'Limberg\s*[：:]?\s*([0-4]|[IViv]{1,4})',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return null;
  return m.group(1)!.toUpperCase();
}

/// 从检查自由文本提取 SES-CD 数值。
String? extractSesCd(String? score, String? findings) {
  final text = '${score ?? ''} ${findings ?? ''}';
  final m = RegExp(
    r'SES\s*-\s*CD\s*[：:]?\s*([0-9]+(?:\.[0-9]+)?)',
    caseSensitive: false,
  ).firstMatch(text);
  return m?.group(1);
}
