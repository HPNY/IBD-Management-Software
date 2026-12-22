/// 营养状态记录的展示与校验（V13-32 之后的 V13-33）。
///
/// 口径：BMI 由身高体重派生，**不能手改**；缺身高就留空，不估算。
/// 营养相关检验（白蛋白、前白蛋白、铁蛋白等）只在「检验」模块记录，
/// 这里不重复录入，也不另存一份。
library;

import 'record_entities.dart';

/// 录入量程（只做输入错误拦截，不做临床判断）。
const double kNutritionWeightMinKg = 1;
const double kNutritionWeightMaxKg = 400;
const double kNutritionHeightMinCm = 50;
const double kNutritionHeightMaxCm = 250;

/// BMI 展示口径：派生值 + 一位小数；缺身高时明确说「未记录（缺身高）」。
const String kNutritionBmiNote = 'BMI 由身高和体重自动算出，不能手改；缺身高就留空，不估算。';

/// 营养检验不双写：这里只记体重、身高、特殊饮食。
const String kNutritionDerivedNote = '白蛋白、前白蛋白、铁蛋白等营养相关检验在「检验」里记录，这里不重复录入。';

double? _num(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  return double.tryParse(raw.toString().trim());
}

double? weightOfRow(Map<String, dynamic> row) => _num(row['weight_kg']);

double? heightOfRow(Map<String, dynamic> row) => _num(row['height_cm']);

/// 读取 BMI：优先按身高体重现算（派生值不可手改），
/// 只有旧数据缺身高体重时才回落到落库的 bmi 列。
double? bmiOfRow(Map<String, dynamic> row) {
  final computed = bmiFrom(
    weightKg: weightOfRow(row),
    heightCm: heightOfRow(row),
  );
  if (computed != null) return computed;
  return _num(row['bmi']);
}

String weightLabel(double? kg) {
  if (kg == null || kg <= 0) return '未记录';
  return '${_trim(kg)} kg';
}

String heightLabel(double? cm) {
  if (cm == null || cm <= 0) return '未记录';
  return '${_trim(cm)} cm';
}

/// BMI 展示：派生值 + 「（派生）」后缀，避免被当成手填数据。
String bmiDisplay(double? bmi) {
  if (bmi == null) return bmiLabel(null);
  return '${bmi.toStringAsFixed(1)}（派生）';
}

/// 特殊饮食区间：开始 / 结束 / 进行中 / 仅备注。
String dietPeriodLabel({
  String? specialDiet,
  String? dietStart,
  String? dietEnd,
}) {
  final diet = (specialDiet ?? '').trim();
  final start = (dietStart ?? '').trim();
  final end = (dietEnd ?? '').trim();
  if (diet.isEmpty && start.isEmpty) return '';
  final name = diet.isEmpty ? '特殊饮食' : diet;
  if (start.isEmpty) return name;
  if (end.isEmpty) return '$name（$start 起，至今）';
  return '$name（$start → $end）';
}

/// 一行事实摘要：日期 · 体重 · 身高 · BMI（派生） · 特殊饮食区间。
String nutritionFactLine(Map<String, dynamic> row) {
  final parts = <String>[];
  final date = '${row['record_date'] ?? row['date'] ?? ''}'.trim();
  if (date.isNotEmpty) parts.add(date);
  parts.add('体重 ${weightLabel(weightOfRow(row))}');
  parts.add('身高 ${heightLabel(heightOfRow(row))}');
  parts.add('BMI ${bmiDisplay(bmiOfRow(row))}');
  final diet = dietPeriodLabel(
    specialDiet: row['special_diet'] as String?,
    dietStart: row['diet_start'] as String?,
    dietEnd: row['diet_end'] as String?,
  );
  if (diet.isNotEmpty) parts.add(diet);
  return parts.join(' · ');
}

/// 录入校验：日期必填；体重身高给量程；饮食结束不能早于开始。
String? nutritionDraftIssue({
  required String date,
  double? weightKg,
  double? heightCm,
  String? dietStart,
  String? dietEnd,
}) {
  if (date.trim().isEmpty) return '请选择日期';
  if (weightKg != null) {
    if (weightKg < kNutritionWeightMinKg || weightKg > kNutritionWeightMaxKg) {
      return '体重需在 ${_trim(kNutritionWeightMinKg)}–${_trim(kNutritionWeightMaxKg)} kg 之间，请确认输入';
    }
  }
  if (heightCm != null) {
    if (heightCm < kNutritionHeightMinCm || heightCm > kNutritionHeightMaxCm) {
      return '身高需在 ${_trim(kNutritionHeightMinCm)}–${_trim(kNutritionHeightMaxCm)} cm 之间，请确认输入';
    }
  }
  final start = (dietStart ?? '').trim();
  final end = (dietEnd ?? '').trim();
  if (start.isNotEmpty && end.isNotEmpty && end.compareTo(start) < 0) {
    return '特殊饮食的结束日期不能早于开始日期';
  }
  return null;
}

String _trim(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toString();
}
