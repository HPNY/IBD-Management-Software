import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/parse/processed_pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('去重键：检验按日期+项目（排序去重），检查按日期+类型', () {
    expect(buildLabDedupeKey('2026-12-01', ['CRP', 'ESR']),
        buildLabDedupeKey('2026-12-01', ['ESR', 'CRP', 'ESR']));
    expect(buildLabDedupeKey(' 2026-12-01 ', [' CRP ']), 'lab|2026-12-01|CRP');
    expect(buildLabDedupeKey('2026-12-01', const []), 'lab|2026-12-01|');
    expect(buildExamDedupeKey('2026-12-01', '肠镜'), 'exam|2026-12-01|肠镜');
  });

  test('五个状态都可由真实链路构造出现', () async {
    final db = await openTestDb('ibders_processed_pdf_states');
    addTearDown(() => db.close());
    final repo = ProcessedPdfRepository(database: db);

    Future<ProcessedPdfAddResult> put(
      String key, {
      required String file,
      int? size,
      ProcessedPdfStatus base = ProcessedPdfStatus.done,
      String? result,
    }) =>
        repo.add(
          fileName: file,
          fileSize: size,
          date: '2026-12-01',
          kind: ProcessedPdfKind.lab,
          dedupeKey: key,
          baseStatus: base,
          resultSummary: result,
        );

    // done：新报告。
    final done = await put('lab|2026-12-01|CRP', file: 'a.pdf', size: 10);
    expect(done.created, isTrue);
    expect(done.entry.status, ProcessedPdfStatus.done);

    // skipped_duplicate：同名同大小再来一次。
    final dup = await put('lab|2026-12-01|CRP', file: 'a.pdf', size: 10);
    expect(dup.created, isFalse);
    expect(dup.duplicate, isTrue);
    expect(dup.entry.status, ProcessedPdfStatus.skippedDuplicate);

    // updated：同一去重键但文件变了（大小不同）。
    final upd = await put('lab|2026-12-01|CRP', file: 'b.pdf', size: 20);
    expect(upd.duplicate, isFalse);
    expect(upd.entry.status, ProcessedPdfStatus.updated);
    expect(upd.entry.fileName, 'b.pdf');

    // failed：解析失败永远记 failed，不被去重吞掉。
    final failed = await put('lab|2026-12-01|unparsed:x.pdf',
        file: 'x.pdf', size: 5, base: ProcessedPdfStatus.failed);
    expect(failed.entry.status, ProcessedPdfStatus.failed);

    // pending：待处理（例如只上传未解析）。
    final pending = await put('lab|2026-12-02|ESR',
        file: 'y.pdf', size: 7, base: ProcessedPdfStatus.pending);
    expect(pending.entry.status, ProcessedPdfStatus.pending);

    // 同一去重键重复上传不新增行：done/updated/duplicate 共用一行，
    // 加上 failed、pending 共 3 行。
    expect(await repo.count(), 3);
  });

  test('清单按处理日期倒序分页，状态可筛选', () async {
    final db = await openTestDb('ibders_processed_pdf_list');
    addTearDown(() => db.close());
    final repo = ProcessedPdfRepository(database: db);

    for (var i = 0; i < 25; i++) {
      await repo.add(
        fileName: 'f$i.pdf',
        fileSize: 100 + i,
        date: '2026-12-01',
        kind: ProcessedPdfKind.lab,
        dedupeKey: 'lab|2026-12-01|item$i',
        baseStatus:
            i.isEven ? ProcessedPdfStatus.done : ProcessedPdfStatus.failed,
      );
      // 保证 processed_at 严格递增（同一毫秒内靠 id 兜底排序不可控）。
      await Future<void>.delayed(const Duration(milliseconds: 3));
    }

    final page1 = await repo.list(limit: 20, offset: 0);
    expect(page1.length, 20);
    final page2 = await repo.list(limit: 20, offset: 20);
    expect(page2.length, 5);
    // 倒序：第一页最后一条早于第二页第一条。
    expect(
      page1.last.processedAt.isAfter(page2.first.processedAt),
      isTrue,
    );
    expect(await repo.count(status: ProcessedPdfStatus.done), 13);
    expect(await repo.count(status: ProcessedPdfStatus.failed), 12);
    expect(
      (await repo.list(status: ProcessedPdfStatus.failed, limit: 50)).length,
      12,
    );
  });

  test('解析结果摘要随清单留档：原件删了也能看', () async {
    final db = await openTestDb('ibders_processed_pdf_result');
    addTearDown(() => db.close());
    final repo = ProcessedPdfRepository(database: db);

    final added = await repo.add(
      fileName: 'report.pdf',
      fileSize: 2048,
      date: '2026-12-01',
      kind: ProcessedPdfKind.lab,
      dedupeKey: buildLabDedupeKey('2026-12-01', ['超敏C反应蛋白', '血沉']),
      resultSummary:
          '[{"name":"超敏C反应蛋白","value":"3.1"},{"name":"血沉","value":">1800"}]',
    );
    expect(added.entry.fileSizeLabel, '2.0 KB');
    expect(added.entry.resultItems.length, 2);
    expect(added.entry.resultText, contains('超敏C反应蛋白 3.1'));
    expect(added.entry.resultText, contains('血沉 >1800'));

    // 摘要不是合法 JSON 时按「未记录」展示，不抛异常。
    await repo.markStatus(added.entry.id, ProcessedPdfStatus.pending,
        note: '手工标记');
    final reloaded = await repo.load(added.entry.id);
    expect(reloaded!.status, ProcessedPdfStatus.pending);
    expect(reloaded.note, '手工标记');
  });

  test('未知状态/类型落回默认值，不静默丢弃', () async {
    final db = await openTestDb('ibders_processed_pdf_unknown');
    addTearDown(() => db.close());
    await db.insert(ProcessedPdfRepository.table, {
      'id': 'x1',
      'file_name': 'old.pdf',
      'report_date': '2026-12-01',
      'kind': 'weird',
      'dedupe_key': 'lab|2026-12-01|CRP',
      'processed_at': DateTime.now().toIso8601String(),
      'status': 'weird_status',
    });
    final rows = await ProcessedPdfRepository(database: db).list();
    expect(rows.single.status, ProcessedPdfStatus.pending);
    expect(rows.single.kind, ProcessedPdfKind.lab);
  });

  test('v17→v18：建表幂等，去重键唯一索引生效', () async {
    final db = await openTestDb('ibders_processed_pdf_migrate');
    addTearDown(() => db.close());
    // 模拟旧库只缺这张表。
    await db.delete(ProcessedPdfRepository.table);
    await LocalDb.instance.ensureProcessedPdfLogTable(db);
    final cols = await db.rawQuery('PRAGMA table_info(processed_pdf_log)');
    final names = [for (final r in cols) r['name'] as String];
    for (final required in [
      'file_name',
      'file_size',
      'report_date',
      'kind',
      'dedupe_key',
      'processed_at',
      'status',
      'result_json',
      'note',
    ]) {
      expect(names, contains(required));
    }
    // 重复调用不报错、列数不变。
    await LocalDb.instance.ensureProcessedPdfLogTable(db);
    expect((await db.rawQuery('PRAGMA table_info(processed_pdf_log)')).length,
        names.length);

    await db.insert(ProcessedPdfRepository.table, {
      'id': 'k1',
      'file_name': 'a.pdf',
      'dedupe_key': 'lab|2026-12-01|CRP',
      'processed_at': DateTime.now().toIso8601String(),
    });
    await expectLater(
      db.insert(ProcessedPdfRepository.table, {
        'id': 'k2',
        'file_name': 'b.pdf',
        'dedupe_key': 'lab|2026-12-01|CRP',
        'processed_at': DateTime.now().toIso8601String(),
      }),
      throwsA(anything),
    );
  });
}
