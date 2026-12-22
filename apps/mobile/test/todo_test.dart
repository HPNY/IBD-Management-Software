import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/rules/warning_rules.dart';
import 'package:ibd_mobile/core/todo/todo.dart';
import 'package:ibd_mobile/core/todo/todo_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

WarningHit _hit(
  WarningRuleCode code, {
  String eventKey = '',
  WarningLevel level = WarningLevel.watch,
  String message = '示例命中',
  String evidence = '示例依据',
}) =>
    WarningHit(
      rule: code,
      level: level,
      message: message,
      evidence: evidence,
      eventKey: eventKey,
    );

void main() {
  setUpAll(sqfliteFfiInit);

  test('todos 表：建表幂等、去重键唯一索引存在', () async {
    final db = await openTestDb('ibders_todo_table');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    await LocalDb.instance.ensureTodoTable(db);
    final idx = await db.rawQuery("PRAGMA index_list('todos')");
    expect(
      idx.any((r) => '${r['name']}' == 'idx_todos_dedupe'),
      isTrue,
    );
    final cols = await db.rawQuery('PRAGMA table_info(todos)');
    final names = cols.map((c) => '${c['name']}').toSet();
    for (final required in [
      'id',
      'rule_code',
      'dedupe_key',
      'title',
      'detail',
      'evidence',
      'level',
      'status',
      'note',
      'created_at',
      'completed_at',
    ]) {
      expect(names, contains(required));
    }
  });

  test('命中 → 待办：新事件 +1，同事件重复触发不新增', () async {
    final db = await openTestDb('ibders_todo_dedupe');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    final repo = TodoRepository(database: db);

    final first = await repo.syncHits([
      _hit(WarningRuleCode.infectionRisk, eventKey: 'lym:2026-12-01'),
    ]);
    expect(first.created, 1);
    expect(await repo.countPending(), 1);

    final again = await repo.syncHits([
      _hit(
        WarningRuleCode.infectionRisk,
        eventKey: 'lym:2026-12-01',
        message: '文案微调',
      ),
    ]);
    expect(again.created, 0);
    expect(again.updated, 1);
    expect(await repo.countPending(), 1);
    final items = await repo.list();
    expect(items.single.detail, '文案微调');
  });

  test('新日期才是新待办：同一规则不同事件各自 +1', () async {
    final db = await openTestDb('ibders_todo_events');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    final repo = TodoRepository(database: db);
    await repo.syncHits([
      _hit(WarningRuleCode.infectionRisk, eventKey: 'lym:2026-11-01'),
      _hit(WarningRuleCode.infectionRisk, eventKey: 'lym:2026-12-01'),
    ]);
    expect(await repo.countPending(), 2);
  });

  test('完成后留痕：写完成时间与备注，同事件再次同步不复活', () async {
    final db = await openTestDb('ibders_todo_complete');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    final repo = TodoRepository(database: db);
    await repo.syncHits([
      _hit(WarningRuleCode.injectionOverdue,
          eventKey: 'injection-overdue:2026-11-01'),
    ]);
    final item = (await repo.list()).single;
    await repo.complete(item.id, note: '已在门诊补打');

    final done = (await repo.list(status: TodoStatus.done)).single;
    expect(done.completedAt, isNotNull);
    expect(done.note, '已在门诊补打');
    expect(await repo.countPending(), 0);

    final again = await repo.syncHits([
      _hit(WarningRuleCode.injectionOverdue,
          eventKey: 'injection-overdue:2026-11-01'),
    ]);
    expect(again.created, 0);
    expect(await repo.countPending(), 0);
    expect((await repo.list()).single.isDone, isTrue);
  });

  test('重新打开：清完成时间、保留备注；清空只删已完成', () async {
    final db = await openTestDb('ibders_todo_reopen');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    final repo = TodoRepository(database: db);
    await repo.syncHits([
      _hit(WarningRuleCode.symptomTrend, eventKey: 'symptom-trend'),
      _hit(WarningRuleCode.parseFailed, eventKey: 'parse-queue'),
    ]);
    final items = await repo.list();
    await repo.complete(items.first.id, note: '已看过趋势');
    await repo.reopen(items.first.id);
    expect((await repo.byId(items.first.id))!.completedAt, isNull);
    expect((await repo.byId(items.first.id))!.note, '已看过趋势');

    await repo.complete(items.first.id);
    expect(await repo.clearCompleted(), 1);
    expect((await repo.list()).length, 1);
  });

  test('待办文案只写规则名与事实，不含诊疗建议词', () async {
    final db = await openTestDb('ibders_todo_copy');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    final repo = TodoRepository(database: db);
    final hits = evaluateWarningRules(
      const WarningInputs(
        labs: [
          {
            'name_norm': '淋巴细胞',
            'value': 0.9,
            'date': '2026-12-01',
            'flag': 'low',
          },
        ],
      ),
    );
    await repo.syncHits(hits);
    final item = (await repo.list()).single;
    expect(item.title, '1. 感染风险');
    expect(item.ruleCode, 'infection_risk');
    expect(item.detail, contains('淋巴细胞'));
    expect(item.dedupeKey, startsWith('infection_risk|'));
    expect(warningCopyIssue('${item.title} ${item.detail}'), isNull);
  });
}
