import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/survey/sf36_scoring.dart';
import 'package:ibd_mobile/core/survey/survey_kit.dart';

/// V13-05（SF-36 命名与可比性禁令）+ V13-06（IBDQ 自定义 10 题）。
void main() {
  test('V13-05：SF-36 标题改为「生活质量自评（简化版）」，不再以标准分名义呈现', () {
    final title = SurveyKit.kindTitle('SF36');
    expect(title, contains('简化版'));
    expect(title, contains('非标准 SF-36'));
    expect(title.startsWith('SF-36'), isFalse);
  });

  test('V13-05：量表页常驻可比性禁令（非授权、不可与文献/常模对照）', () {
    final note = SurveyKit.comparabilityNote('SF36');
    expect(note, isNotEmpty);
    expect(note, contains('非授权简化版'));
    expect(note, contains('不可与文献或常模的标准 SF-36 分值对照'));
    // V13-39：不得以「SF-36 得分」暗示标准分。
    expect(note, isNot(contains('SF-36 得分')));
    expect(SurveyKit.introFor('SF36'), isNot(contains('标准 8 维')));
    expect(note, contains('无 PCS/MCS'));
  });

  test('V13-05：8 域 0–100 与旧版计分逐项一致（独立重算比对）', () {
    final scores = List<int>.generate(36, (i) => i % 5);
    final result = Sf36Scoring.scoreAll(scores);
    expect(result.domains.length, 8);
    for (final entry in Sf36Domains.byId.entries) {
      final idx = entry.value;
      final sum = idx.fold<int>(0, (a, i) => a + scores[i]);
      final expected = (100 * sum / (4 * idx.length)).round();
      expect(result.domains[entry.key], expected, reason: '域 ${entry.key}');
      expect(result.domains[entry.key], inInclusiveRange(0, 100));
    }
  });

  test('V13-06：IBDQ 标题含「自定义」且声明非 SIBDQ', () {
    final title = SurveyKit.kindTitle('IBDQ');
    expect(title, contains('自定义'));
    expect(title, contains('10 题'));
    expect(title, contains('非 SIBDQ'));
  });

  test('V13-06：IBDQ 总分域 10–50（10 题 × 1–5），断言下界/上界', () {
    final qs = SurveyKit.questionsFor('IBDQ');
    final opts = SurveyKit.optionsFor('IBDQ');
    expect(qs.length, 10);
    expect(opts.length, 5);
    final minTotal =
        qs.length * opts.map((o) => o.value).reduce((a, b) => a < b ? a : b);
    final maxTotal =
        qs.length * opts.map((o) => o.value).reduce((a, b) => a > b ? a : b);
    expect(minTotal, 10);
    expect(maxTotal, 50);
    // 分档边界必须落在 10–50 内，且与 PRD §2.7.4 的 40/30 一致。
    expect(SurveyKit.ibdqBand(50), '较好');
    expect(SurveyKit.ibdqBand(40), '较好');
    expect(SurveyKit.ibdqBand(39), '一般');
    expect(SurveyKit.ibdqBand(30), '一般');
    expect(SurveyKit.ibdqBand(29), '较差（可与医生讨论）');
  });

  test('V13-06：IBDQ 说明不含 SIBDQ 互换暗示', () {
    final note = SurveyKit.comparabilityNote('IBDQ');
    expect(note, contains('非标准 SIBDQ'));
    expect(note, isNot(contains('SIBDQ 得分')));
    expect(note, contains('不等价'));
    expect(SurveyKit.comparabilityNote('PHQ9'), isEmpty);
  });
}
