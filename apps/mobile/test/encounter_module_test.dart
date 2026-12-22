import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';

import 'support/test_db.dart';

void main() {
  test('三类各写 1 条并可分类读出，空字段存 NULL', () async {
    final db = await openTestDb('ibders_encounter_module');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureRecordTables(db);
    final repo = EncounterRepository(database: db);

    await repo.insert(
      date: '2026-11-02',
      type: 'outpatient',
      facility: '市一院',
      department: '消化内科',
      doctor: '王医生',
      chiefComplaint: '腹痛三天',
      management: '开药',
    );
    await repo.insert(
      date: '2026-10-01',
      type: 'inpatient',
      admittedAt: '2026-10-01',
      dischargedAt: '2026-10-08',
      admissionNo: 'ZY20261001',
      chiefComplaint: '便血加重',
    );
    await repo.insert(
      date: '2026-09-15',
      type: 'emergency',
      chiefComplaint: '大量便血',
      management: '留观后转消化科',
    );

    expect(await repo.listAll(), hasLength(3));
    expect(await repo.listAll(type: 'outpatient'), hasLength(1));
    expect(await repo.listAll(type: 'inpatient'), hasLength(1));
    expect(await repo.listAll(type: 'emergency'), hasLength(1));
    // 未知类型不猜：返回空而不是全部。
    expect(await repo.listAll(type: 'telemedicine'), isEmpty);

    final all = await repo.listAll();
    final emergency = all.firstWhere((r) => r['encounter_type'] == 'emergency');
    expect(emergency['facility'], isNull);
    expect(emergency['admitted_at'], isNull);
    expect(emergency['note'], isNull);
    expect(emergency['chief_complaint'], '大量便血');

    final inpatient = all.firstWhere((r) => r['encounter_type'] == 'inpatient');
    expect(inpatient['admission_no'], 'ZY20261001');
    expect(inpatient['admitted_at'], '2026-10-01');
  });

  test('就诊记录自动进入时间轴（增量补齐）', () async {
    final db = await openTestDb('ibders_encounter_timeline');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureRecordTables(db);
    final repo = EncounterRepository(database: db);

    final dates = {
      'outpatient': '2026-11-01',
      'inpatient': '2026-11-02',
      'emergency': '2026-11-03',
    };
    for (final entry in dates.entries) {
      await repo.insert(
        date: entry.value,
        type: entry.key,
        chiefComplaint: '${entry.key} 主诉',
      );
    }

    final timeline = TimelineEventRepository(database: db);
    final added = await timeline.syncIncremental();
    expect(added, 3);

    final window = await timeline.window(months: 60);
    final types = [
      for (final e in [...window.recent, ...window.older]) e['type']
    ];
    expect(types.where((t) => t == 'encounter'), hasLength(3));

    // 再次同步不重复。
    expect(await timeline.syncIncremental(), 0);
  });
}
