import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'support/test_db.dart';

void main() {
  test('只填 PHQ-2 可写入，三项全空与越界被仓储拒绝', () async {
    final db = await openTestDb('ibd_psych_module');
    final repo = PsychCheckRepository(database: db);

    await repo.insert(date: '2026-12-21', phq2: 2);
    await repo.insert(
      date: '2026-11-01',
      phq2: 4,
      gad2: 3,
      workAffectedDays: 6,
      note: '  ',
    );

    final rows = await repo.listAll();
    expect(rows, hasLength(2));
    expect('${rows.first['check_date']}', '2026-12-21');
    expect(rows.last['gad2'], 3);
    expect(rows.last['note'], isNull, reason: '空白备注存 NULL');

    expect(
      () => repo.insert(date: '2026-12-20'),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => repo.insert(date: '2026-12-20', phq2: 7),
      throwsA(isA<ArgumentError>()),
    );
    expect(
      () => repo.insert(date: '2026-12-20', workAffectedDays: 32),
      throwsA(isA<ArgumentError>()),
    );
    expect(await repo.listAll(), hasLength(2));
    await db.close();
  });

  test('心理筛查记录进时间轴（九类之一），重复同步不增行', () async {
    final db = await openTestDb('ibd_psych_timeline');
    await PsychCheckRepository(database: db).insert(
      date: '2026-12-21',
      phq2: 3,
      gad2: 1,
      workAffectedDays: 0,
    );

    final timeline = TimelineEventRepository(database: db);
    final added = await timeline.syncIncremental();
    expect(added, 1);

    final events = await timeline.all();
    final psych = events.where((e) => '${e['type']}' == 'psych').toList();
    expect(psych, hasLength(1));
    expect('${psych.first['ref_id']}'.isNotEmpty, isTrue);

    expect(await timeline.syncIncremental(), 0);
    await db.close();
  });
}
