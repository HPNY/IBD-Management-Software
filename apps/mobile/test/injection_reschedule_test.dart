import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/injection/injection_schedule.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('V13-35：偏差天数可负、原因/备注落库，并在时间轴显示', () async {
    final db = await openTestDb('ibders_injection_reschedule');
    addTearDown(() => db.close());
    final repo = InjectionRepository(database: db);
    await repo.insertMany([
      {
        'id': 'i1',
        'drug': '喜开悦',
        'plannedDate': '2026-03-02',
        'phase': 'maintenance',
        'dose': '180mg',
        'route': '皮下',
        'weekNumber': 12,
      },
      {
        'id': 'i2',
        'drug': '喜开悦',
        'plannedDate': '2026-04-27',
        'phase': 'maintenance',
        'dose': '180mg',
        'route': '皮下',
        'weekNumber': 20,
      },
    ]);

    // 预约优先：预约 2026-03-10 覆盖计划 2026-03-02。
    await repo.setNextAppointment('i1', nextAppointment: '2026-03-10');
    final pending = await repo.listPending(withinDays: 400);
    final next = resolveNextInjection(pending, now: DateTime(2026, 3, 1));
    expect(next, isNotNull);
    expect(next!.date, '2026-03-10');
    expect(next.fromAppointment, isTrue);

    // 实际 2026-02-07 → 比预约提前 31 天；偏差为负值，保存不阻断。
    await repo.complete(
      'i1',
      actualDate: '2026-02-07',
      deviationReason: 'appointment_conflict',
      deviationNote: '门诊改期',
    );
    final rows = await repo.listAll();
    final first = rows.firstWhere((r) => r['id'] == 'i1');
    expect(first['deviation_days'], -31);
    expect(first['deviation_reason'], 'appointment_conflict');
    expect(first['deviation_note'], '门诊改期');
    expect(first['planned_date'], '2026-03-02', reason: '医嘱日期不被改写');
    expect(first['next_appointment'], '2026-03-10');

    // 时间轴：偏差 + 原因 + 备注都能看到。
    await db.delete(TimelineEventRepository.table);
    final tl = TimelineEventRepository(database: db);
    await tl.syncIncremental();
    final events = await tl.all();
    final inj = events.firstWhere((e) => '${e['ref_id']}' == 'inj:i1');
    expect('${inj['subtitle']}', contains('提前 31 天'));
    expect('${inj['subtitle']}', contains('提前 31 天：预约或门诊冲突'));
    expect('${inj['subtitle']}', contains('预约或门诊冲突'));
    expect('${inj['subtitle']}', contains('备注：门诊改期'));
  });

  test('V13-35：未填原因也能保存，只显示偏差天数', () async {
    final db = await openTestDb('ibders_injection_reschedule2');
    addTearDown(() => db.close());
    final repo = InjectionRepository(database: db);
    await repo.insertMany([
      {
        'id': 'j1',
        'drug': '喜开悦',
        'plannedDate': '2026-03-02',
        'phase': 'maintenance',
        'dose': '180mg',
        'route': '皮下',
        'weekNumber': 12,
      },
    ]);
    await repo.complete('j1', actualDate: '2026-03-05');
    final rows = await repo.listAll();
    expect(rows.first['deviation_days'], 3);
    expect(rows.first['deviation_reason'], isNull);

    await db.delete(TimelineEventRepository.table);
    final tl = TimelineEventRepository(database: db);
    await tl.syncIncremental();
    final events = await tl.all();
    final inj = events.firstWhere((e) => '${e['ref_id']}' == 'inj:j1');
    expect('${inj['subtitle']}', contains('延后 3 天'));
    expect('${inj['subtitle']}', isNot(contains('备注')));
  });

  test('V13-44：0 天与 +5 天都可提交，未填原因只显示偏差，plannedDate 不变', () async {
    final db = await openTestDb('ibders_injection_v1344');
    addTearDown(() => db.close());
    final repo = InjectionRepository(database: db);
    await repo.insertMany([
      {
        'id': 'k1',
        'drug': '喜开悦',
        'plannedDate': '2026-05-01',
        'phase': 'maintenance',
        'dose': '180mg',
        'route': '皮下',
        'weekNumber': 12,
      },
      {
        'id': 'k2',
        'drug': '美沙拉嗪',
        'plannedDate': '2026-11-14',
        'phase': 'maintenance',
        'dose': '1g',
        'route': '口服',
        'weekNumber': 12,
      },
    ]);

    // 相差 0 天：不填原因也能提交。
    await repo.complete('k1', actualDate: '2026-05-01');
    var rows = await repo.listAll();
    final onTime = rows.firstWhere((r) => r['id'] == 'k1');
    expect(onTime['deviation_days'], 0);
    expect(onTime['deviation_reason'], isNull);

    // 相差 +5 天：不填原因仍可提交，只显示偏差天数。
    await repo.complete('k2', actualDate: '2026-11-19');
    rows = await repo.listAll();
    final late = rows.firstWhere((r) => r['id'] == 'k2');
    expect(late['deviation_days'], 5);
    expect(late['deviation_reason'], isNull);
    expect(late['planned_date'], '2026-11-14', reason: '偏差不改 plannedDate');

    await db.delete(TimelineEventRepository.table);
    final tl = TimelineEventRepository(database: db);
    await tl.syncIncremental();
    final events = await tl.all();
    final inj = events.firstWhere((e) => '${e['ref_id']}' == 'inj:k2');
    expect('${inj['subtitle']}', contains('延后 5 天'));
    expect('${inj['subtitle']}', isNot(contains('备注')));
  });

  test('V13-44：未知偏差原因被仓储拒绝，不写实际日期', () async {
    final db = await openTestDb('ibders_injection_v1344_reason');
    addTearDown(() => db.close());
    final repo = InjectionRepository(database: db);
    await repo.insertMany([
      {
        'id': 'm1',
        'drug': '喜开悦',
        'plannedDate': '2026-06-01',
        'phase': 'maintenance',
        'dose': '180mg',
        'route': '皮下',
        'weekNumber': 12,
      },
    ]);
    await expectLater(
      repo.complete('m1',
          actualDate: '2026-06-03', deviationReason: 'not_a_reason'),
      throwsArgumentError,
    );
    final rows = await repo.listAll();
    expect(rows.first['actual_date'], isNull);
    expect(rows.first['deviation_reason'], isNull);
  });
}
