import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/diagnostics/data_integrity_check.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

const _today = '2026-12-22';

/// 测试库 +（可选）待办表；`user_version` 设为当前结构版本，
/// 让第 1 项在「库是最新的」场景下判通过。
Future<Database> _freshDb(String name, {bool withTodos = true}) async {
  final db = await openTestDb(name);
  if (withTodos) {
    await LocalDb.instance.ensureTodoTable(db);
  }
  await db.execute('PRAGMA user_version = ${LocalDb.schemaVersion}');
  return db;
}

Future<void> _addLab(
  Database db, {
  required String id,
  required String date,
  String source = 'manual',
}) =>
    db.insert('labs', {
      'id': id,
      'date': date,
      'source': source,
      'created_at': '$_today 10:00:00',
    });

void main() {
  setUpAll(sqfliteFfiInit);

  test('11 项都能出结论，顺序与 PRD §4.5 一致', () async {
    final db = await _freshDb('ibders_integrity_all');
    addTearDown(() => db.close());
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    expect(report.checks.length, 11);
    expect(
      report.checks.map((c) => c.id).toList(),
      kIntegrityCheckTitles.keys.toList(),
    );
    expect(report.failedCount, 0);
    expect(report.allPass, isFalse); // 无注射记录 → 第 5 项「无法判定」
    expect(
      report.checks.firstWhere((c) => c.id == 'injectionDue').status,
      IntegrityStatus.unknown,
    );
    expect(
      report.checks.firstWhere((c) => c.id == 'monitoringDue').status,
      IntegrityStatus.pass,
    );
  });

  test('核心表缺失 → 失败并列出缺表；扩展表缺失 → 失败 + 补建入口', () async {
    final db = await _freshDb('ibders_integrity_tables');
    addTearDown(() => db.close());
    await db.execute('DROP TABLE lab_items');
    await db.execute('DROP TABLE monitoring_items');
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final core = report.checks.firstWhere((c) => c.id == 'coreTables');
    expect(core.status, IntegrityStatus.fail);
    expect(core.detail, contains('lab_items'));
    final module = report.checks.firstWhere((c) => c.id == 'moduleTables');
    expect(module.status, IntegrityStatus.fail);
    expect(module.fix, IntegrityFix.ensureTables);
    expect(module.detail, contains('monitoring_items'));
  });

  test('待核对队列非空 → 失败 + 去待核对队列入口', () async {
    final db = await _freshDb('ibders_integrity_review');
    addTearDown(() => db.close());
    await db.insert('parse_review_queue', {
      'id': 'q1',
      'file_name': '报告.pdf',
      'reason': '未解析出指标',
      'added_at': _today,
      'updated_at': _today,
      'status': 'pending',
    });
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final check = report.checks.firstWhere((c) => c.id == 'reviewQueue');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('1 条'));
    expect(check.fix, IntegrityFix.reviewQueue);
  });

  test('注射：逾期失败 / 未逾期通过 / 无记录无法判定', () async {
    final db = await _freshDb('ibders_integrity_injection');
    addTearDown(() => db.close());
    await db.insert('injections', {
      'id': 'i1',
      'drug': '英夫利西单抗',
      'planned_date': '2026-11-01',
      'phase': '维持',
      'dose': '100mg',
      'route': '静脉',
      'week_number': 1,
      'next_appointment': '2026-12-01',
    });
    var report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    var check = report.checks.firstWhere((c) => c.id == 'injectionDue');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('已过 21 天'));
    expect(check.fix, IntegrityFix.injection);

    await db.update(
      'injections',
      {'next_appointment': '2027-01-05'},
      where: 'id = ?',
      whereArgs: ['i1'],
    );
    report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    check = report.checks.firstWhere((c) => c.id == 'injectionDue');
    expect(check.status, IntegrityStatus.pass);
    expect(check.detail, contains('还有 14 天'));

    await db.delete('injections');
    report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    check = report.checks.firstWhere((c) => c.id == 'injectionDue');
    expect(check.status, IntegrityStatus.unknown);
  });

  test('监测逾期：P3M 超期失败，按医嘱不判逾期', () async {
    final db = await _freshDb('ibders_integrity_monitoring');
    addTearDown(() => db.close());
    await db.insert('monitoring_items', {
      'id': 'm1',
      'drug': '硫唑嘌呤',
      'item': '肝功能',
      'planned_frequency': 'P3M',
      'last_date': '2026-06-01',
      'created_at': _today,
    });
    var report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    var check = report.checks.firstWhere((c) => c.id == 'monitoringDue');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('硫唑嘌呤'));
    expect(check.fix, IntegrityFix.monitoring);

    await db.update(
      'monitoring_items',
      {'planned_frequency': 'as_directed'},
      where: 'id = ?',
      whereArgs: ['m1'],
    );
    report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    check = report.checks.firstWhere((c) => c.id == 'monitoringDue');
    expect(check.status, IntegrityStatus.pass);
  });

  test('备份范围缺表 → 失败并列出缺表', () async {
    final db = await _freshDb('ibders_integrity_backup', withTodos: false);
    addTearDown(() => db.close());
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final check = report.checks.firstWhere((c) => c.id == 'backupScope');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('todos'));
  });

  test('解析来源检验无已处理记录 → 失败', () async {
    final db = await _freshDb('ibders_integrity_processed');
    addTearDown(() => db.close());
    await _addLab(db, id: 'l1', date: '2026-11-01', source: 'skill');
    var report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    var check = report.checks.firstWhere((c) => c.id == 'processedPdf');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('1 条'));
    expect(check.fix, IntegrityFix.processedPdf);

    await db.insert('processed_pdf_log', {
      'id': 'p1',
      'file_name': '报告.pdf',
      'report_date': '2026-11-01',
      'kind': 'lab',
      'dedupe_key': 'lab:2026-11-01',
      'processed_at': _today,
    });
    report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    check = report.checks.firstWhere((c) => c.id == 'processedPdf');
    expect(check.status, IntegrityStatus.pass);
  });

  test('用药变更史冲突：已停药但当前仍标在用 → 失败', () async {
    final db = await _freshDb('ibders_integrity_medhistory');
    addTearDown(() => db.close());
    await db.insert('medications', {
      'id': 'med1',
      'drug_name': '美沙拉嗪',
      'dosage': '1g',
      'frequency': '每日两次',
      'route': '口服',
      'start_date': '2026-01-01',
      'status': 'active',
    });
    await db.insert('medication_changes', {
      'id': 'c1',
      'change_date': '2026-10-01',
      'drug': '美沙拉嗪',
      'change_type': 'stop',
      'created_at': _today,
    });
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final check = report.checks.firstWhere((c) => c.id == 'medicationHistory');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('美沙拉嗪'));
    expect(check.fix, IntegrityFix.medications);
  });

  test('未来日期 → 失败并统计各表条数', () async {
    final db = await _freshDb('ibders_integrity_future');
    addTearDown(() => db.close());
    await _addLab(db, id: 'l1', date: '2027-01-01');
    await db.insert('exams', {
      'id': 'e1',
      'date': '2027-02-01',
      'type': '肠镜',
      'created_at': _today,
    });
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final check = report.checks.firstWhere((c) => c.id == 'futureDates');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('未来日期共 2 条'));
    expect(check.detail, contains('检验 1 条'));
    expect(check.detail, contains('检查 1 条'));
    expect(check.fix, IntegrityFix.reviewQueue);
  });

  test('参考范围来源缺失 → 失败', () async {
    final db = await _freshDb('ibders_integrity_refsource');
    addTearDown(() => db.close());
    await _addLab(db, id: 'l1', date: '2026-11-01');
    await db.insert('lab_items', {
      'id': 'li1',
      'lab_id': 'l1',
      'name_norm': '血红蛋白',
      'name_raw': '血红蛋白',
      'ref_source': '',
    });
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final check = report.checks.firstWhere((c) => c.id == 'refSource');
    expect(check.status, IntegrityStatus.fail);
    expect(check.detail, contains('1 个指标'));
  });

  test('库版本低于期望 → 失败 + 升级入口', () async {
    final db = await openTestDb('ibders_integrity_version');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureTodoTable(db);
    final report = await runDataIntegrityChecks(
      database: db,
      now: DateTime(2026, 12, 22),
    );
    final check = report.checks.firstWhere((c) => c.id == 'version');
    expect(check.status, IntegrityStatus.fail);
    expect(check.fix, IntegrityFix.upgradeDb);
  });
}
