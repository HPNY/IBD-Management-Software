import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/encounter_facts.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';

void main() {
  group('V13-31 就诊事实串', () {
    test('空字段跳过，不写「无」', () {
      final line = encounterFactLine({
        'visit_date': '2026-11-02',
        'encounter_type': 'outpatient',
        'department': '消化内科',
      });
      expect(line, contains('2026-11-02'));
      expect(line, contains('门诊'));
      expect(line, contains('消化内科'));
      expect(line, isNot(contains('无')));
      expect(line, isNot(contains('医生')));
    });

    test('门诊字段齐全时按事实顺序拼接', () {
      final line = encounterFactLine({
        'visit_date': '2026-11-02',
        'encounter_type': 'outpatient',
        'facility': '市一院',
        'department': '消化内科',
        'doctor': '王医生',
        'chief_complaint': '腹痛三天',
        'management': '开药，两周后复诊',
      });
      expect(line,
          '2026-11-02 · 门诊 · 市一院 · 消化内科 · 医生 王医生 · 主诉：腹痛三天 · 处理：开药，两周后复诊');
    });

    test('住院补住院号与入院出院，急诊只记原因与去向', () {
      final inpatient = encounterFactLine({
        'visit_date': '2026-10-01',
        'encounter_type': 'inpatient',
        'admitted_at': '2026-10-01',
        'discharged_at': '2026-10-08',
        'admission_no': 'ZY20261001',
      });
      expect(inpatient, contains('住院'));
      expect(inpatient, contains('住院号 ZY20261001'));

      final emergency = encounterFactLine({
        'visit_date': '2026-09-15',
        'encounter_type': 'emergency',
        'chief_complaint': '大量便血',
        'management': '留观后转消化科',
      });
      expect(emergency, contains('急诊'));
      expect(emergency, contains('主诉：大量便血'));
      expect(emergency, contains('处理：留观后转消化科'));
    });

    test('未知类型不猜，显示未记录类型', () {
      expect(encounterTypeOfRow({'encounter_type': 'telemedicine'}), isNull);
      expect(
          encounterTypeLabelOfRow({'encounter_type': 'telemedicine'}), '未记录类型');
      expect(encounterTypeLabelOfRow({}), '未记录类型');
      expect(encounterTypeLabelOfRow({'encounterType': 'inpatient'}), '住院');
    });

    test('摘要只引用最近一次就诊', () {
      final rows = [
        {
          'visit_date': '2026-03-01',
          'encounter_type': 'outpatient',
          'department': 'A'
        },
        {
          'visit_date': '2026-11-20',
          'encounter_type': 'outpatient',
          'department': 'B'
        },
        {
          'visit_date': '2026-07-05',
          'encounter_type': 'emergency',
          'department': 'C'
        },
      ];
      final line = latestEncounterSummaryLine(rows);
      expect(line, startsWith('最近就诊：'));
      expect(line, contains('2026-11-20'));
      expect(line, contains('B'));
      expect(line, isNot(contains('2026-03-01')));
      expect(latestEncounterSummaryLine(const []), isNull);
    });

    test('住院附加事实按顺序输出，空值不出现', () {
      expect(
        encounterExtraFacts({
          'admitted_at': '2026-10-01',
          'discharged_at': '2026-10-08',
          'admission_no': 'ZY1',
          'discharge_summary_path': 'reports/zy1.pdf',
          'note': '带药出院',
        }),
        [
          '入院 2026-10-01',
          '出院 2026-10-08',
          '住院号 ZY1',
          '出院小结 reports/zy1.pdf',
          '备注 带药出院',
        ],
      );
      expect(encounterExtraFacts({'encounter_type': 'outpatient'}), isEmpty);
      expect(encounterExtraFacts({'note': '   '}), isEmpty);
    });

    test('录入校验：日期必填，主诉或处理至少一项', () {
      expect(
        encounterDraftIssue(date: '', chiefComplaint: '腹痛', management: ''),
        '请选择就诊日期',
      );
      expect(
        encounterDraftIssue(
            date: '2026-11-01', chiefComplaint: '  ', management: ''),
        contains('至少填写主诉或处理'),
      );
      expect(
        encounterDraftIssue(
            date: '2026-11-01', chiefComplaint: '腹痛', management: ''),
        isNull,
      );
      expect(
        encounterDraftIssue(
            date: '2026-11-01', chiefComplaint: '', management: '开药'),
        isNull,
      );
    });

    test('三类枚举与 PRD 一致', () {
      expect(kEncounterTypes.map((t) => t.code).toList(),
          ['outpatient', 'inpatient', 'emergency']);
      expect(kEncounterTypes.map((t) => t.label).toList(), ['门诊', '住院', '急诊']);
    });
  });
}
