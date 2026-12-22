import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/lab/lab_dictionary.dart';
import 'package:ibd_mobile/core/lab/lab_reference.dart';
import 'package:ibd_mobile/core/lab/lab_panels.dart';
import 'package:ibd_mobile/features/analysis/trend_page.dart';

/// V13-07 指标字典验收：行数、唯一性、与套餐/趋势同源、缺项即失败。
void main() {
  group('字典规模', () {
    test('核心 14 + 可选 26 = 40 行', () {
      expect(kCoreLabMetrics.length, 14);
      expect(kOptionalLabMetrics.length, 26);
      expect(kLabDictionary.length, 40);
    });

    test('编码清单与字典逐项对齐，缺项即失败', () {
      expect(kCoreMetricCodes.length, 14);
      expect(kOptionalMetricCodes.length, 26);
      expect(labDictionaryInvariantError(), isNull);
      for (final code in kLabDictionary.map((m) => m.code)) {
        expect(labMetricByCode(code)?.code, code);
      }
    });

    test('编码与规范名均唯一', () {
      final codes = kLabDictionary.map((m) => m.code).toSet();
      final names = kLabDictionary.map((m) => m.name).toSet();
      expect(codes.length, kLabDictionary.length);
      expect(names.length, kLabDictionary.length);
    });
  });

  group('与套餐/趋势同源', () {
    test('套餐内每项都能在字典或套餐附加项中查到', () {
      final allowed = <String>{
        ...kLabDictionary.map((m) => m.name),
        ...kLabPanelExtraNames,
      };
      for (final panel in kLabPanels) {
        for (final item in panel.items) {
          expect(
            allowed.contains(item.nameNorm),
            isTrue,
            reason: '${panel.title} 的 ${item.nameNorm} 不在字典内',
          );
        }
      }
    });

    test('趋势下拉只含字典核心项，无字典外指标', () {
      expect(TrendPage.metrics.length, 14);
      for (final name in TrendPage.metrics) {
        final metric = labMetricByName(name);
        expect(metric, isNotNull, reason: '趋势指标 $name 不在字典内');
        expect(metric!.tier, LabMetricTier.core);
      }
    });

    test('核心 14 项即趋势下拉，顺序一致', () {
      expect(TrendPage.metrics, kCoreMetricNames);
      expect(TrendPage.metrics, contains(kFcpMetricName));
    });

    test('全部勾选 26 项可选指标 → 录入面板得到 26 行且无重名', () {
      final rows = labItemSpecsForMetrics(kOptionalLabMetrics);
      expect(rows.length, 26);
      expect(rows.map((e) => e.nameNorm).toSet().length, 26);
      // 单位与字典一致，参考范围同源
      for (var i = 0; i < rows.length; i++) {
        expect(rows[i].unit, kOptionalLabMetrics[i].unit);
        expect(rows[i].refMin, kOptionalLabMetrics[i].refMin);
        expect(rows[i].refMax, kOptionalLabMetrics[i].refMax);
      }
    });
  });

  group('匹配规则', () {
    test('别名精确命中', () {
      expect(resolveLabMetric('hs-CRP')?.code, 'CRP');
      expect(resolveLabMetric('ESR')?.code, 'ESR');
      expect(resolveLabMetric('eGFR')?.code, 'eGFR');
    });

    test('冲突名不误命中（磷/碱性磷酸酶、钙/钙卫蛋白、肌酐/肌酸激酶）', () {
      expect(resolveLabMetric('碱性磷酸酶')?.code, 'ALP');
      expect(resolveLabMetric('粪便钙卫蛋白')?.code, 'FCP');
      expect(resolveLabMetric('肌酸激酶')?.code, 'CK');
      expect(resolveLabMetric('肌酐')?.code, 'CR');
    });

    test('多候选返回 null，交由待核对', () {
      expect(resolveLabMetric('胆红素'), isNull);
      expect(labMetricCandidates('胆红素').length, greaterThan(1));
    });

    test('未登记名字返回 null，不臆造字典项', () {
      expect(resolveLabMetric('不存在指标'), isNull);
      expect(labMetricCandidates('不存在指标'), isEmpty);
    });
  });

  group('参考范围与标记', () {
    test('FCP 沿用报告上限示例与分层说明', () {
      final fcp = labMetricByCode('FCP')!;
      expect(fcp.refMax, 200);
      expect(fcp.referenceNote, isNotNull);
      expect(fcp.flagOf(60), isNull);
      expect(fcp.flagOf(201), 'high');
    });

    test('未内置范围的项标 pdf 来源且不臆造区间', () {
      for (final code in ['IBIL', 'TP', 'GLB', 'AGR', 'P', 'MG', 'TG']) {
        final m = labMetricByCode(code)!;
        expect(m.refSource, 'pdf', reason: code);
        expect(m.refMin, isNull, reason: code);
        expect(m.refMax, isNull, reason: code);
        expect(m.displayRef, '', reason: code);
      }
    });

    test('派生指标标注 derived', () {
      expect(labMetricByCode('eGFR')!.derived, isTrue);
      expect(labMetricByCode('TSAT')!.derived, isTrue);
    });
  });
}
