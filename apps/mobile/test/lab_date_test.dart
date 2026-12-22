import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/lab/lab_date.dart';

void main() {
  group('第 1 层：样本号里的 8 位日期', () {
    test('带「样本号」标签', () {
      final hit = extractLabDate(
        text: '样本号：20240305G1234\n超敏C反应蛋白 3.1 mg/L',
      );
      expect(hit, isNotNull);
      expect(hit!.iso, '2024-03-05');
      expect(hit.source, LabDateSource.sample);
    });

    test('没有标签、只出现在正文里', () {
      final hit = extractLabDate(text: '血常规 20240308G1 白细胞 6.1');
      expect(hit?.iso, '2024-03-08');
      expect(hit?.source, LabDateSource.sample);
    });

    test('小写 g 也认', () {
      final hit = extractLabDate(text: '标本号 20240310g9');
      expect(hit?.iso, '2024-03-10');
      expect(hit?.source, LabDateSource.sample);
    });
  });

  group('第 2 层：采集日期', () {
    test('短横线 + 中文冒号', () {
      final hit = extractLabDate(text: '采集日期：2024-03-06');
      expect(hit?.iso, '2024-03-06');
      expect(hit?.source, LabDateSource.collected);
    });

    test('斜杠 + 带时分（只取日期）', () {
      final hit = extractLabDate(text: '采集日期 2024/3/7 09:10');
      expect(hit?.iso, '2024-03-07');
      expect(hit?.source, LabDateSource.collected);
    });

    test('年月日写法 + 半角冒号', () {
      final hit = extractLabDate(text: '采集日期:2024年3月8日');
      expect(hit?.iso, '2024-03-08');
      expect(hit?.source, LabDateSource.collected);
    });
  });

  group('第 3 层：报告时间', () {
    test('带时分，只取日期', () {
      final hit = extractLabDate(text: '报告时间：2024-3-9 10:20');
      expect(hit?.iso, '2024-03-09');
      expect(hit?.source, LabDateSource.reported);
    });

    test('斜杠 + 补零', () {
      final hit = extractLabDate(text: '报告时间 2024/03/11');
      expect(hit?.iso, '2024-03-11');
      expect(hit?.source, LabDateSource.reported);
    });

    test('年月日 + 时分', () {
      final hit = extractLabDate(text: '报告时间:2024年3月12日 14:00');
      expect(hit?.iso, '2024-03-12');
      expect(hit?.source, LabDateSource.reported);
    });
  });

  group('第 4 层：文件名兜底', () {
    test('点号分隔', () {
      final hit = extractLabDate(fileName: '血常规_2024.03.05.pdf');
      expect(hit?.iso, '2024-03-05');
      expect(hit?.source, LabDateSource.filename);
    });

    test('短横线分隔', () {
      final hit = extractLabDate(fileName: '2024-3-6-生化全套.pdf');
      expect(hit?.iso, '2024-03-06');
      expect(hit?.source, LabDateSource.filename);
    });

    test('中文年月日', () {
      final hit = extractLabDate(fileName: '检验2024年3月7日.pdf');
      expect(hit?.iso, '2024-03-07');
      expect(hit?.source, LabDateSource.filename);
    });
  });

  group('优先级：命中即止', () {
    test('样本号 > 采集日期', () {
      final hit = extractLabDate(
        text: '样本号：20240305G1 采集日期：2024-03-09',
      );
      expect(hit?.source, LabDateSource.sample);
      expect(hit?.iso, '2024-03-05');
    });

    test('采集日期 > 报告时间', () {
      final hit = extractLabDate(
        text: '采集日期：2024-03-06 报告时间：2024-03-09 10:00',
      );
      expect(hit?.source, LabDateSource.collected);
      expect(hit?.iso, '2024-03-06');
    });

    test('报告时间 > 文件名', () {
      final hit = extractLabDate(
        text: '报告时间：2024-03-09 10:00',
        fileName: '血常规_2024.03.05.pdf',
      );
      expect(hit?.source, LabDateSource.reported);
      expect(hit?.iso, '2024-03-09');
    });

    test('正文有采集日期时不用文件名', () {
      final hit = extractLabDate(
        text: '采集日期：2024-03-06',
        fileName: '血常规_2024.03.05.pdf',
      );
      expect(hit?.source, LabDateSource.collected);
    });
  });

  group('不猜日期', () {
    test('四层都没有 → null', () {
      final hit = extractLabDate(
        text: '超敏C反应蛋白 3.1 mg/L 参考范围 0-5',
        fileName: '血常规报告.pdf',
      );
      expect(hit, isNull);
    });

    test('26G123 不是样本号', () {
      final hit = extractLabDate(text: '样本号 26G123 血红蛋白 132');
      expect(hit, isNull);
    });

    test('紧贴其它数字的 8 位串不算样本号', () {
      final hit = extractLabDate(text: '120240105G1 血红蛋白 132');
      expect(hit, isNull);
    });

    test('数字合法但日期不存在（02-30）→ null，不臆造', () {
      final hit = extractLabDate(text: '采集日期：2024-02-30');
      expect(hit, isNull);
    });

    test('上一层日期不合法时继续往下一层找', () {
      final hit = extractLabDate(
        text: '采集日期：2024-13-05 报告时间：2024-04-01',
      );
      expect(hit?.source, LabDateSource.reported);
      expect(hit?.iso, '2024-04-01');
    });

    test('空输入 → null，不抛异常', () {
      expect(extractLabDate(), isNull);
      expect(extractLabDate(text: '', fileName: ''), isNull);
      expect(extractLabDateFromText(null), isNull);
    });
  });

  group('归一与标签', () {
    test('normalizeLabDate 兼容斜杠/点/年月日', () {
      expect(normalizeLabDate('2024/3/5'), '2024-03-05');
      expect(normalizeLabDate('2024.03.05'), '2024-03-05');
      expect(normalizeLabDate('2024年3月5日'), '2024-03-05');
      expect(normalizeLabDate(' 2024-03-05 '), '2024-03-05');
    });

    test('normalizeLabDate 拒绝非法与空值', () {
      expect(normalizeLabDate('2024-02-30'), isNull);
      expect(normalizeLabDate(''), isNull);
      expect(normalizeLabDate(null), isNull);
      expect(normalizeLabDate('大约三月初'), isNull);
    });

    test('来源标签覆盖五值，未知值不静默吞掉', () {
      expect(labDateSourceLabel('sample'), '样本号');
      expect(labDateSourceLabel('collected'), '采集日期');
      expect(labDateSourceLabel('reported'), '报告时间');
      expect(labDateSourceLabel('filename'), '文件名');
      expect(labDateSourceLabel('manual'), '手工录入');
      expect(labDateSourceLabel(''), '未记录');
      expect(labDateSourceLabel(null), '未记录');
      expect(labDateSourceLabel('weird'), '未识别来源（weird）');
    });

    test('未知编码归一为 manual（不丢记录）', () {
      expect(labDateSourceFromCode('sample'), LabDateSource.sample);
      expect(labDateSourceFromCode('weird'), LabDateSource.manual);
      expect(labDateSourceFromCode(null), LabDateSource.manual);
    });
  });
}
