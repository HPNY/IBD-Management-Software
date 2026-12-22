import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/exam/activity_score.dart';
import 'package:ibd_mobile/core/exam/exam_parse.dart';
import 'package:ibd_mobile/core/exam/exam_type.dart';

void main() {
  group('V13-27 检查日期五层优先级（§2.1.5 第 3 步）', () {
    test('检查日期：三种写法都命中 examDate', () {
      expect(extractExamDate(text: '检查日期：2024-03-05')!.iso, '2024-03-05');
      expect(extractExamDate(text: '检查日期 2024.3.6')!.iso, '2024-03-06');
      expect(extractExamDate(text: '检查日期：2024/03/07')!.iso, '2024-03-07');
      expect(extractExamDate(text: '检查日期：2024-03-05')!.source,
          ExamDateSource.examDate);
    });

    test('报告日期：检查日期缺失时命中 reportDate', () {
      expect(extractExamDate(text: '报告日期：2024-03-05')!.iso, '2024-03-05');
      expect(extractExamDate(text: '报告日期 2024.3.6')!.iso, '2024-03-06');
      expect(extractExamDate(text: '报告日期：2024/03/07')!.iso, '2024-03-07');
      expect(extractExamDate(text: '报告日期：2024-03-05')!.source,
          ExamDateSource.reportDate);
    });

    test('报告时间：只取日期，忽略时分', () {
      expect(extractExamDate(text: '报告时间：2024-03-05 09:20')!.iso, '2024-03-05');
      expect(extractExamDate(text: '报告时间 2024.3.6 23:59')!.iso, '2024-03-06');
      expect(extractExamDate(text: '报告时间：2024/03/07 00:01')!.iso, '2024-03-07');
      expect(extractExamDate(text: '报告时间：2024-03-05 09:20')!.source,
          ExamDateSource.reportTime);
    });

    test('样本号/超声号：8 位日期命中 sampleNo', () {
      expect(extractExamDate(text: '样本号：20240305G1234')!.iso, '2024-03-05');
      expect(extractExamDate(text: '样本号：20240306G45')!.iso, '2024-03-06');
      expect(extractExamDate(text: '超声号：20240307')!.iso, '2024-03-07');
      expect(extractExamDate(text: '样本号：20240305G1234')!.source,
          ExamDateSource.sampleNo);
    });

    test('文件名：正文没有日期时兜底', () {
      final a =
          extractExamDate(text: '检查所见：肠黏膜充血。', fileName: '肠镜_2024.03.05.pdf');
      expect(a?.iso, '2024-03-05');
      expect(a?.source, ExamDateSource.filename);
      final b =
          extractExamDate(text: '检查所见：肠黏膜充血。', fileName: '肠镜-2024-03-06.txt');
      expect(b?.iso, '2024-03-06');
      final c =
          extractExamDate(text: '检查所见：肠黏膜充血。', fileName: '20240307肠镜报告.txt');
      expect(c?.iso, '2024-03-07');
    });

    test('优先级：检查日期 > 报告日期 > 报告时间 > 样本号 > 文件名', () {
      const all = '检查日期：2024-03-01\n报告日期：2024-03-02\n'
          '报告时间：2024-03-03 08:00\n样本号：20240304G1';
      expect(extractExamDate(text: all, fileName: 'x_2024.03.05.pdf')?.iso,
          '2024-03-01');
      expect(
          extractExamDate(
                  text: '报告日期：2024-03-02\n报告时间：2024-03-03 08:00\n'
                      '样本号：20240304G1')
              ?.iso,
          '2024-03-02');
      expect(
          extractExamDate(text: '报告时间：2024-03-03 08:00\n样本号：20240304G1')?.iso,
          '2024-03-03');
      expect(extractExamDate(text: '样本号：20240304G1')?.iso, '2024-03-04');
      expect(
          extractExamDate(text: '检查所见：无异常', fileName: 'x_2024.03.05.pdf')?.iso,
          '2024-03-05');
    });

    test('没有任何日期返回 null，且不把 26G123 当样本号', () {
      expect(extractExamDate(text: '检查所见：肠黏膜充血。'), isNull);
      expect(
          extractExamDate(text: '编号 26G123', fileName: 'report.txt'), isNull);
      expect(extractExamDate(text: '编号 120240105G1'), isNull);
      expect(extractExamDate(text: '检查日期：2024-02-30'), isNull);
    });
  });

  group('V13-27 检查类型六值（§2.1.4）', () {
    test('六类都能从报告标题识别', () {
      expect(examTypeFromText('肠镜检查报告'), ExamType.colonoscopy);
      expect(examTypeFromText('结肠镜检查'), ExamType.colonoscopy);
      expect(examTypeFromText('CT小肠造影'), ExamType.cte);
      expect(examTypeFromText('MR小肠造影'), ExamType.mriEnterography);
      expect(examTypeFromText('病理检查'), ExamType.pathology);
      expect(examTypeFromText('腹部超声'), ExamType.ultrasound);
      expect(examTypeFromText('胶囊内镜'), ExamType.other);
    });

    test('parseExamReport 输出六值编码与报告原名称', () {
      final r = parseExamReport(
        text: '肠镜检查报告\n检查日期：2024-03-05\n检查所见：肠黏膜充血。',
      );
      expect(r.type, ExamType.colonoscopy);
      expect(r.typeCode, 'colonoscopy');
      expect(r.title, '肠镜检查报告');
    });
  });

  group('V13-27 字段抽取（§2.1.5 第 4 步）', () {
    const report = '北京市某医院\n'
        '肠镜检查报告\n'
        '检查日期：2024-03-05\n'
        '部位：结直肠\n'
        '检查所见：肠黏膜充血水肿，未见溃疡。\n'
        '检查结论：慢性结肠炎，建议随访。\n'
        'SES-CD 12';

    test('机构/部位/所见/结论/评分都取到，原文不改写', () {
      final r = parseExamReport(text: report);
      expect(r.institution, '北京市某医院');
      expect(r.bodyPart, '结直肠');
      expect(r.findings, '肠黏膜充血水肿，未见溃疡。');
      expect(r.diagnosis, '慢性结肠炎，建议随访。');
      expect(r.dateIso, '2024-03-05');
      expect(r.dateSource, ExamDateSource.examDate);
      expect(r.score?.type, ExamScoreType.sesCd);
      expect(r.score?.value, 12);
      expect(r.ready, isTrue);
      expect(r.missingFields, isEmpty);
    });

    test('标签在下一行也能取到', () {
      final r = parseExamReport(
        text: '肠镜检查报告\n检查日期：2024-03-05\n检查所见：\n肠黏膜充血。',
      );
      expect(r.findings, '肠黏膜充血。');
    });

    test('缺关键结论 → ready=false 且 missingFields 说明缺什么', () {
      final r = parseExamReport(text: '肠镜检查报告\n检查日期：2024-03-05\n');
      expect(r.findings, isNull);
      expect(r.ready, isFalse);
      expect(r.missingFields, ['关键结论']);
    });
  });

  group('V13-27 合并与分条（§2.1.4）', () {
    test('同一报告单 3 个项目 → 合并 1 条，备注列全部项目名', () {
      const text = '肠镜检查报告\n'
          '检查日期：2024-03-05\n'
          '检查项目：肠镜、病理、超声\n'
          '检查所见：肠黏膜充血水肿。\n'
          '检查结论：慢性结肠炎。';
      final results = splitExamReports(text);
      expect(results.length, 1);
      expect(results.first.projects, ['肠镜', '病理', '超声']);
      expect(results.first.note, '包含项目：肠镜、病理、超声');
      expect(results.first.findings, '肠黏膜充血水肿。');
    });

    test('标题并列多个项目也按项目留档', () {
      final results = splitExamReports(
        '肠镜+病理检查报告\n检查日期：2024-03-05\n检查所见：未见异常。',
      );
      expect(results.length, 1);
      expect(results.first.projects, containsAll(['肠镜', '病理']));
    });

    test('不同日期 → 分 2 条', () {
      const text = '肠镜检查报告\n检查日期：2024-03-05\n检查所见：第一次。\n'
          '肠镜检查报告\n检查日期：2024-06-05\n检查所见：第二次。';
      final results = splitExamReports(text);
      expect(results.length, 2);
      expect(
          results.map((e) => e.dateIso).toList(), ['2024-03-05', '2024-06-05']);
      expect(results.map((e) => e.findings).toList(), ['第一次。', '第二次。']);
    });

    test('同一日期不同部位有独立结论 → 分条', () {
      final results = mergeExamParseResults([
        parseExamReport(text: '检查报告\n检查日期：2024-03-05\n部位：小肠\n检查所见：小肠未见异常。'),
        parseExamReport(text: '检查报告\n检查日期：2024-03-05\n部位：结肠\n检查所见：结肠充血。'),
      ]);
      expect(results.length, 2);
      expect(results.map((e) => e.bodyPart).toList(), ['小肠', '结肠']);
    });

    test('同一日期同部位的片段合并，项目名取并集', () {
      final results = mergeExamParseResults([
        parseExamReport(text: '检查报告\n检查日期：2024-03-05\n检查项目：肠镜\n检查所见：未见异常。'),
        parseExamReport(text: '检查报告\n检查日期：2024-03-05\n检查项目：病理\n检查所见：未见异常。'),
      ]);
      expect(results.length, 1);
      expect(results.first.projects, ['肠镜', '病理']);
    });
  });

  group('V13-27 待核对队列判定（§2.1.6.1）', () {
    test('缺日期 → 入队，missingFields 含「日期」', () {
      final r = parseExamReport(text: '肠镜检查报告\n检查所见：肠黏膜充血。');
      final d = decideExamParseReview(result: r)!;
      expect(d.missingFields, ['日期']);
      expect(d.reason, contains('日期'));
    });

    test('缺关键结论 → 入队，missingFields 含「关键结论」', () {
      final r = parseExamReport(text: '肠镜检查报告\n检查日期：2024-03-05');
      final d = decideExamParseReview(result: r)!;
      expect(d.missingFields, ['关键结论']);
    });

    test('三项齐全 → 不入队', () {
      final r = parseExamReport(
        text: '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。',
      );
      expect(decideExamParseReview(result: r), isNull);
    });

    test('解析抛错也入队，原因写「解析失败」', () {
      final r = parseExamReport(
        text: '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。',
      );
      final d = decideExamParseReview(result: r, error: 'timeout')!;
      expect(d.missingFields, ['解析结果']);
      expect(d.reason, '解析失败：timeout');
    });

    test('解析日志一行可读', () {
      final r = parseExamReport(
        text: '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。',
        fileName: 'a.txt',
      );
      final line = examParseLogLine(r, fileName: 'a.txt');
      expect(line, contains('2024-03-05'));
      expect(line, contains('肠镜'));
    });
  });
}
