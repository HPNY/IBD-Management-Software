import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_event.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('appendTimelineEvent 幂等：同一 (type, ref_id) 只留一条', () async {
    final db = await openTestDb('ibders_timeline_append');
    addTearDown(() => db.close());
    final first = await appendTimelineEvent(
      db,
      type: TimelineEventType.lab,
      at: '2026-01-05',
      refId: 'lab:L1',
      title: '检验 · 门诊',
    );
    final second = await appendTimelineEvent(
      db,
      type: TimelineEventType.lab,
      at: '2026-01-05',
      refId: 'lab:L1',
      title: '检验 · 门诊',
    );
    expect(first, isTrue);
    expect(second, isFalse);
    expect(await db.query('timeline_events'), hasLength(1));
    // 同一 ref_id 不同类型是两件事，允许各一条。
    final other = await appendTimelineEvent(
      db,
      type: TimelineEventType.exam,
      at: '2026-01-05',
      refId: 'lab:L1',
      title: '检查',
    );
    expect(other, isTrue);
    expect(await db.query('timeline_events'), hasLength(2));
  });

  test('窗口：近 12 个月与历史分组、按权重排序、类型过滤', () async {
    final db = await openTestDb('ibders_timeline_window');
    addTearDown(() => db.close());
    final repo = TimelineEventRepository(database: db);
    final now = DateTime(2026, 12, 20);
    for (final e in [
      (TimelineEventType.lab, '2026-12-19', 'L1'),
      (TimelineEventType.injection, '2026-12-19', 'I1'),
      (TimelineEventType.exam, '2025-11-01', 'E1'),
    ]) {
      await appendTimelineEvent(
        db,
        type: e.$1,
        at: e.$2,
        refId: e.$3,
        title: e.$3,
      );
    }
    final win = await repo.window(now: now);
    expect(win.recent.map((e) => e['ref_id']), ['I1', 'L1']);
    expect(win.older.map((e) => e['ref_id']), ['E1']);
    expect(win.cutoff, '2025-12-20');

    final labOnly = await repo.window(type: TimelineEventType.lab, now: now);
    expect(labOnly.recent.map((e) => e['ref_id']), ['L1']);
    expect(labOnly.older, isEmpty);

    final count = await repo.count();
    expect(count, 3);
    expect(await repo.count(type: TimelineEventType.injection), 1);
  });

  test('olderPage 游标分页：顺序与 window 一致、不重不漏', () async {
    final db = await openTestDb('ibders_timeline_older_page');
    addTearDown(() => db.close());
    final repo = TimelineEventRepository(database: db);
    final now = DateTime(2026, 12, 20);
    // 同一日期同日多条：权重不同 + 同权重同日期（靠 id 兜底）。
    final rows = <(TimelineEventType, String, String)>[
      (TimelineEventType.lab, '2025-01-10', 'O-lab-1'),
      (TimelineEventType.injection, '2025-01-10', 'O-inj-1'),
      (TimelineEventType.lab, '2025-01-10', 'O-lab-2'),
      (TimelineEventType.exam, '2024-06-01', 'O-exam-1'),
      (TimelineEventType.symptom, '2024-06-01', 'O-sym-1'),
      (TimelineEventType.psych, '2024-06-01', 'O-psy-1'),
      (TimelineEventType.nutrition, '2024-01-02', 'O-nut-1'),
      (TimelineEventType.lab, '2026-11-01', 'R-lab'),
    ];
    for (final r in rows) {
      await appendTimelineEvent(
        db,
        type: r.$1,
        at: r.$2,
        refId: r.$3,
        title: r.$3,
      );
    }

    final win = await repo.window(now: now);
    // 同日按权重：注射(80) > 检验(50)；同权重同日按 id 兜底。
    expect(win.older.map((e) => e['ref_id']), [
      'O-inj-1',
      'O-lab-1',
      'O-lab-2',
      'O-exam-1',
      'O-sym-1',
      'O-psy-1',
      'O-nut-1',
    ]);

    // 每页 3 条，逐页取完，顺序与 window 完全一致。
    final loaded = <String>[];
    TimelineCursor? cursor;
    var pages = 0;
    var hasMore = true;
    while (hasMore) {
      final page = await repo.olderPage(
        limit: 3,
        cursor: cursor,
        now: now,
      );
      pages++;
      expect(page.rows.length, lessThanOrEqualTo(3));
      loaded.addAll(page.rows.map((r) => '${r['ref_id']}'));
      hasMore = page.hasMore;
      if (hasMore) cursor = TimelineCursor.fromRow(page.rows.last);
    }
    expect(pages, 3);
    expect(loaded, win.older.map((e) => e['ref_id']).toList());
    expect(loaded.toSet().length, loaded.length);

    // 类型过滤后仍按游标分页，且不会串入其他类型。
    final labPage = await repo.olderPage(
      limit: 10,
      type: TimelineEventType.lab,
      now: now,
    );
    expect(labPage.rows.map((r) => r['ref_id']), ['O-lab-1', 'O-lab-2']);
    expect(labPage.hasMore, isFalse);
  });

  test('syncIncremental 从源表补齐、重复调用不新增', () async {
    final db = await openTestDb('ibders_timeline_sync');
    addTearDown(() => db.close());
    await db.insert('labs', {
      'id': 'LAB1',
      'date': '2026-05-05',
      'hospital': '门诊',
      'source': 'manual',
      'created_at': '2026-05-05T00:00:00.000',
    });
    await db.insert('medications', {
      'id': 'MED1',
      'drug_name': '乌司奴单抗',
      'dosage': '90mg',
      'frequency': '每 12 周',
      'route': '皮下',
      'start_date': '2026-04-01',
      'end_date': '2026-06-01',
      'status': 'stopped',
      'reason': '换药',
    });
    await db.insert('encounters', {
      'id': 'ENC1',
      'visit_date': '2026-03-03',
      'encounter_type': 'inpatient',
      'facility': '本院',
      'department': '消化科',
      'created_at': '2026-03-03T00:00:00.000',
    });
    await db.insert('immunizations', {
      'id': 'IMM1',
      'record_date': '2026-02-02',
      'category': 'screening',
      'item': '结核筛查',
      'created_at': '2026-02-02T00:00:00.000',
    });
    await db.insert('nutrition_records', {
      'id': 'NUT1',
      'record_date': '2026-01-01',
      'weight_kg': 61.5,
      'created_at': '2026-01-01T00:00:00.000',
    });
    await db.insert('psych_checks', {
      'id': 'PSY1',
      'check_date': '2026-01-02',
      'phq2': 1,
      'gad2': 2,
      'created_at': '2026-01-02T00:00:00.000',
    });

    final repo = TimelineEventRepository(database: db);
    final added = await repo.syncIncremental();
    expect(
        added, 7); // labs1 + med start/end2 + encounter1 + imm1 + nut1 + psych1
    expect(await repo.count(), 7);
    expect(await repo.syncIncremental(), 0);
    expect(await repo.count(), 7);

    final win = await repo.window(now: DateTime(2026, 12, 20));
    final types = win.recent
        .map((e) => timelineEventTypeFromCode('${e['type']}'))
        .toSet();
    expect(
        types,
        containsAll([
          TimelineEventType.lab,
          TimelineEventType.medicationChange,
          TimelineEventType.encounter,
          TimelineEventType.immunization,
          TimelineEventType.nutrition,
          TimelineEventType.psych,
        ]));

    // 整节重建：清空后全量重算，条数不变（不产生重复）。
    expect(await repo.rebuild(), 7);
    expect(await repo.count(), 7);
    await repo.clear();
    expect(await repo.count(), 0);
  });

  test('写入检验/检查/注射/用药变更时同步进时间轴', () async {
    final db = await openTestDb('ibders_timeline_hooks');
    addTearDown(() => db.close());
    final labRepo = LabRepository(database: db);
    final examRepo = ExamRepository(database: db);
    final injRepo = InjectionRepository(database: db);
    final changeRepo = MedicationChangeRepository(database: db);

    await labRepo.insert(
      date: '2026-07-07',
      hospital: '本院',
      items: [
        {'nameNorm': '超敏C反应蛋白', 'value': 6.0, 'unit': 'mg/L'},
      ],
    );
    await examRepo.insert(date: '2026-07-08', type: '肠镜');
    await injRepo.insertMany([
      {
        'id': 'INJ1',
        'drug': '乌司奴单抗',
        'plannedDate': '2026-07-09',
        'actualDate': '2026-07-09',
        'phase': '维持',
        'dose': '90mg',
        'route': '皮下',
        'weekNumber': 52,
      },
    ]);
    await changeRepo.insert(
      date: '2026-07-10',
      drug: '乌司奴单抗',
      changeType: 'dose_change',
      before: '90mg',
      after: '90mg q4w',
    );

    final repo = TimelineEventRepository(database: db);
    final rows = await repo.all();
    final refIds = rows.map((e) => '${e['ref_id']}').toSet();
    expect(refIds.any((r) => r.startsWith('lab:')), isTrue);
    expect(refIds.any((r) => r.startsWith('exam:')), isTrue);
    expect(refIds, contains('injection:INJ1'));
    expect(refIds.any((r) => r.startsWith('med_change:')), isTrue);
    expect(rows.where((e) => '${e['type']}' == 'medication_change').length, 1);

    // 同一批记录再写一次（不同 id）应各自成行，不互相覆盖。
    await labRepo.insert(
      date: '2026-07-07',
      hospital: '本院',
      items: [
        {'nameNorm': '超敏C反应蛋白', 'value': 7.0, 'unit': 'mg/L'},
      ],
    );
    expect(await repo.count(), 5);
  });

  test('v23→v24 迁移：建 timeline_events 且既有数据不动', () async {
    final path =
        '${await databaseFactoryFfi.getDatabasesPath()}/ibders_timeline_mig.db';
    await databaseFactoryFfi.deleteDatabase(path);
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 23,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE medications (
              id TEXT PRIMARY KEY,
              drug_name TEXT NOT NULL,
              dosage TEXT NOT NULL,
              frequency TEXT NOT NULL,
              route TEXT NOT NULL,
              start_date TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'active'
            )
          ''');
          await db.insert('medications', {
            'id': 'M1',
            'drug_name': '美沙拉嗪',
            'dosage': '1g',
            'frequency': '每日两次',
            'route': '口服',
            'start_date': '2025-01-01',
          });
        },
      ),
    );
    await db.close();

    // 以 version 24 打开，触发与 LocalDb 相同的建表逻辑。
    final upgraded = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 24,
        onUpgrade: (db, from, to) async {
          if (from < 24) {
            await LocalDb.instance.ensureTimelineEventTable(db);
          }
        },
      ),
    );
    addTearDown(() => upgraded.close());
    final cols = await upgraded.rawQuery('PRAGMA table_info(timeline_events)');
    expect(
      cols.map((c) => c['name']),
      containsAll(['type', 'at', 'ref_id', 'sort_weight']),
    );
    expect((await upgraded.query('medications')).first['drug_name'], '美沙拉嗪');
    // 幂等：重复调用列数不变。
    await LocalDb.instance.ensureTimelineEventTable(upgraded);
    final cols2 = await upgraded.rawQuery('PRAGMA table_info(timeline_events)');
    expect(cols2.length, cols.length);
    await databaseFactoryFfi.deleteDatabase(path);
  });
}
