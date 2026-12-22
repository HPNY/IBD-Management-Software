import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/lab/parse_skill_stats.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  group('ParseAccuracy.label', () {
    test('无样本显示「暂无」，不显示 0%', () {
      expect(ParseAccuracy.none.label, '暂无');
      expect(ParseAccuracy.none.value, isNull);
      expect(ParseAccuracy.none.hasEnoughSamples, isFalse);
    });

    test('样本不足 5 条只提示样本数，不给百分比', () {
      const a = ParseAccuracy(totalItems: 3, untouchedItems: 3);
      expect(a.label, '样本不足（3/5）');
      expect(a.value, 1.0);
      expect(a.hasEnoughSamples, isFalse);
    });

    test('达到 5 条后显示百分比与样本量', () {
      expect(
        const ParseAccuracy(totalItems: 10, untouchedItems: 10).label,
        '100%（10 项样本）',
      );
      expect(
        const ParseAccuracy(totalItems: 50, untouchedItems: 48).label,
        '96%（50 项样本）',
      );
    });
  });

  test('engineKey：空引擎归一为 unknown', () {
    expect(ParseSkillStatsStore.engineKey(null), 'unknown');
    expect(ParseSkillStatsStore.engineKey('  '), 'unknown');
    expect(ParseSkillStatsStore.engineKey('skill'), 'skill');
  });

  group('ParseSkillStatsStore', () {
    test('累加样本并按 医院×类型×引擎 隔离', () async {
      final db = await openTestDb('ibders_parse_stats');
      addTearDown(() => db.close());

      expect(
        await ParseSkillStatsStore.load(
          db,
          hospital: 'A 院',
          reportType: 'IBD 核心',
          engine: 'ai',
        ),
        isNull,
      );

      await ParseSkillStatsStore.record(
        db,
        hospital: 'A 院',
        reportType: 'IBD 核心',
        engine: 'ai',
        totalItems: 3,
        untouchedItems: 2,
      );
      await ParseSkillStatsStore.record(
        db,
        hospital: 'A 院',
        reportType: 'IBD 核心',
        engine: 'ai',
        totalItems: 4,
        untouchedItems: 4,
      );
      final row = await ParseSkillStatsStore.load(
        db,
        hospital: 'A 院',
        reportType: 'IBD 核心',
        engine: 'ai',
      );
      expect(row, isNotNull);
      expect(row!.totalItems, 7);
      expect(row.untouchedItems, 6);
      expect(row.accuracy.label, '86%（7 项样本）');

      // 不同引擎/医院互不污染。
      expect(
        await ParseSkillStatsStore.load(
          db,
          hospital: 'A 院',
          reportType: 'IBD 核心',
          engine: 'skill',
        ),
        isNull,
      );
      expect((await ParseSkillStatsStore.list(db)).length, 1);
    });

    test('totalItems<=0 不写样本（避免空批次拉低准确率）', () async {
      final db = await openTestDb('ibders_parse_stats_empty');
      addTearDown(() => db.close());
      await ParseSkillStatsStore.record(
        db,
        hospital: 'A 院',
        reportType: 'IBD 核心',
        engine: 'ai',
        totalItems: 0,
        untouchedItems: 0,
      );
      expect((await ParseSkillStatsStore.list(db)), isEmpty);
    });
  });

  test('v13 → v14：旧 lab_items 无追溯列，迁移后旧数据保留且新列为空', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final path = p.join(
      await factory.getDatabasesPath(),
      'ibders_migration_v13_v14_test.db',
    );
    await factory.deleteDatabase(path);
    addTearDown(() => factory.deleteDatabase(path));

    // 手工建 v13 形态：lab_items 无 confidence/aliases_hit/source_pdf/corrected。
    var db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 13,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE labs (
              id TEXT PRIMARY KEY,
              date TEXT NOT NULL,
              hospital TEXT,
              source TEXT NOT NULL DEFAULT 'manual',
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE lab_items (
              id TEXT PRIMARY KEY,
              lab_id TEXT NOT NULL,
              name_norm TEXT NOT NULL,
              name_raw TEXT NOT NULL,
              value REAL,
              unit TEXT,
              ref_min REAL,
              ref_max REAL,
              flag TEXT,
              ref_source TEXT NOT NULL DEFAULT 'mapping',
              ref_text TEXT,
              value_text TEXT,
              value_operator TEXT NOT NULL DEFAULT '',
              value_qualitative INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.insert('labs', {
            'id': 'lab-1',
            'date': '2026-12-01',
            'source': 'ai',
            'created_at': '2026-12-01T00:00:00.000',
          });
          await db.insert('lab_items', {
            'id': 'item-1',
            'lab_id': 'lab-1',
            'name_norm': '超敏C反应蛋白',
            'name_raw': 'hs-CRP',
            'value': 8.2,
            'unit': 'mg/L',
            'ref_max': 5.0,
          });
        },
      ),
    );
    await db.close();

    // 重新打开并触发 v14 迁移（addLabTraceColumns）。
    db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 14,
        onUpgrade: (db, from, to) async {
          if (from < 14) await LocalDb.instance.addLabTraceColumns(db);
        },
      ),
    );
    addTearDown(() => db.close());

    final cols = await db.rawQuery('PRAGMA table_info(lab_items)');
    final names = cols.map((c) => c['name']).toSet();
    expect(
        names,
        containsAll(<String>[
          'confidence',
          'aliases_hit',
          'source_pdf',
          'corrected',
        ]));

    final rows = await db.query('lab_items');
    expect(rows, hasLength(1));
    expect(rows.first['value'], 8.2);
    expect(rows.first['confidence'], isNull);
    expect(rows.first['aliases_hit'], isNull);
    expect(rows.first['source_pdf'], isNull);
    expect(rows.first['corrected'], 0);

    final stats = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='parse_skill_stats'",
    );
    expect(stats, hasLength(1));

    // 幂等：重复调用不报错、不重复加列。
    await LocalDb.instance.addLabTraceColumns(db);
    final again = await db.rawQuery('PRAGMA table_info(lab_items)');
    expect(again.length, cols.length);
  });
}
