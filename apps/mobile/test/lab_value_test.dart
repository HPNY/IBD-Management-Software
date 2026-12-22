import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/lab/lab_panels.dart';
import 'package:ibd_mobile/core/lab/lab_value.dart';

/// V13-10：值语义（运算符 / 定性原文）。
///
/// 口径：带运算符的值只记原文与运算符，**不做数值比较**；
/// 定性原文不参与数值排序与趋势。
void main() {
  group('LabValue.parse', () {
    test('`>1800` 识别为运算符 + 数值，但不可数值比较', () {
      final v = LabValue.parse('>1800');
      expect(v.operator, LabValueOperator.gt);
      expect(v.value, 1800);
      expect(v.raw, '>1800');
      expect(v.qualitative, isFalse);
      expect(v.canCompare, isFalse, reason: '带运算符的值不得参与数值比较');
      expect(v.displayText, '>1800');
      expect(v.toStorage()['value'], isNull, reason: '带运算符时 value 落 NULL');
      expect(v.toStorage()['valueText'], '>1800');
      expect(v.toStorage()['valueOperator'], '>');
    });

    test('`<0.5` 与全角符号同样识别', () {
      expect(LabValue.parse('<0.5').operator, LabValueOperator.lt);
      expect(LabValue.parse('＜0.5').operator, LabValueOperator.lt);
      expect(LabValue.parse('＞90').operator, LabValueOperator.gt);
    });

    test('`>=7` 保留原文，运算符归一为 >', () {
      final v = LabValue.parse('>=7');
      expect(v.operator, LabValueOperator.gt);
      expect(v.raw, '>=7', reason: '原文逐字保留');
      expect(v.canCompare, isFalse);
    });

    test('定性原文：无数值、不参与比较', () {
      final v = LabValue.parse('阴性');
      expect(v.value, isNull);
      expect(v.qualitative, isTrue);
      expect(v.canCompare, isFalse);
      expect(v.displayText, '阴性');
      expect(v.toStorage()['valueQualitative'], 1);
    });

    test('纯数值可比较，整数展示不带 .0', () {
      final v = LabValue.parse('2.5');
      expect(v.value, 2.5);
      expect(v.canCompare, isTrue);
      expect(v.qualitative, isFalse);
      expect(LabValue.parse('1800').toStorage()['value'], 1800);
      expect(formatLabNumber(2.0), '2');
      expect(formatLabNumber(2.5), '2.5');
    });

    test('空输入为空值，不算定性', () {
      final v = LabValue.parse('  ');
      expect(v.isEmpty, isTrue);
      expect(v.canCompare, isFalse);
      expect(v.qualitative, isFalse);
    });

    test('无法解析的文本按定性原文保留，不猜测', () {
      final v = LabValue.parse('阴性（-）');
      expect(v.value, isNull);
      expect(v.qualitative, isTrue);
      expect(v.raw, '阴性（-）');
    });
  });

  group('labNumericFlag', () {
    test('null 不产生 high/low', () {
      expect(labNumericFlag(null, refMin: 4, refMax: 10), isNull);
    });

    test('纯数值按参考范围判定', () {
      expect(labNumericFlag(12, refMin: 4, refMax: 10), 'high');
      expect(labNumericFlag(2, refMin: 4, refMax: 10), 'low');
      expect(labNumericFlag(6, refMin: 4, refMax: 10), isNull);
    });
  });

  group('LabItemSpec 值语义判定', () {
    const crp = LabItemSpec(nameNorm: '超敏C反应蛋白', unit: 'mg/L', refMax: 5.0);

    test('带运算符的值不出现「高于参考上限」', () {
      expect(crp.flagOfText('>1800'), isNull);
      expect(crp.flagOfText('<0.5'), isNull);
      expect(crp.flagOfValue(LabValue.parse('>1800')), isNull);
    });

    test('定性原文不出现「偏高/偏低」', () {
      expect(crp.flagOfText('阴性'), isNull);
    });

    test('纯数值仍按参考范围判定', () {
      expect(crp.flagOfText('6.0'), 'high');
      expect(crp.flagOfText('2.0'), isNull);
    });
  });

  group('LabValue 存取往返', () {
    test('旧行只有数值列时按数值还原', () {
      final v = LabValue.fromStorage(value: 3);
      expect(v.canCompare, isTrue);
      expect(v.value, 3);
      expect(v.raw, '3');
      expect(v.qualitative, isFalse);
    });

    test('snake_case 行还原运算符与定性', () {
      final op = LabValue.ofRow({
        'value': null,
        'value_text': '>1800',
        'value_operator': '>',
        'value_qualitative': 0,
      });
      expect(op.operator, LabValueOperator.gt);
      expect(op.canCompare, isFalse);
      expect(
          labValueDisplay({
            'value': null,
            'value_text': '>1800',
          }),
          '>1800');

      final qual = LabValue.ofRow({
        'value': null,
        'value_text': '阴性',
        'value_qualitative': 1,
      });
      expect(qual.qualitative, isTrue);
      expect(labRowComparable({'value': null, 'value_text': '阴性'}), isFalse);
    });

    test('旧备份无值语义列时按数值兜底', () {
      final v = LabValue.ofRow({'value': 5.2});
      expect(v.canCompare, isTrue);
      expect(labValueDisplay({'value': 5.2}), '5.2');
    });
  });
}
