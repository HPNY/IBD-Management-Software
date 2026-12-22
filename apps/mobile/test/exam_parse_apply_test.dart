import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/exam/exam_parse.dart';
import 'package:ibd_mobile/core/exam/exam_parse_apply.dart';
import 'package:ibd_mobile/core/parse/parse_review.dart';
import 'package:ibd_mobile/core/parse/processed_pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  late Database db;
  late ExamRepository exams;
  late ParseReviewQueueRepository queue;
  late ProcessedPdfRepository pdfs;

  setUp(() async {
    db = await openTestDb('ibd_exam_parse_apply');
    exams = ExamRepository(database: db);
    queue = ParseReviewQueueRepository(database: db);
    pdfs = ProcessedPdfRepository(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<ExamParseApplyReport> apply(
    String text, {
    String fileName = '肠镜报告.txt',
  }) {
    return applyExamParseResults(
      fileName: fileName,
      content: text,
      results: splitExamReports(text, fileName: fileName),
      exams: exams,
      reviewQueue: queue,
      processedPdfs: pdfs,
    );
  }

  test('三项齐全 → 写 exams、记已处理清单，不入队', () async {
    const text = '肠镜检查报告\n'
        '检查日期：2024-03-05\n'
        '检查所见：肠黏膜充血水肿。\n'
        '检查结论：慢性结肠炎。';
    final report = await apply(text);
    expect(report.saved, 1);
    expect(report.queued, 0);
    expect(report.duplicates, 0);
    expect(report.failed, 0);
    expect((await exams.listAll()).length, 1);
    expect(await queue.countPending(), 0);
    expect(await pdfs.count(), 1);
    expect(report.message, contains('已保存 1 条'));
    expect(report.message, contains('肠镜'));
  });

  test('同份报告含 3 个项目 → 合并 1 条，备注列全部项目名', () async {
    const text = '肠镜检查报告\n'
        '检查日期：2024-03-05\n'
        '检查项目：肠镜、病理、超声\n'
        '检查所见：肠黏膜充血水肿。\n'
        '检查结论：慢性结肠炎。';
    final report = await apply(text);
    expect(report.saved, 1);
    final rows = await exams.listAll();
    expect(rows.length, 1);
    expect(rows.first['note'], '包含项目：肠镜、病理、超声');
    expect(rows.first['findings'], '肠黏膜充血水肿。');
  });

  test('跨日期 → 分 2 条；同日期同类型重复 → 不新增行且提示', () async {
    const first = '肠镜检查报告\n检查日期：2024-03-05\n检查所见：第一次。';
    const second = '肠镜检查报告\n检查日期：2024-06-05\n检查所见：第二次。';
    final report = await apply('$first\n$second');
    expect(report.saved, 2);
    expect((await exams.listAll()).length, 2);

    final again = await apply(first);
    expect(again.saved, 0);
    expect(again.duplicates, 1);
    expect((await exams.listAll()).length, 2);
    expect(again.message, contains('重复 1 条'));
    expect(again.message, contains('未新增行'));
  });

  test('缺关键结论 → 进待核对队列 pending，不写 exams', () async {
    final report = await apply('肠镜检查报告\n检查日期：2024-03-05');
    expect(report.saved, 0);
    expect(report.queued, 1);
    expect((await exams.listAll()).length, 0);
    expect(await queue.countPending(), 1);
    final pending = await queue.list(status: ParseReviewStatus.pending);
    expect(pending.first.fileName, '肠镜报告.txt');
    expect(pending.first.missingFields, ['关键结论']);
    expect(pending.first.reason, contains('关键结论'));
    expect(report.message, contains('待核对 1 条'));
  });

  test('缺日期 → 进队列且原因写日期四层；不写 exams', () async {
    final report = await apply('肠镜检查报告\n检查所见：肠黏膜充血。');
    expect(report.queued, 1);
    expect((await exams.listAll()).length, 0);
    final pending = await queue.list(status: ParseReviewStatus.pending);
    expect(pending.first.missingFields, contains('日期'));
    expect(pending.first.reason, contains('日期'));
  });

  test('同名同大小再传 → 已处理清单落 skipped_duplicate，不新增行', () async {
    const text = '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。';
    await apply(text);
    final again = await apply(text);
    expect(again.saved, 0);
    expect(again.duplicateUpload, isTrue);
    expect(await pdfs.count(), 1);
    final rows = await pdfs.list();
    expect(rows.first.status, ProcessedPdfStatus.skippedDuplicate);
    expect(again.message, contains('此前已处理过'));
    // 记录本身按同日同类型判重，不新增第二行。
    expect((await exams.listAll()).length, 1);
  });

  test('不同日期同类型 → 已处理清单是两条不同去重键', () async {
    await apply('肠镜检查报告\n检查日期：2024-03-05\n检查所见：第一次。');
    await apply('肠镜检查报告\n检查日期：2024-06-05\n检查所见：第二次。');
    final rows = await pdfs.list();
    expect(rows.length, 2);
    expect(rows.map((e) => e.dedupeKey).toSet().length, 2);
    expect(rows.every((e) => e.kind == ProcessedPdfKind.exam), isTrue);
  });

  test('报告里含评分原文 → 三拆写入 exams', () async {
    const text = '肠镜检查报告\n'
        '检查日期：2024-03-05\n'
        '检查所见：肠黏膜充血。\n'
        'SES-CD 12';
    final report = await apply(text);
    expect(report.saved, 1);
    final row = (await exams.listAll()).first;
    expect(row['score_type'], 'SES-CD');
    expect((row['score_value'] as num).toDouble(), 12);
    expect(row['score_raw'], 'SES-CD 12');
  });

  test('写库失败计入 failed 并明确提示，不静默丢弃', () async {
    // 把 exams 表拆掉，模拟单条写入抛错：用户必须看到「失败」，而不是什么都没发生。
    await db.execute('DROP TABLE exams');
    const text = '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。';
    final report = await apply(text);
    expect(report.saved, 0);
    expect(report.failed, 1);
    expect(report.isEmpty, isFalse);
    expect(report.message, contains('失败 1 条'));
    expect(report.summary, contains('失败 1'));
  });

  test('同一次解析里一条写入、一条入队，两类结果互不影响', () async {
    // 两份报告各有自己的报告头，切块后才分得清；第二份缺日期必须进队列。
    const text = '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。\n'
        '肠镜检查报告\n报告日期：\n检查所见：没有日期。';
    final report = await apply(text);
    expect(report.saved, 1);
    expect(report.queued, 1);
    expect((await exams.listAll()).length, 1);
    expect(await queue.countPending(), 1);
  });

  test('解析日志 summary 一行包含各计数', () async {
    const text = '肠镜检查报告\n检查日期：2024-03-05\n检查所见：未见异常。';
    final report = await apply(text);
    expect(report.summary, contains('保存 1'));
    expect(report.summary, contains('重复 0'));
    expect(report.isEmpty, isFalse);
  });
}
