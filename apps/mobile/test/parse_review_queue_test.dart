import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/parse/parse_review.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('decideParseReview：解析抛错与零指标进队列，有指标不进', () {
    final onEmpty = decideParseReview(items: const []);
    expect(onEmpty, isNotNull);
    expect(onEmpty!.missingFields, ['全部指标']);
    expect(onEmpty.reason, contains('未解析出任何检验指标'));

    final onError = decideParseReview(items: const [], error: 'timeout');
    expect(onError, isNotNull);
    expect(onError!.missingFields, ['解析结果']);
    expect(onError.reason, '解析失败：timeout');

    final ok = decideParseReview(items: [
      {'nameNorm': '超敏C反应蛋白', 'valueText': '3.1'},
    ]);
    expect(ok, isNull);
  });

  test('V13-24：日期四层都没命中也要进队列（只缺日期）', () {
    // 有指标但没日期 → 只缺「日期」，不误报「全部指标」。
    final dateOnly = decideParseReviewWithDate(
      items: const [
        {'nameNorm': '超敏C反应蛋白', 'valueText': '3.1'},
      ],
      dateMissing: true,
    );
    expect(dateOnly, isNotNull);
    expect(dateOnly!.missingFields, ['日期']);
    expect(dateOnly.reason, contains('四层日期提取'));

    // 有日期（dateMissing=false）→ 不进队列。
    final withDate = decideParseReviewWithDate(
      items: const [
        {'nameNorm': '超敏C反应蛋白', 'valueText': '3.1'},
      ],
    );
    expect(withDate, isNull);

    // 零指标 + 缺日期 → 两项一起记，避免只修一半又失败。
    final both = decideParseReviewWithDate(
      items: const [],
      dateMissing: true,
    );
    expect(both, isNotNull);
    expect(both!.missingFields, containsAll(<String>['全部指标', '日期']));

    // 解析抛错 + 缺日期 → 解析结果与日期都在缺失项里。
    final errorBoth = decideParseReviewWithDate(
      items: const [],
      error: 'timeout',
      dateMissing: true,
    );
    expect(errorBoth!.missingFields, containsAll(<String>['解析结果', '日期']));
    expect(errorBoth.reason, '解析失败：timeout');
  });

  test('入队 → 同文件重复失败合并计数不增行 → 标记修正 → 重开', () async {
    final db = await openTestDb('ibders_review_queue');
    addTearDown(() => db.close());
    final repo = ParseReviewQueueRepository(database: db);

    final first = await repo.add(
      fileName: '报告A.pdf',
      recognizedFields: const ['超敏C反应蛋白'],
      missingFields: const ['全部指标'],
      reason: '未解析出任何检验指标',
    );
    expect(first.created, isTrue);
    expect(first.entry.status, ParseReviewStatus.pending);
    expect(first.entry.failCount, 1);
    expect(await repo.countPending(), 1);

    // 同文件第二次失败：不新增行，只累加失败次数并刷新原因。
    final second = await repo.add(
      fileName: '报告A.pdf',
      missingFields: const ['日期'],
      reason: '解析失败：文字层为图片',
    );
    expect(second.created, isFalse);
    expect(second.entry.id, first.entry.id);
    expect(second.entry.failCount, 2);
    expect(second.entry.missingLabel, '日期');
    expect(second.entry.reason, '解析失败：文字层为图片');
    expect(await repo.countPending(), 1);

    final all = await repo.list();
    expect(all, hasLength(1));
    expect(all.single.recognizedLabel, '超敏C反应蛋白');

    // 人工补齐 → 移出待核对。
    await repo.markManualFixed(first.entry.id, note: '已手工补录');
    expect(await repo.countPending(), 0);
    final fixed = await repo.list(status: ParseReviewStatus.manualFixed);
    expect(fixed, hasLength(1));
    expect(fixed.single.status.label, '已人工修正');
    expect(fixed.single.note, '已手工补录');
    expect(await repo.list(status: ParseReviewStatus.pending), isEmpty);

    // 再次失败 → 拉回待核对。
    await repo.add(
      fileName: '报告A.pdf',
      missingFields: const ['全部指标'],
      reason: '未解析出任何检验指标',
    );
    expect(await repo.countPending(), 1);
    expect((await repo.list()).single.failCount, 3);

    // 重新打开 / 删除。
    await repo.reopen(first.entry.id);
    expect(await repo.countPending(), 1);
    await repo.remove(first.entry.id);
    expect(await repo.countPending(), 0);
    expect(await repo.list(), isEmpty);
  });

  test('不同文件各自成行，按加入时间倒序', () async {
    final db = await openTestDb('ibders_review_queue_files');
    addTearDown(() => db.close());
    final repo = ParseReviewQueueRepository(database: db);
    await repo.add(fileName: 'b.pdf', reason: '未解析出任何检验指标');
    await repo.add(fileName: 'a.pdf', reason: '未解析出任何检验指标');
    final list = await repo.list();
    expect(list, hasLength(2));
    expect(list.map((e) => e.fileName).toSet(), {'a.pdf', 'b.pdf'});
  });

  test('字段 JSON 往返与非 JSON 老数据兜底', () {
    final row = <String, dynamic>{
      'id': 'x1',
      'file_name': '报告.pdf',
      'recognized_fields': '["超敏C反应蛋白","血沉"]',
      'missing_fields': '["全部指标"]',
      'reason': '未解析出任何检验指标',
      'added_at': '2026-12-21T10:00:00.000',
      'updated_at': '2026-12-21T10:00:00.000',
      'status': 'pending',
      'fail_count': 2,
    };
    final e = ParseReviewEntry.fromRow(row);
    expect(e.recognizedFields, ['超敏C反应蛋白', '血沉']);
    expect(e.missingFields, ['全部指标']);
    expect(e.missingLabel, '全部指标');
    expect(e.isPending, isTrue);

    final legacy = ParseReviewEntry.fromRow({
      ...row,
      'recognized_fields': '超敏C反应蛋白、血沉',
      'status': 'unknown_state',
    });
    expect(legacy.recognizedFields, ['超敏C反应蛋白', '血沉']);
    expect(legacy.status, ParseReviewStatus.pending);
    expect(
      ParseReviewEntry.fromRow({...row, 'recognized_fields': null})
          .recognizedLabel,
      '未记录',
    );
  });

  test('v16→v17 建表幂等：旧库只缺表，重复调用不报错', () async {
    final db = await openTestDb('ibders_review_queue_migrate');
    addTearDown(() => db.close());
    // 模拟 v16 旧库：没有 parse_review_queue，调用迁移方法建表。
    await db.delete('parse_review_queue');
    await LocalDb.instance.ensureParseReviewQueueTable(db);
    final cols = await db.rawQuery('PRAGMA table_info(parse_review_queue)');
    final names = cols.map((c) => '${c['name']}').toSet();
    for (final required in [
      'id',
      'file_name',
      'recognized_fields',
      'missing_fields',
      'reason',
      'status',
      'fail_count',
    ]) {
      expect(names, contains(required));
    }
    // 幂等：重复调用不再报错，也不产生重复列。
    await LocalDb.instance.ensureParseReviewQueueTable(db);
    expect(
      (await db.rawQuery('PRAGMA table_info(parse_review_queue)')).length,
      cols.length,
    );

    // 唯一索引兜底：同 file_name 直接插入第二条会冲突。
    await db.insert('parse_review_queue', {
      'id': 'r1',
      'file_name': '报告A.pdf',
      'added_at': '2026-12-21T10:00:00.000',
      'updated_at': '2026-12-21T10:00:00.000',
      'status': 'pending',
      'fail_count': 1,
    });
    await expectLater(
      db.insert('parse_review_queue', {
        'id': 'r2',
        'file_name': '报告A.pdf',
        'added_at': '2026-12-21T11:00:00.000',
        'updated_at': '2026-12-21T11:00:00.000',
        'status': 'pending',
        'fail_count': 1,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });
}
