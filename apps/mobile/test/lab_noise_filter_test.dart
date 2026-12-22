import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/lab/lab_noise_filter.dart';

Map<String, dynamic> item({
  required String name,
  Object? value,
  String? valueText,
  String unit = '',
  double? refMin,
  double? refMax,
}) =>
    {
      'nameNorm': name,
      'value': value,
      'valueText': valueText,
      'unit': unit,
      'refMin': refMin,
      'refMax': refMax,
    };

void main() {
  group('病案号等非检验数值过滤', () {
    test('8 位病案号（13070186）被过滤，同批正常指标不受影响', () {
      final input = [
        item(name: '病案号', valueText: '13070186'),
        item(name: '超敏C反应蛋白', value: 3.1, unit: 'mg/L', refMax: 5.0),
        item(name: '血沉', value: 12, unit: 'mm/h', refMax: 15),
      ];
      final out = applyLabNoiseFilter(input);
      expect(out.kept.length, 2);
      expect(out.kept.map((e) => e['nameNorm']), ['超敏C反应蛋白', '血沉']);
      expect(out.report.count, 1);
      expect(out.report.byCode[LabNoiseRuleCode.longNumeric], 1);
      expect(out.report.summary, contains('已过滤 1 条非检验数值'));
    });

    test('长数字只要带单位或带参考范围就不算流水号', () {
      final input = [
        item(name: '24 小时尿蛋白', valueText: '12345678', unit: 'mg/24h'),
        item(name: '某指标', valueText: '12345678', refMax: 20000000),
      ];
      final out = applyLabNoiseFilter(input);
      expect(out.kept.length, 2);
      expect(out.report.isEmpty, isTrue);
    });

    test('配置病案号后，值等于病案号的项即使带单位也过滤', () {
      const filter = LabNoiseFilter(patientId: '13070186');
      final out = applyLabNoiseFilter(
        [item(name: '病案号', valueText: '13070186', unit: '位')],
        filter: filter,
      );
      expect(out.kept, isEmpty);
      expect(out.report.byCode[LabNoiseRuleCode.patientId], 1);
      expect(out.report.logLines.first, contains('病案号'));
    });

    test('未配置病案号时不误伤短数字', () {
      final out = applyLabNoiseFilter([item(name: '白细胞计数', value: 6.2)]);
      expect(out.kept.length, 1);
      expect(out.report.isEmpty, isTrue);
    });

    test('样本号 / 床号 / 页码 / 序号 / 日期各自命中', () {
      final out = applyLabNoiseFilter([
        item(name: '样本号', valueText: '20240305G1'),
        item(name: '床号', valueText: '3床'),
        item(name: '页码', valueText: '第2页'),
        item(name: '序号', valueText: '3'),
        item(name: '报告日期', valueText: '2024-03-05'),
      ]);
      expect(out.kept, isEmpty);
      expect(out.report.count, 5);
      expect(out.report.byCode[LabNoiseRuleCode.sampleNo], 1);
      expect(out.report.byCode[LabNoiseRuleCode.bedNo], 1);
      expect(out.report.byCode[LabNoiseRuleCode.pageNo], 1);
      expect(out.report.byCode[LabNoiseRuleCode.serialNo], 1);
      expect(out.report.byCode[LabNoiseRuleCode.dateLike], 1);
    });

    test('日期规则不误伤正常数值（数值不像日期）', () {
      final out = applyLabNoiseFilter([
        item(name: '血红蛋白', value: 130, unit: 'g/L', refMin: 130, refMax: 175),
      ]);
      expect(out.kept.length, 1);
    });

    test('规则可配置：最小位数调大后 8 位数字不再过滤', () {
      const strict = LabNoiseFilter(minLongDigits: 10);
      final out = applyLabNoiseFilter(
        [item(name: '病案号', valueText: '13070186')],
        filter: strict,
      );
      expect(out.kept.length, 1);
    });

    test('规则可配置：空规则集不过滤任何项', () {
      const off = LabNoiseFilter(rules: []);
      final out = applyLabNoiseFilter(
        [item(name: '病案号', valueText: '13070186')],
        filter: off,
      );
      expect(out.kept.length, 1);
    });

    test('报告日志逐条可读，且保留原有顺序', () {
      final out = applyLabNoiseFilter([
        item(name: '超敏C反应蛋白', value: 3.1),
        item(name: '病案号', valueText: '13070186'),
        item(name: '血沉', value: 12),
      ]);
      expect(out.kept.map((e) => e['nameNorm']), ['超敏C反应蛋白', '血沉']);
      expect(out.report.logLines, hasLength(1));
      expect(out.report.logLines.first, contains('13070186'));
      expect(labNoiseLogLine(out.report), contains('长数字流水号 ×1'));
      expect(labNoiseLogLine(LabNoiseReport.empty), '未过滤非检验数值');
    });

    test('空输入返回空保留与空报告', () {
      final out = applyLabNoiseFilter(const []);
      expect(out.kept, isEmpty);
      expect(out.report.isEmpty, isTrue);
      expect(out.report.count, 0);
    });
  });
}
