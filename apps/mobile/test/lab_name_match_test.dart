import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/lab/lab_dictionary.dart';
import 'package:ibd_mobile/core/lab/lab_name_match.dart';

void main() {
  group('V13-25 规则参数（可配置，非硬编码）', () {
    test('拉丁别名必须整词：CR 不命中 CRP、CA 不命中 CA125', () {
      const rules = MetricNameRuleSet.standard;
      expect(rules.matchLength('CRP 8.2', 'CR'), 0);
      expect(rules.matchLength('CR 8.2', 'CR'), 2);
      expect(rules.matchLength('CA125', 'CA'), 0);
      expect(rules.matchLength('血钙 CA 2.3', 'CA'), 2);
      expect(rules.matchLength('PLT 300', 'P'), 0);
    });

    test('关闭边界开关后同一文本会多命中（证明规则是参数而非硬编码）', () {
      const loose = MetricNameRuleSet(requireLatinBoundary: false);
      expect(loose.matchLength('CRP 8.2', 'CR'), 2);
      expect(MetricNameRuleSet.standard.matchLength('CRP 8.2', 'CR'), 0);
    });

    test('中文单字允许包含匹配，排除清单决定是否淘汰', () {
      const rules = MetricNameRuleSet.standard;
      expect(rules.matchLength('血清磷 1.2', '磷'), 1);
      expect(
        rules.excludedBy(
          conflicts: const ['碱性磷酸酶'],
          text: '碱性磷酸酶',
          ownTerms: const ['磷', 'P'],
        ),
        isTrue,
      );
      expect(
        rules.excludedBy(
          conflicts: const ['碱性磷酸酶'],
          text: '血清磷',
          ownTerms: const ['磷', 'P'],
        ),
        isFalse,
      );
    });

    test('排除词被自己的名字包含时不淘汰自己（前白蛋白含白蛋白）', () {
      const rules = MetricNameRuleSet.standard;
      expect(
        rules.excludedBy(
          conflicts: const ['白蛋白', '总蛋白'],
          text: '前白蛋白',
          ownTerms: const ['前白蛋白', 'PA'],
        ),
        isFalse,
      );
    });

    test('多候选取最长，长度并列全部返回', () {
      const rules = MetricNameRuleSet.standard;
      expect(rules.selectLongest([3, 9, 3]), [9]);
      expect(rules.selectLongest([3, 3]), [3, 3]);
      expect(rules.selectLongest(const <int>[]), isEmpty);
    });

    test('最小中文词长可配置：调高后「胆红素」不再命中任何指标', () {
      const strict = MetricNameRuleSet(minCjkTermLength: 4);
      expect(labMetricCandidates('胆红素', rules: strict), isEmpty);
      expect(labMetricCandidates('胆红素', rules: strict), isEmpty);
      expect(labMetricCandidates('胆红素').length, greaterThan(1));
    });
  });

  group('V13-25 冲突样本（PRD §2.1.7 规则 2）', () {
    test('碱性磷酸酶命中 ALP，不命中磷', () {
      expect(resolveLabMetric('碱性磷酸酶')?.code, 'ALP');
      expect(resolveLabMetric('碱性磷酸酶')?.code, isNot('P'));
    });

    test('钙卫蛋白命中 FCP，不命中钙', () {
      expect(resolveLabMetric('钙卫蛋白')?.code, 'FCP');
      expect(resolveLabMetric('粪便钙卫蛋白')?.code, 'FCP');
      expect(resolveLabMetric('钙卫蛋白')?.code, isNot('CA'));
    });

    test('肌酸激酶命中 CK，不命中肌酐', () {
      expect(resolveLabMetric('肌酸激酶')?.code, 'CK');
      expect(resolveLabMetric('肌酸激酶')?.code, isNot('CR'));
    });

    test('白蛋白/球蛋白比值命中白球比，不命中白蛋白', () {
      final m = resolveLabMetric('白蛋白/球蛋白比值');
      expect(m?.code, 'AGR');
      expect(m?.code, isNot('ALB'));
    });

    test('前白蛋白命中 PA，不命中白蛋白', () {
      expect(resolveLabMetric('前白蛋白')?.code, 'PA');
      expect(resolveLabMetric('前白蛋白')?.code, isNot('ALB'));
    });

    test('总胆红素命中 TBIL，不命中直接/间接胆红素', () {
      expect(resolveLabMetric('总胆红素')?.code, 'TBIL');
      expect(resolveLabMetric('直接胆红素')?.code, 'DBIL');
      expect(resolveLabMetric('间接胆红素')?.code, 'IBIL');
    });

    test('γ-谷氨酰转肽酶命中 GGT，不命中谷丙/谷草', () {
      expect(resolveLabMetric('γ-谷氨酰转肽酶')?.code, 'GGT');
      expect(resolveLabMetric('谷丙转氨酶')?.code, 'ALT');
      expect(resolveLabMetric('谷草转氨酶')?.code, 'AST');
    });

    test('糖化血红蛋白不误命中血红蛋白', () {
      expect(resolveLabMetric('糖化血红蛋白'), isNull);
    });
  });

  group('V13-25 回归：原有命中不下降', () {
    test('字典 40 项按规范名全部命中自身', () {
      for (final spec in kLabDictionary) {
        final hit = resolveLabMetric(spec.name);
        expect(hit?.code, spec.code, reason: '规范名 ${spec.name} 未命中自身');
      }
    });

    test('常见写法仍命中同一指标', () {
      const expected = <String, String>{
        'hs-CRP': 'CRP',
        '超敏C反应蛋白': 'CRP',
        '血沉': 'ESR',
        'ESR': 'ESR',
        '血红蛋白': 'Hb',
        '白细胞计数': 'WBC',
        '血小板计数': 'PLT',
        '白蛋白': 'ALB',
        '血肌酐': 'CR',
        '肌酐': 'CR',
        '血磷': 'P',
        '血钙': 'CA',
        '血清铁蛋白': 'FER',
        '总蛋白': 'TP',
        '球蛋白': 'GLB',
        '白球比': 'AGR',
        'eGFR': 'eGFR',
        'TSAT': 'TSAT',
      };
      expected.forEach((raw, code) {
        expect(resolveLabMetric(raw)?.code, code, reason: raw);
      });
    });

    test('多候选仍交待核对，不猜', () {
      expect(labMetricCandidates('胆红素').length, greaterThan(1));
      expect(resolveLabMetric('不存在指标'), isNull);
      expect(labMetricCandidates('不存在指标'), isEmpty);
      expect(resolveLabMetric(''), isNull);
    });
  });
}
