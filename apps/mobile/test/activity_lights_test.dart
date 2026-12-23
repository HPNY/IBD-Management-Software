import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/activity/activity_service.dart';
import 'package:ibd_mobile/core/lab/lab_value.dart';

void main() {
  group('inflammationLightOfItem', () {
    // 录入/改值落库的真实口径：数值列 + 原文列 + 按参考范围算出的 flag。
    Map<String, dynamic> crpRow({
      double? value,
      String? text,
      String? flag,
      int qualitative = 0,
      String? operator,
    }) =>
        {
          'nameNorm': '超敏C反应蛋白',
          'value': value,
          'value_text': text,
          'value_operator': operator,
          'value_qualitative': qualitative,
          'unit': 'mg/L',
          'flag': flag,
        };

    test('正常：参考范围内 flag=null 但有数值 → green/正常', () {
      final flag = labNumericFlag(3.1, refMax: 5);
      expect(flag, isNull, reason: 'labNumericFlag 对正常值返回 null 是既有约定');
      final item = crpRow(value: 3.1, text: '3.1', flag: flag);
      expect(inflammationLightOfItem(item), 'green');
      expect(inflammationStateText(inflammationLightOfItem(item)), '正常');
    });

    test('high → red/偏高', () {
      final item = crpRow(value: 8.0, text: '8', flag: 'high');
      expect(inflammationLightOfItem(item), 'red');
      expect(inflammationStateText(inflammationLightOfItem(item)), '偏高');
    });

    test('low → green/正常（非炎症升高口径）', () {
      final item = crpRow(value: 2.0, text: '2', flag: 'low');
      expect(inflammationLightOfItem(item), 'green');
      expect(inflammationStateText(inflammationLightOfItem(item)), '正常');
    });

    test('有数值且 flag 缺失/为空/未知 → green', () {
      expect(
        inflammationLightOfItem(crpRow(value: 3.1, text: '3.1')),
        'green',
      );
      expect(
        inflammationLightOfItem(crpRow(value: 3.1, text: '3.1', flag: '')),
        'green',
      );
      expect(
        inflammationLightOfItem(
          crpRow(value: 3.1, text: '3.1', flag: 'normal'),
        ),
        'green',
      );
    });

    test('item 缺失 → gray/未测', () {
      expect(inflammationLightOfItem(null), 'gray');
      expect(inflammationStateText(inflammationLightOfItem(null)), '未测');
    });

    test('item 存在但无数值 → gray/未测（即使 flag 写着 high）', () {
      final empty = crpRow(value: null, text: '', flag: null);
      expect(inflammationLightOfItem(empty), 'gray');
      expect(inflammationStateText(inflammationLightOfItem(empty)), '未测');
      expect(inflammationLightOfItem(<String, dynamic>{}), 'gray');
      final flagOnly = crpRow(value: null, text: '', flag: 'high');
      expect(inflammationLightOfItem(flagOnly), 'gray');
      expect(inflammationStateText(inflammationLightOfItem(flagOnly)), '未测');
    });

    test('运算符/定性原文没有数值口径 → gray/未测', () {
      final operatorRow =
          crpRow(value: null, text: '>5', flag: null, operator: '>');
      expect(LabValue.ofRow(operatorRow).canCompare, isFalse);
      expect(inflammationLightOfItem(operatorRow), 'gray');
      expect(
        inflammationStateText(inflammationLightOfItem(operatorRow)),
        '未测',
      );

      final qualitativeRow =
          crpRow(value: null, text: '阴性', flag: null, qualitative: 1);
      expect(inflammationLightOfItem(qualitativeRow), 'gray');
      expect(
        inflammationStateText(inflammationLightOfItem(qualitativeRow)),
        '未测',
      );

      // 原文自带运算符/定性，即使语义列缺失也按原文识别。
      expect(inflammationLightOfItem(crpRow(value: null, text: '>5')), 'gray');
      expect(inflammationLightOfItem(crpRow(value: null, text: '阴性')), 'gray');
    });

    test('0 是有效数值 → green，不当作缺失', () {
      final item = crpRow(value: 0, text: '0', flag: null);
      expect(inflammationLightOfItem(item), 'green');
      expect(inflammationStateText(inflammationLightOfItem(item)), '正常');
    });

    test('NaN / Infinity 不是有效数值 → gray', () {
      expect(
        inflammationLightOfItem(crpRow(value: double.nan, text: null)),
        'gray',
      );
      expect(
        inflammationLightOfItem(crpRow(value: double.infinity, text: null)),
        'gray',
      );
    });

    test('仅旧 value 列（无原文/定性列）的正常值 → green', () {
      final legacy = {'nameNorm': '血沉', 'value': 10.0, 'flag': null};
      expect(inflammationLightOfItem(legacy), 'green');
      expect(inflammationLightOfItem({'nameNorm': '血沉', 'value': 10.0}), 'green');
    });

    test('纯数值原文（value 列为空）也判定为有数值 → green', () {
      final item = crpRow(value: null, text: '3.1', flag: null);
      expect(inflammationLightOfItem(item), 'green');
    });

    test('数值与定性标记冲突的异常行不冒充数值 → gray', () {
      final inconsistent =
          crpRow(value: 3.1, text: '3.1', flag: null, qualitative: 1);
      expect(inflammationLightOfItem(inconsistent), 'gray');
    });
  });

  group('latestLabItem', () {
    test('按日期取最新匹配项', () {
      final labs = [
        {
          'date': '2026-09-01',
          'items': [
            {'nameNorm': '超敏C反应蛋白', 'value': 8.0, 'flag': 'high'},
          ],
        },
        {
          'date': '2026-08-01',
          'items': [
            {'nameNorm': '超敏C反应蛋白', 'value': 2.0, 'flag': null},
          ],
        },
      ];
      final latest = latestLabItem(labs, '超敏C反应蛋白');
      expect(latest!['value'], 8.0);
      expect(latest['flag'], 'high');
    });

    test('无匹配返回 null', () {
      expect(latestLabItem([], '血沉'), isNull);
    });
  });

  group('latestLabItemWithDate', () {
    test('按日期取最新 item，并返回同一条所在报告的日期（输入乱序也一致）', () {
      final labs = [
        {
          'date': '2026-12-01',
          'items': [
            {'nameNorm': '超敏C反应蛋白', 'value': 5.2, 'flag': 'high'},
          ],
        },
        {
          'date': '2026-12-20',
          'items': [
            {'name_norm': '超敏C反应蛋白', 'value': 3.1, 'flag': null},
          ],
        },
      ];
      final latest = latestLabItemWithDate(labs, '超敏C反应蛋白')!;
      expect(latest.date, '2026-12-20');
      expect(latest.item['value'], 3.1);
      expect(latest.item['flag'], isNull);
      expect(latestLabItemWithDate(labs, '血沉'), isNull);
    });
  });

  group('daysUntilInjection', () {
    final now = DateTime(2026, 9, 20);
    test('未来 3 天', () {
      expect(daysUntilInjection('2026-09-23', now: now), 3);
    });
    test('今天', () {
      expect(daysUntilInjection('2026-09-20', now: now), 0);
    });
    test('过期', () {
      expect(daysUntilInjection('2026-09-18', now: now), -2);
    });
    test('空/非法 → null', () {
      expect(daysUntilInjection(null), isNull);
      expect(daysUntilInjection(''), isNull);
      expect(daysUntilInjection('not-a-date'), isNull);
    });
  });

  group('extractLimberg', () {
    test('score 字段', () {
      expect(extractLimberg('Limberg II', null), 'II');
      expect(extractLimberg('Limberg: 3', null), '3');
    });
    test('findings 字段', () {
      expect(extractLimberg(null, '腹部超声：Limberg III 级'), 'III');
    });
    test('无匹配 → null', () {
      expect(extractLimberg('正常', '肠壁增厚'), isNull);
      expect(extractLimberg(null, null), isNull);
    });
  });

  group('extractSesCd', () {
    test('score / findings', () {
      expect(extractSesCd('SES-CD 12', null), '12');
      expect(extractSesCd(null, 'SES-CD：6.5 分'), '6.5');
      expect(extractSesCd('SESCD 3', null), isNull); // 必须有连字符
    });
    test('无匹配 → null', () {
      expect(extractSesCd('Mayo 2', null), isNull);
    });
  });
}
