/// V13-19：每日症状日记新增 4 项（体重 / 体温 / 急性加重 / 夜间症状）的
/// 读取与判定口径（PRD §2.7.1）。
library;

///
/// 为什么单独一层：这三个字段的「有没有值」比数值本身更重要——
/// 「没量过」必须是 NULL，不能是 0；否则体重趋势会出现假点、
/// 体温会把每个人都判成正常。所有读取都走这里，避免各处自己 `as num`。

import '../db/repositories.dart';

/// Flare 🔴 的体温阈值：**严格大于** 38℃（验收：feverC>38 触发）。
const double kFeverRedThresholdC = 38.0;

double? _numOf(Object? v) => v is num ? v.toDouble() : null;

/// 体重（kg）；未记录返回 null。
double? weightKgOfRow(Map<String, dynamic> row) => _numOf(row['weight_kg']);

/// 体温（℃）；未记录返回 null。
double? feverCOfRow(Map<String, dynamic> row) => _numOf(row['fever_c']);

/// 自述急性加重；未记录（null）与「否」区分开。
bool? flareFlagOfRow(Map<String, dynamic> row) {
  final v = row['flare_flag'];
  if (v == null) return null;
  return v == 1 || v == true || v == '1';
}

/// 夜间症状；未记录（null）与「否」区分开。
bool? nocturnalSymptomOfRow(Map<String, dynamic> row) {
  final v = row['nocturnal_symptom'];
  if (v == null) return null;
  return v == 1 || v == true || v == '1';
}

/// 体温是否达到 Flare 🔴 条件；未记录（null）不参与判定。
bool feverTriggersRed(double? feverC) =>
    feverC != null && feverC > kFeverRedThresholdC;

/// 体温触发 🔴 时的原因文案；未触发返回 null。
String? feverFlareReason(double? feverC) {
  if (!feverTriggersRed(feverC)) return null;
  return '体温 ${feverC!.toStringAsFixed(1)}℃（>${kFeverRedThresholdC.toStringAsFixed(0)}℃）';
}

/// 体重趋势点：只收有测量值的日记，按日期升序（旧 → 新）。
List<({String date, double value})> weightPoints(
    Iterable<Map<String, dynamic>> diaries) {
  final points = <({String date, double value})>[];
  for (final d in diaries) {
    final w = weightKgOfRow(d);
    final date = '${d['date'] ?? ''}'.trim();
    if (w == null || date.isEmpty) continue;
    points.add((date: date, value: w));
  }
  points.sort((a, b) => a.date.compareTo(b.date));
  return points;
}

/// 表单输入 → 数值。兼容全角句点与「℃/kg」等单位后缀，解析不出返回 null。
double? wellnessNumberFromText(String raw) {
  var t = raw.trim();
  if (t.isEmpty) return null;
  t = t.replaceAll('。', '.').replaceAll('．', '.');
  t = t.replaceAll(RegExp(r'(kg|KG|Kg|公斤|℃|°C|C)$'), '').trim();
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// 供列表/摘要展示：有值显示数值，无值显示「未记录」。
String wellnessValueLabel(double? v, String unit) =>
    v == null ? '未记录' : '${_trimNumber(v)}$unit';

String _trimNumber(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toStringAsFixed(1);
}

/// 打卡表单读取一行日记的 4 项（用于回读与测试断言）。
({double? weightKg, double? feverC, bool? flareFlag, bool? nocturnal})
    wellnessOfRow(Map<String, dynamic> row) => (
          weightKg: weightKgOfRow(row),
          feverC: feverCOfRow(row),
          flareFlag: flareFlagOfRow(row),
          nocturnal: nocturnalSymptomOfRow(row),
        );

/// 便捷：把 SymptomRepository 的全部日记按日期升序返回（体重趋势用）。
Future<List<Map<String, dynamic>>> diariesAscending(
    SymptomRepository repo) async {
  final rows = await repo.listAll();
  final copy = List<Map<String, dynamic>>.from(rows);
  copy.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  return copy;
}
