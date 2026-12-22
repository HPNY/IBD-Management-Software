import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/nutrition_facts.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';

void main() {
  group('BMI 派生（V13-33）', () {
    test('70kg / 1.75m 算出 22.9，且口径是派生值', () {
      final bmi = bmiFrom(weightKg: 70, heightCm: 175);
      expect(bmi, isNotNull);
      expect(bmi!, closeTo(22.857, 0.001));
      expect(bmiDisplay(bmi), '22.9（派生）');
    });

    test('缺身高或体重不估算，返回 null', () {
      expect(bmiFrom(weightKg: 70, heightCm: null), isNull);
      expect(bmiFrom(weightKg: null, heightCm: 175), isNull);
      expect(bmiFrom(weightKg: 70, heightCm: 0), isNull);
      expect(bmiDisplay(null), bmiLabel(null));
    });

    test('读取时优先现算，落库 bmi 列只作旧数据兜底', () {
      final computed = bmiOfRow({
        'weight_kg': 70,
        'height_cm': 175,
        'bmi': 30.0, // 旧数据里可能存过错值
      });
      expect(computed, closeTo(22.857, 0.001));

      final fallback = bmiOfRow({'weight_kg': 70, 'bmi': 24.0});
      expect(fallback, 24.0);
    });

    test('体重与身高标签：未记录时不写 0', () {
      expect(weightLabel(null), '未记录');
      expect(weightLabel(58), '58 kg');
      expect(heightLabel(null), '未记录');
      expect(heightLabel(175), '175 cm');
    });
  });

  group('特殊饮食起止', () {
    test('三种区间文案', () {
      expect(
        dietPeriodLabel(
          specialDiet: '低渣饮食',
          dietStart: '2026-10-01',
          dietEnd: '2026-11-01',
        ),
        '低渣饮食（2026-10-01 → 2026-11-01）',
      );
      expect(
        dietPeriodLabel(specialDiet: '低渣饮食', dietStart: '2026-10-01'),
        '低渣饮食（2026-10-01 起，至今）',
      );
      expect(dietPeriodLabel(specialDiet: '低渣饮食'), '低渣饮食');
      expect(dietPeriodLabel(), '');
    });
  });

  group('录入校验', () {
    test('日期必填，量程越界拒绝', () {
      expect(nutritionDraftIssue(date: ''), '请选择日期');
      expect(nutritionDraftIssue(date: '2026-12-21', weightKg: 0.5),
          contains('体重'));
      expect(nutritionDraftIssue(date: '2026-12-21', weightKg: 401),
          contains('400'));
      expect(nutritionDraftIssue(date: '2026-12-21', heightCm: 49),
          contains('身高'));
      expect(nutritionDraftIssue(date: '2026-12-21', heightCm: 251),
          contains('250'));
    });

    test('结束早于开始拒绝；其余放行', () {
      expect(
        nutritionDraftIssue(
          date: '2026-12-21',
          dietStart: '2026-12-01',
          dietEnd: '2026-11-01',
        ),
        '特殊饮食的结束日期不能早于开始日期',
      );
      expect(
        nutritionDraftIssue(
          date: '2026-12-21',
          weightKg: 58,
          heightCm: 175,
          dietStart: '2026-10-01',
          dietEnd: '2026-12-01',
        ),
        isNull,
      );
      expect(nutritionDraftIssue(date: '2026-12-21'), isNull);
    });
  });

  group('事实摘要', () {
    test('一行含日期、体重、身高、BMI（派生）与饮食区间', () {
      final line = nutritionFactLine({
        'record_date': '2026-12-21',
        'weight_kg': 58,
        'height_cm': 175,
        'special_diet': '低渣饮食',
        'diet_start': '2026-12-01',
        'diet_end': '2026-12-21',
      });
      expect(line, contains('2026-12-21'));
      expect(line, contains('体重 58 kg'));
      expect(line, contains('身高 175 cm'));
      expect(line, contains('BMI 18.9（派生）'));
      expect(line, contains('低渣饮食（2026-12-01 → 2026-12-21）'));
    });

    test('缺身高时摘要写「未记录（缺身高）」，不臆造数值', () {
      final line =
          nutritionFactLine({'record_date': '2026-12-21', 'weight_kg': 58});
      expect(line, contains('身高 未记录'));
      expect(line, contains('BMI ${bmiLabel(null)}'));
    });
  });
}
