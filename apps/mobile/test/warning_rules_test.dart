import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/rules/warning_rules.dart';
import 'package:ibd_mobile/features/rules/warning_rules_page.dart';

Map<String, dynamic> lab(String name, num value, String date,
        {String? flag, num? refMax}) =>
    {
      'name_norm': name,
      'value': value,
      'date': date,
      'flag': flag,
      'ref_max': refMax,
    };

void main() {
  test('规则表自检：编号 1–10 连续、编码唯一、输出无禁令词', () {
    expect(warningRuleTableIssue(), isNull);
    expect(kWarningRules.length, 10);
    expect(kWarningRules.map((r) => r.no).toList(),
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  });

  test('FCP 分层：≤50 / 50–150 / >150，且不出现「缓解」', () {
    expect(fcpTierOf(50), FcpTier.negative);
    expect(fcpTierOf(50.1), FcpTier.gray);
    expect(fcpTierOf(150), FcpTier.gray);
    expect(fcpTierOf(150.1), FcpTier.elevated);
    for (final tier in FcpTier.values) {
      expect(fcpTierLabel(tier), isNot(contains('缓解')));
    }
  });

  test('规则 1：淋巴细胞 < 1.1 命中感染风险', () {
    final hits = evaluateWarningRules(WarningInputs(
      labs: [lab('淋巴细胞', 0.9, '2026-12-01', flag: 'low')],
    ));
    expect(hits.single.rule, WarningRuleCode.infectionRisk);
    expect(hits.single.message, contains('淋巴细胞'));
    expect(hits.single.level, WarningLevel.alert);
    expect(
      evaluateWarningRules(
          WarningInputs(labs: [lab('淋巴细胞', 2.0, '2026-12-01')])),
      isEmpty,
    );
  });

  test('规则 2：CRP ≥5 且 FCP >150 命中；灰区只记录；CRP 不高不命中', () {
    final alert = evaluateWarningRules(WarningInputs(
      labs: [
        lab('超敏C反应蛋白', 8, '2026-12-01'),
        lab('粪便钙卫蛋白', 320, '2026-12-01'),
      ],
    ));
    expect(alert.single.level, WarningLevel.alert);
    expect(alert.single.message, contains('请与医生沟通'));

    final gray = evaluateWarningRules(WarningInputs(
      labs: [
        lab('超敏C反应蛋白', 8, '2026-12-01'),
        lab('粪便钙卫蛋白', 120, '2026-12-01'),
      ],
    ));
    expect(gray.single.level, WarningLevel.info);
    expect(gray.single.message, contains('灰区'));
    expect(gray.single.message, isNot(contains('缓解')));

    expect(
      evaluateWarningRules(WarningInputs(
        labs: [
          lab('超敏C反应蛋白', 2, '2026-12-01'),
          lab('粪便钙卫蛋白', 320, '2026-12-01'),
        ],
      )),
      isEmpty,
    );
  });

  test('规则 3/4：7 天内提示预约，过期提示核对', () {
    final appt = evaluateWarningRules(WarningInputs(
      injections: [
        {
          'id': 'i1',
          'drug': '喜开悦',
          'planned_date': '2026-12-28',
          'actual_date': null,
        },
      ],
      now: DateTime(2026, 12, 21),
    ));
    expect(appt.single.rule, WarningRuleCode.injectionAppointment);
    expect(appt.single.message, contains('2026-12-28'));

    final overdue = evaluateWarningRules(WarningInputs(
      injections: [
        {
          'id': 'i2',
          'drug': '喜开悦',
          'planned_date': '2026-11-01',
          'actual_date': null,
        },
      ],
      now: DateTime(2026, 12, 21),
    ));
    expect(overdue.single.rule, WarningRuleCode.injectionOverdue);
    expect(overdue.single.message, contains('已过'));
  });

  test('规则 5：P1M 到期提示，as_directed 不判逾期', () {
    final overdue = evaluateWarningRules(WarningInputs(
      monitoring: [
        {
          'drug': '乌帕替尼',
          'item': '肝功能',
          'planned_frequency': 'P1M',
          'last_date': '2026-10-01',
        },
      ],
      now: DateTime(2026, 12, 21),
    ));
    expect(overdue.single.rule, WarningRuleCode.monitoringOverdue);
    expect(overdue.single.message, contains('请按医嘱安排'));

    expect(
      evaluateWarningRules(WarningInputs(
        monitoring: [
          {
            'drug': '乌帕替尼',
            'item': '肝功能',
            'planned_frequency': 'as_directed',
            'last_date': '2020-01-01',
          },
        ],
        now: DateTime(2026, 12, 21),
      )),
      isEmpty,
    );
  });

  test('规则 6：待核对队列有条目时提示', () {
    expect(
      evaluateWarningRules(const WarningInputs(pendingReviewCount: 2))
          .single
          .rule,
      WarningRuleCode.parseFailed,
    );
    expect(evaluateWarningRules(const WarningInputs()), isEmpty);
  });

  test('规则 7：4 周内体重下降 ≥5% 提示', () {
    final hits = evaluateWarningRules(WarningInputs(
      nutrition: [
        {'record_date': '2026-11-25', 'weight_kg': 62.0},
        {'record_date': '2026-12-18', 'weight_kg': 58.0},
      ],
      now: DateTime(2026, 12, 21),
    ));
    expect(hits.single.rule, WarningRuleCode.weightDrop);
    expect(hits.single.message, contains('复诊时提及'));
  });

  test('规则 8：此前 3 次正常、本次异常 → 新发异常', () {
    final hits = evaluateWarningRules(WarningInputs(
      labs: [
        lab('超敏C反应蛋白', 2, '2026-06-01', refMax: 5),
        lab('超敏C反应蛋白', 2.5, '2026-07-01', refMax: 5),
        lab('超敏C反应蛋白', 3, '2026-08-01', refMax: 5),
        lab('超敏C反应蛋白', 9, '2026-12-01', refMax: 5),
      ],
    ));
    expect(hits.single.rule, WarningRuleCode.newAbnormal);
    expect(hits.single.message, contains('新发异常'));
  });

  test('规则 9：连续 2 次异常 → 连续异常', () {
    final hits = evaluateWarningRules(WarningInputs(
      labs: [
        lab('超敏C反应蛋白', 8, '2026-11-01', refMax: 5),
        lab('超敏C反应蛋白', 9, '2026-12-01', refMax: 5),
      ],
    ));
    expect(hits.single.rule, WarningRuleCode.persistentAbnormal);
    expect(hits.single.message, contains('连续异常'));
  });

  test('规则 10：症状趋势只展示，不判上升/恶化', () {
    final hits = evaluateWarningRules(WarningInputs(
      symptoms: [
        {'date': '2026-12-10', 'diarrhea_count': 3, 'pain_level': 4},
        {'date': '2026-12-20', 'diarrhea_count': 5, 'pain_level': 6},
      ],
      now: DateTime(2026, 12, 21),
    ));
    expect(hits.single.rule, WarningRuleCode.symptomTrend);
    expect(hits.single.message, contains('只展示'));
    expect(warningCopyIssue(hits.single.message), isNull);
  });

  test('全部规则命中时，任何文案都不含全局禁令词', () {
    final hits = evaluateWarningRules(WarningInputs(
      labs: [
        lab('淋巴细胞', 0.9, '2026-12-01', flag: 'low'),
        lab('超敏C反应蛋白', 8, '2026-12-01', refMax: 5),
        lab('粪便钙卫蛋白', 320, '2026-12-01'),
      ],
      injections: [
        {
          'id': 'i1',
          'drug': '喜开悦',
          'planned_date': '2026-11-01',
          'actual_date': null
        },
      ],
      monitoring: [
        {
          'drug': '乌帕替尼',
          'item': '肝功能',
          'planned_frequency': 'P1M',
          'last_date': '2026-10-01',
        },
      ],
      nutrition: [
        {'record_date': '2026-11-25', 'weight_kg': 62.0},
        {'record_date': '2026-12-18', 'weight_kg': 58.0},
      ],
      symptoms: [
        {'date': '2026-12-20', 'diarrhea_count': 5, 'pain_level': 6},
      ],
      pendingReviewCount: 1,
      now: DateTime(2026, 12, 21),
    ));
    expect(hits.length, greaterThanOrEqualTo(6));
    for (final hit in hits) {
      expect(warningCopyIssue(hit.message), isNull, reason: hit.message);
    }
    expect(warningHitSummary(hits), contains('命中'));
  });

  testWidgets('规则页：命中区与 10 条规则表都渲染', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WarningRulesPage(
          loader: () async => WarningInputs(
            labs: [lab('淋巴细胞', 0.9, '2026-12-01', flag: 'low')],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('本机命中'), findsOneWidget);
    expect(find.text('规则表（10 类）'), findsOneWidget);
    expect(find.text('1. 感染风险'), findsWidgets);
    expect(find.textContaining('淋巴细胞'), findsWidgets);
  });

  testWidgets('规则页：无命中时给中性提示', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
          home: WarningRulesPage(loader: () async => const WarningInputs())),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('当前没有命中任何预警规则。'), findsOneWidget);
    expect(find.text('本机命中'), findsNothing);
  });
}
