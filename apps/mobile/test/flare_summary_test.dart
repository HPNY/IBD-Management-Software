import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/flare/flare_repository.dart';
import 'package:ibd_mobile/core/flare/flare_service.dart';
import 'package:ibd_mobile/core/flare/flare_summary.dart';

import 'support/advisory_copy_guard.dart';

void main() {
  final red = FlareResult(
    level: FlareLevel.red,
    headline: '警告 · 请尽快联系医生/就医',
    reasons: const ['出现便血（日记/排便）', '腹痛 ≥8 分'],
    advice: '请携带就诊摘要与检验数据，按需急诊/门诊。本应用不替代医生。',
  );

  test('R14-11：摘要含时间、级别、提示与带序号依据', () {
    final text = flareSummaryText(red, at: DateTime(2026, 12, 22, 14, 5));
    expect(text, contains('IBDers 发作预警摘要'));
    expect(text, contains('评估时间：2026-12-22 14:05'));
    expect(text, contains('级别：警告'));
    expect(text, contains('提示：警告 · 请尽快联系医生/就医'));
    expect(text, contains('1. 出现便血（日记/排便）'));
    expect(text, contains('2. 腹痛 ≥8 分'));
    expect(text, contains('不构成医疗诊断'));
    expect(advisoryHitsIn(text), isEmpty);
  });

  test('R14-11：无依据时写「暂无」，时间解析失败原样返回', () {
    final green = FlareResult(
      level: FlareLevel.green,
      headline: '正常 · 继续观察',
      reasons: const [],
      advice: '保持打卡与用药；异常变化再打开本页。',
    );
    final text = flareSummaryText(green, at: DateTime(2026, 1, 2, 8, 7));
    expect(text, contains('级别：正常'));
    expect(text, contains('依据：暂无'));
    expect(flareSummaryTime('not-a-date'), 'not-a-date');
    expect(flareSummaryTime('2026-01-02T08:07:00.000'), '2026-01-02 08:07');
  });

  test('R14-11：历史一行摘要格式固定', () {
    final item = FlareAssessment(
      id: 'a1',
      assessedAt: '2026-12-22T14:05:00.000',
      level: 'yellow',
      headline: '关注 · 近期症状有变化',
      reasons: const ['腹痛连续 3 天加重'],
      advice: '',
    );
    expect(flareAssessmentLine(item), '12-22 14:05 · 关注 · 1 条依据');
    final empty = FlareAssessment(
      id: 'a2',
      assessedAt: '2026-12-22T14:05:00.000',
      level: 'green',
      headline: '正常',
      reasons: const [],
      advice: '',
    );
    expect(flareAssessmentLine(empty), '12-22 14:05 · 正常 · 无依据');
  });

  test('护栏自检：摘要透传的越界措辞能被 advisoryHitsIn 捕获', () {
    final outOfBound = FlareResult(
      level: FlareLevel.red,
      headline: '建议立即复诊',
      reasons: const ['建议停药'],
      advice: '',
    );
    final text = flareSummaryText(
      outOfBound,
      at: DateTime(2026, 12, 22, 14, 5),
    );
    expect(text, contains('建议立即复诊'));
    expect(advisoryHitsIn(text), ['建议立即', '建议停药']);
  });
}
