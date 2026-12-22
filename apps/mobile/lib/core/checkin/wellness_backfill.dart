/// V13-28：每日症状日记「补录」口径——体重 / 体温 / 急性加重 / 夜间症状。
///
/// 为什么单独一层：
/// 1) 补录是「往过去某一天写四个字段」，不是重写整篇日记。直接调
///    `SymptomRepository.upsert` 会把该日已有的腹痛、排便等列全部覆盖成 NULL，
///    所以补录必须走 `upsertWellness`（只改这四列，其余原样保留）。
/// 2) 「没量过」是 NULL，不是 0。四项都可空，空着保存不等于「正常」。
/// 3) 体温有医学量程 35–42℃：越界不是「偏高/偏低」，而是录入错误，必须拒绝。
library;

import 'symptom_wellness.dart';

/// 体温合理量程（℃）。低于 35 或高于 42 视为录入错误，拒绝保存。
const double kFeverMinC = 35.0;
const double kFeverMaxC = 42.0;

/// 体重合理量程（kg）。只挡明显误录（0 或几百公斤），不做医学判定。
const double kWeightMinKg = 1.0;
const double kWeightMaxKg = 400.0;

/// 补录日期允许的最早日期：再早的日记没有意义，也避免误选到出生年。
DateTime get kBackfillEarliest => DateTime(2020, 1, 1);

/// 体温校验。空值合法（未测量）；越界返回提示文案，合法返回 null。
String? feverRangeIssue(double? feverC) {
  if (feverC == null) return null;
  if (feverC < kFeverMinC || feverC > kFeverMaxC) {
    final range = '${_fmt(kFeverMinC)}–${_fmt(kFeverMaxC)}℃';
    return '体温需在 $range 之间，请确认输入（当前 ${_fmt(feverC)}℃）';
  }
  return null;
}

/// 体重校验。空值合法（未测量）。
String? weightRangeIssue(double? weightKg) {
  if (weightKg == null) return null;
  if (weightKg < kWeightMinKg || weightKg > kWeightMaxKg) {
    final range = '${_fmt(kWeightMinKg)}–${_fmt(kWeightMaxKg)} kg';
    return '体重需在 $range 之间，请确认输入（当前 ${_fmt(weightKg)} kg）';
  }
  return null;
}

/// 补录表单的一次输入。未触碰的字段保持「不改动」语义。
class WellnessBackfillDraft {
  const WellnessBackfillDraft({
    required this.date,
    this.weightKg,
    this.feverC,
    this.flareFlag,
    this.nocturnalSymptom,
    this.weightTouched = false,
    this.feverTouched = false,
    this.flareTouched = false,
    this.nocturnalTouched = false,
  });

  final String date;
  final double? weightKg;
  final double? feverC;
  final bool? flareFlag;
  final bool? nocturnalSymptom;
  final bool weightTouched;
  final bool feverTouched;
  final bool flareTouched;
  final bool nocturnalTouched;

  /// 四项是否一项都没填。空草稿允许保存，但不会改动任何数据。
  bool get isEmpty =>
      !weightTouched && !feverTouched && !flareTouched && !nocturnalTouched;

  /// 校验结果：第一个命中的问题；都合法返回 null。
  String? get issue {
    final feverIssue = feverTouched ? feverRangeIssue(feverC) : null;
    if (feverIssue != null) return feverIssue;
    final weightIssue = weightTouched ? weightRangeIssue(weightKg) : null;
    return weightIssue;
  }

  /// 只包含「被触碰」字段的补丁，交给 `upsertWellness` 合并写库。
  Map<String, Object?> toPatch() {
    final patch = <String, Object?>{};
    if (weightTouched) patch['weight_kg'] = weightKg;
    if (feverTouched) patch['fever_c'] = feverC;
    if (flareTouched) {
      patch['flare_flag'] = flareFlag == null ? null : (flareFlag! ? 1 : 0);
    }
    if (nocturnalTouched) {
      patch['nocturnal_symptom'] =
          nocturnalSymptom == null ? null : (nocturnalSymptom! ? 1 : 0);
    }
    return patch;
  }
}

/// Flare 联动提示：体温 >38℃ 或自述急性加重时，说明会写入发作预警。
/// 两者都没有返回 null（界面不显示横幅）。
String? flareLinkageNote({double? feverC, bool? flareFlag}) {
  final notes = <String>[];
  final feverReason = feverFlareReason(feverC);
  if (feverReason != null) {
    notes
        .add('体温 ${_fmt(feverC!)}℃（>${_fmt(kFeverRedThresholdC)}℃），将计入发作预警 🔴');
  }
  if (flareFlag == true) {
    notes.add('已标记急性加重，预警原因写「今日自述急性加重」');
  }
  return notes.isEmpty ? null : notes.join('；');
}

/// 保存后的反馈文案。
String wellnessBackfillSavedLabel(WellnessBackfillDraft draft) {
  final parts = <String>[];
  if (draft.weightTouched) {
    parts.add(
        draft.weightKg == null ? '体重已清空' : '体重 ${_fmt(draft.weightKg!)} kg');
  }
  if (draft.feverTouched) {
    parts.add(draft.feverC == null ? '体温已清空' : '体温 ${_fmt(draft.feverC!)}℃');
  }
  if (draft.flareTouched) {
    parts.add(draft.flareFlag == null
        ? '急性加重未记录'
        : (draft.flareFlag! ? '急性加重：是' : '急性加重：否'));
  }
  if (draft.nocturnalTouched) {
    parts.add(draft.nocturnalSymptom == null
        ? '夜间症状未记录'
        : (draft.nocturnalSymptom! ? '夜间症状：有' : '夜间症状：无'));
  }
  if (parts.isEmpty) return '${draft.date} 未改动任何一项';
  return '${draft.date} 已补录：${parts.join('、')}';
}

/// 该日已有日记时的提示（补录只改四项，不动其他列）。
String wellnessBackfillExistingNote(bool hasExisting) => hasExisting
    ? '这一天已有打卡记录。补录只会更新体重 / 体温 / 急性加重 / 夜间症状四项，腹痛、排便等已填内容保持不变。'
    : '这一天还没有打卡记录。补录会新建一条日记，只填这四项，其余留空。';

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
