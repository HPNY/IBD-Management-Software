import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/immunization_facts.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';

void main() {
  test('一行事实摘要：日期、类别、项目、剂次、结果', () {
    final line = immunizationFactLine({
      'record_date': '2026-10-08',
      'category': 'vaccine',
      'item': '流感疫苗',
      'dose_no': 1,
      'result': '已完成',
    });
    expect(
      line,
      '2026-10-08 · 疫苗 · 流感疫苗 · 第 1 剂 · 结果：已完成',
    );
  });

  test('筛查没有剂次时写「剂次未记录」，不写第 0 剂', () {
    final line = immunizationFactLine({
      'record_date': '2026-09-01',
      'category': 'screening',
      'item': '结核筛查',
      'result': '阴性',
    });
    expect(line, '2026-09-01 · 感染筛查 · 结核筛查 · 剂次未记录 · 结果：阴性');
    expect(line.contains('第 0 剂'), isFalse);
  });

  test('空字段不写「无」也不写空段', () {
    final line = immunizationFactLine({
      'record_date': '2026-08-01',
      'category': 'vaccine',
      'item': '肺炎疫苗',
    });
    expect(line, '2026-08-01 · 疫苗 · 肺炎疫苗 · 剂次未记录');
    expect(line.contains('无'), isFalse);
    expect(immunizationExtraFacts({'note': '  '}), isEmpty);
  });

  test('类别标签与未知类别', () {
    expect(immunizationCategoryOfRow({'category': 'vaccine'}),
        ImmunizationCategory.vaccine);
    expect(immunizationCategoryOfRow({'category': 'screening'}),
        ImmunizationCategory.screening);
    expect(immunizationCategoryOfRow({'category': 'other'}), isNull);
    expect(immunizationCategoryLabelOfRow({'category': 'other'}), '未记录类型');
  });

  test('剂次解析：数字、字符串、0 与非法值', () {
    expect(doseNoOfRow({'dose_no': 2}), 2);
    expect(doseNoOfRow({'dose_no': '3'}), 3);
    expect(doseNoOfRow({'dose_no': 0}), isNull);
    expect(doseNoOfRow({'dose_no': 'abc'}), isNull);
    expect(immunizationDoseLabel(null), '剂次未记录');
    expect(immunizationDoseLabel(2), '第 2 剂');
  });

  test('录入校验：日期与项目必填', () {
    expect(
      immunizationDraftIssue(date: '  ', item: '流感疫苗'),
      '请选择日期',
    );
    expect(
      immunizationDraftIssue(date: '2026-10-08', item: ' '),
      contains('请填写项目'),
    );
    expect(
      immunizationDraftIssue(date: '2026-10-08', item: '流感疫苗'),
      isNull,
    );
  });

  test('保存提示只陈述记录了什么', () {
    expect(
      immunizationSavedLabel(ImmunizationCategory.vaccine, ' 流感疫苗 '),
      '已记录：流感疫苗（疫苗）',
    );
    expect(
      immunizationSavedLabel(ImmunizationCategory.screening, '结核筛查'),
      '已记录：结核筛查（感染筛查）',
    );
  });

  test('固定文案不含建议/补种类措辞', () {
    for (final text in [
      kImmunizationNeutralNote,
      kImmunizationEmptyHint,
      kImmunizationAdvice
    ]) {
      expect(text.contains('建议接种'), isFalse, reason: text);
      expect(text.contains('需要补种'), isFalse, reason: text);
      expect(text.contains('应接种'), isFalse, reason: text);
    }
    expect(kImmunizationNeutralNote.contains('咨询医生'), isTrue);
  });
}
