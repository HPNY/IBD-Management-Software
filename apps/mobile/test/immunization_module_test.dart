import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';

import 'support/test_db.dart';

void main() {
  test('疫苗与筛查各写 1 条并可分类读出', () async {
    final db = await openTestDb('ibders_immunization_module');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureRecordTables(db);
    final repo = ImmunizationRepository(database: db);

    await repo.insert(
      date: '2026-10-08',
      category: 'vaccine',
      item: '流感疫苗',
      doseNo: 1,
      result: '已完成',
    );
    await repo.insert(
      date: '2026-09-01',
      category: 'screening',
      item: '结核筛查',
      result: '阴性',
      note: '  ', // 空白不应写成空串
    );

    expect(await repo.listAll(), hasLength(2));
    expect(await repo.listAll(category: 'vaccine'), hasLength(1));
    expect(await repo.listAll(category: 'screening'), hasLength(1));
    // 未知类别返回空，不能静默退化成「全部」。
    expect(await repo.listAll(category: 'antibody'), isEmpty);

    final rows = await repo.listAll();
    final screening = rows.firstWhere((r) => r['category'] == 'screening');
    expect(screening['dose_no'], isNull);
    expect(screening['result'], '阴性');
    expect(screening['note'], isNull);
  });

  test('接种与筛查自动进入时间轴（增量补齐）', () async {
    final db = await openTestDb('ibders_immunization_timeline');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureRecordTables(db);
    final repo = ImmunizationRepository(database: db);

    await repo.insert(
      date: '2026-10-08',
      category: 'vaccine',
      item: '流感疫苗',
      doseNo: 1,
    );
    await repo.insert(
      date: '2026-09-01',
      category: 'screening',
      item: '结核筛查',
    );

    final timeline = TimelineEventRepository(database: db);
    expect(await timeline.syncIncremental(), 2);

    final window = await timeline.window(months: 60);
    final types = [
      for (final e in [...window.recent, ...window.older]) e['type']
    ];
    expect(types.where((t) => t == 'immunization'), hasLength(2));

    expect(await timeline.syncIncremental(), 0);
  });
}
