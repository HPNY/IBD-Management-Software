import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/injection/injection_schedule.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('v20→v21：旧 injections 表补排期列，计划日期一字不动，幂等', () async {
    final db = await openTestDb('ibders_injection_schedule_migrate');
    addTearDown(() => db.close());
    // 模拟 v20 旧表：只有原始 9 列，并留一条历史记录。
    await db.delete('injections');
    await db.execute('''
      CREATE TABLE injections_old (
        id TEXT PRIMARY KEY,
        drug TEXT NOT NULL,
        planned_date TEXT NOT NULL,
        actual_date TEXT,
        phase TEXT NOT NULL,
        dose TEXT NOT NULL,
        route TEXT NOT NULL,
        week_number INTEGER NOT NULL,
        notes TEXT
      )
    ''');
    await db.execute('DROP TABLE injections');
    await db.execute('ALTER TABLE injections_old RENAME TO injections');
    await db.insert('injections', {
      'id': 'old1',
      'drug': 'Skyrizi',
      'planned_date': '2026-01-05',
      'phase': 'induction',
      'dose': '1 针',
      'route': '皮下',
      'week_number': 0,
    });
    final cols = await db.rawQuery('PRAGMA table_info(injections)');
    expect(cols.map((c) => '${c['name']}').toSet(),
        isNot(contains('next_appointment')));

    await LocalDb.instance.addInjectionScheduleColumns(db);
    final oldRow = (await db.query('injections')).single;
    expect(oldRow['planned_date'], '2026-01-05');
    expect(oldRow['next_appointment'], isNull);
    expect(oldRow['schedule_rule'], '');
    expect(oldRow['deviation_days'], isNull);
    final after = await db.rawQuery('PRAGMA table_info(injections)');
    final names = after.map((c) => '${c['name']}').toSet();
    for (final required in [
      'next_appointment',
      'schedule_rule',
      'deviation_days',
      'deviation_reason',
      'deviation_note',
      'reschedule_log',
    ]) {
      expect(names, contains(required));
    }
    // 幂等：重复调用列数不变。
    await LocalDb.instance.addInjectionScheduleColumns(db);
    expect(
      (await db.rawQuery('PRAGMA table_info(injections)')).length,
      after.length,
    );
  });

  test('设置预约只写预约列，完成注射按预约算偏差', () async {
    final db = await openTestDb('ibders_injection_schedule_repo');
    addTearDown(() => db.close());
    final repo = InjectionRepository(database: db);
    await repo.insertMany([
      {
        'id': 'i1',
        'drug': 'Skyrizi',
        'plannedDate': '2026-03-01',
        'phase': 'maintenance',
        'dose': '1 针',
        'route': '皮下',
        'weekNumber': 12,
      },
    ]);

    await repo.setNextAppointment('i1', nextAppointment: ' 2026-03-06 ');
    var rows = await repo.listAll();
    expect(rows.first['next_appointment'], '2026-03-06');
    expect(rows.first['schedule_rule'], kScheduleRuleDoctorPriority);
    expect(rows.first['planned_date'], '2026-03-01', reason: '不改写医嘱');

    await repo.complete('i1',
        actualDate: '2026-03-09',
        deviationReason: 'illness',
        deviationNote: '感冒');
    rows = await repo.listAll();
    expect(rows.first['actual_date'], '2026-03-09');
    expect(rows.first['deviation_days'], 3, reason: '基准取预约 03-06');
    expect(rows.first['deviation_reason'], 'illness');
    expect(rows.first['deviation_note'], '感冒');

    // 清空预约：回退派生规则，不再写规则码。
    await repo.insertMany([
      {
        'id': 'i2',
        'drug': 'Skyrizi',
        'plannedDate': '2026-06-01',
        'phase': 'maintenance',
        'dose': '1 针',
        'route': '皮下',
        'weekNumber': 24,
      },
    ]);
    await repo.setNextAppointment('i2', nextAppointment: '2026-06-02');
    await repo.setNextAppointment('i2', nextAppointment: '');
    final cleared = (await repo.listAll()).firstWhere((r) => r['id'] == 'i2');
    expect(cleared['next_appointment'], isNull);
    expect(cleared['schedule_rule'], '');
  });
}
