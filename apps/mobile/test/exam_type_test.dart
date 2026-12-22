import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/exam/exam_type.dart';

void main() {
  group('V13-14 六值枚举', () {
    test('六值 code/label 唯一且顺序固定', () {
      expect(kExamTypes.length, 6);
      expect(kExamTypes.map((t) => t.code).toSet().length, 6);
      expect(kExamTypes.map((t) => t.label).toSet().length, 6);
      expect(
        kExamTypes.map((t) => t.label).toList(),
        ['肠镜', 'MRI小肠造影', 'CTE', '病理', '超声彩超', '其他'],
      );
    });

    test('兼容映射：六值原名与同义词', () {
      expect(examTypeFromText('肠镜'), ExamType.colonoscopy);
      expect(examTypeFromText('结肠镜检查'), ExamType.colonoscopy);
      expect(examTypeFromText('胃肠镜'), ExamType.colonoscopy);
      expect(examTypeFromText('colonoscopy'), ExamType.colonoscopy);
      expect(examTypeFromText('MRI小肠造影'), ExamType.mriEnterography);
      expect(examTypeFromText('MR 小肠造影'), ExamType.mriEnterography);
      expect(examTypeFromText('小肠造影'), ExamType.mriEnterography);
      expect(examTypeFromText('CTE'), ExamType.cte);
      expect(examTypeFromText('CT小肠造影'), ExamType.cte);
      expect(examTypeFromText('病理'), ExamType.pathology);
      expect(examTypeFromText('活检病理'), ExamType.pathology);
      expect(examTypeFromText('腹部超声'), ExamType.ultrasound);
      expect(examTypeFromText('彩超'), ExamType.ultrasound);
      expect(examTypeFromText('超声彩超'), ExamType.ultrasound);
    });

    test('旧值归入其他，不产生未知类型', () {
      expect(examTypeFromText('CT'), ExamType.other);
      expect(examTypeFromText('X光'), ExamType.other);
      expect(examTypeFromText('胶囊内镜'), ExamType.other);
      expect(examTypeFromText('平扫MRI'), ExamType.other);
      expect(examTypeFromText(''), ExamType.other);
      expect(examTypeFromText(null), ExamType.other);
      expect(examTypeFromText('说不清'), ExamType.other);
    });

    test('编码反查与判定', () {
      expect(examTypeLabelFromCode('cte'), 'CTE');
      expect(examTypeLabelFromCode('mri_enterography'), 'MRI小肠造影');
      expect(examTypeLabelFromCode(''), isNull);
      expect(examTypeLabelFromCode(null), isNull);
      expect(examTypeLabelFromCode('unknown_code'), isNull);
      expect(isKnownExamTypeCode('ultrasound'), isTrue);
      expect(isKnownExamTypeCode('ultrasound_x'), isFalse);
      expect(examTypeCodeFromText('肠镜'), 'colonoscopy');
    });

    test('数据库行回落：type_code 优先，缺失时按原文映射', () {
      expect(
        examTypeCodeOfRow({'type_code': 'pathology', 'type': '肠镜'}),
        'pathology',
      );
      expect(examTypeCodeOfRow({'type': 'CT'}), 'other');
      expect(examTypeCodeOfRow({'type_code': '', 'type': '肠镜'}), 'colonoscopy');
      expect(examTypeCodeOfRow({'type_code': 'bogus', 'type': '彩超'}),
          'ultrasound');
      expect(examTypeLabelOfRow({'type': 'X光'}), '其他');
    });

    test('原值留档：标题保留报告原名并标注归类', () {
      expect(examTypeRawOfRow({'type': 'CT小肠造影'}), 'CT小肠造影');
      expect(examTypeDisplayOfRow({'type': 'CT小肠造影'}), 'CT小肠造影（CTE）');
      expect(examTypeDisplayOfRow({'type': '肠镜'}), '肠镜');
      expect(examTypeDisplayOfRow({'type': ''}), '其他');
    });

    test('统计按六值分组，无未知分组', () {
      final counts = countByExamType([
        {'type': '肠镜'},
        {'type': 'CT'},
        {'type': 'X光'},
        {'type_code': 'cte', 'type': 'CT小肠造影'},
      ]);
      expect(counts.length, 6);
      expect(counts[ExamType.colonoscopy], 1);
      expect(counts[ExamType.cte], 1);
      expect(counts[ExamType.other], 2);
      expect(counts.values.reduce((a, b) => a + b), 4);
    });
  });
}
