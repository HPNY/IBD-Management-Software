import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/medication/medication_change.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/core/medication/monitoring_frequency.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('七类变更均可写入，时间轴各占一类', () async {
    final db = await openTestDb('ibders_medication_changes');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureMedicationHistoryTables(db);
    final repo = MedicationChangeRepository(database: db);

    for (final type in kMedicationChangeTypes) {
      await repo.insert(
        date: '2026-12-01',
        drug: '乌帕替尼',
        changeType: type.code,
        before: '前',
        after: '后',
        reason: '原文摘录',
        source: '门诊',
      );
    }
    final rows = await repo.listAll();
    expect(rows, hasLength(7));
    final entries = medicationChangeTimeline(rows);
    expect(entries, hasLength(7));
    final counts = countByMedicationChangeType(entries);
    for (final type in kMedicationChangeTypes) {
      expect(counts[type.code], 1, reason: type.code);
    }
    expect(await repo.listAll(type: 'dose_change'), hasLength(1));
    expect(await repo.listAll(type: 'adjust'), hasLength(1),
        reason: '旧编码按映射查询');
    expect(await repo.listAll(type: 'whatever'), isEmpty);
  });

  test('未知变更类型被拒绝，不静默归类', () async {
    final db = await openTestDb('ibders_medication_unknown');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureMedicationHistoryTables(db);
    final repo = MedicationChangeRepository(database: db);
    await expectLater(
      repo.insert(date: '2026-12-01', drug: '甲', changeType: 'whatever'),
      throwsA(isA<ArgumentError>()),
    );
    expect(await repo.listAll(), isEmpty);
  });

  test('旧 5 值写入后不丢失：映射为七类且原值可追溯', () async {
    final db = await openTestDb('ibders_medication_legacy');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureMedicationHistoryTables(db);
    final repo = MedicationChangeRepository(database: db);
    for (final code in kLegacyMedicationChangeCodes) {
      await repo.insert(
        date: '2026-12-01',
        drug: '甲',
        changeType: code,
        reason: code == 'stop' ? '旧数据：停药必填原因' : null,
      );
    }
    final rows = await repo.listAll();
    expect(rows, hasLength(5));
    final types = rows
        .map((r) => medicationChangeTypeFromCode('${r['change_type']}'))
        .toSet();
    expect(types, hasLength(5),
        reason:
            'adjust→dose_change、switch→route_change、pause→hold，resume/stop 同名');
    expect(types, contains(MedicationChangeType.doseChange));
    expect(types, contains(MedicationChangeType.hold));
  });

  test('监测项：频率落库、逾期只提示，as_directed 永不逾期', () async {
    final db = await openTestDb('ibders_monitoring');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureMedicationHistoryTables(db);
    final repo = MonitoringItemRepository(database: db);

    await repo.insert(
      drug: '乌帕替尼',
      item: '肝功能',
      frequency: 'P3M',
      lastDate: '2026-06-01',
      lastResult: 'ALT 38',
    );
    await repo.insert(
      drug: '乌帕替尼',
      item: '血脂',
      frequency: 'as_directed',
      lastDate: '2020-01-01',
    );
    await repo.insert(
      drug: '利生奇珠单抗',
      item: '注射部位反应',
      frequency: 'per_injection',
      lastDate: '2020-01-01',
    );

    final rows = await repo.listAll();
    expect(rows, hasLength(3));
    final p3m = rows.firstWhere((r) => r['item'] == '肝功能');
    expect(p3m['planned_frequency'], 'P3M');

    final overdue = await repo.overdue(now: DateTime(2026, 12, 21));
    expect(overdue, hasLength(1));
    expect(overdue.single.frequency, MonitoringFrequency.p3m);
    expect(overdue.single.daysOverdue,
        111); // 2026-06-01 + 3M = 09-01，12-21 逾期 111 天

    // 复查后不再逾期。
    await repo.markReviewed(p3m['id'] as String,
        date: '2026-12-01', result: 'ALT 30');
    expect(await repo.overdue(now: DateTime(2026, 12, 21)), isEmpty);
    final reviewed =
        (await repo.listAll()).firstWhere((r) => r['item'] == '肝功能');
    expect(reviewed['last_date'], '2026-12-01');
    expect(reviewed['last_result'], 'ALT 30');
    expect(reviewed['reviewed'], 1);
  });

  test('未知监测频率被拒绝，不静默落 as_directed', () async {
    final db = await openTestDb('ibders_monitoring_unknown');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureMedicationHistoryTables(db);
    final repo = MonitoringItemRepository(database: db);
    await expectLater(
      repo.insert(drug: '甲', item: '肝功能', frequency: 'P2M'),
      throwsA(isA<ArgumentError>()),
    );
    expect(await repo.listAll(), isEmpty);
  });

  test('v22→v23：建表幂等，既有 medications 数据不动', () async {
    final db = await openTestDb('ibders_medication_migrate');
    addTearDown(() => db.close());
    await db.execute('DROP TABLE medications');
    await db.execute('''
      CREATE TABLE medications (
        id TEXT PRIMARY KEY,
        drug_name TEXT NOT NULL,
        brand_name TEXT,
        category TEXT,
        dosage TEXT NOT NULL,
        frequency TEXT NOT NULL,
        route TEXT NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT,
        status TEXT NOT NULL,
        reason TEXT
      )
    ''');
    await db.insert('medications', {
      'id': 'm1',
      'drug_name': '乌帕替尼',
      'dosage': '15mg',
      'frequency': 'qd',
      'route': '口服',
      'start_date': '2026-01-01',
      'status': 'active',
    });

    await LocalDb.instance.ensureMedicationHistoryTables(db);
    final tables = (await db
            .rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
        .map((r) => '${r['name']}')
        .toSet();
    expect(tables, contains('medication_changes'));
    expect(tables, contains('monitoring_items'));

    await LocalDb.instance.ensureMedicationHistoryTables(db);
    expect(
      (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((r) => '${r['name']}')
          .toSet(),
      tables,
    );

    final med = (await db.query('medications')).single;
    expect(med['drug_name'], '乌帕替尼');
    expect(med['start_date'], '2026-01-01');
    expect(await MedicationChangeRepository(database: db).listAll(), isEmpty);
  });
}
