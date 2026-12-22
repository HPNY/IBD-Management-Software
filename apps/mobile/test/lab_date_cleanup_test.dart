import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_date_cleanup.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

const _seedTime = '2024-01-01T00:00:00.000';

Future<void> _seedLab(
  Database db,
  String id,
  String date, {
  bool derived = true,
  String dateSource = '',
}) async {
  await db.insert('labs', {
    'id': id,
    'date': date,
    'hospital': '医院-$id',
    'source': 'pdf',
    'date_source': dateSource,
    'created_at': _seedTime,
  });
  if (!derived) return;
  await db.insert('lab_wide', {
    'lab_id': id,
    'date': date,
    'created_at': _seedTime,
    'unit_overrides_json': null,
  });
  await db.insert('timeline_events', {
    'id': 'tl_lab_$id',
    'type': 'lab',
    'at': date,
    'ref_id': 'lab:$id',
    'title': '检验 · 医院-$id',
    'subtitle': '来源 pdf',
    'payload': '{"hospital":"医院-$id","source":"pdf"}',
    'sort_weight': 50,
    'created_at': _seedTime,
  });
}

/// 夹具：1 条规范 + 4 条可归一（其中 1 条缺派生行）+ 4 条无法解析。
Future<void> _seedMixed(Database db) async {
  await _seedLab(db, 'lab-a-canonical', '2024-03-05', dateSource: 'report');
  await _seedLab(db, 'lab-b-slash', '2024/3/5', dateSource: 'report');
  await _seedLab(db, 'lab-c-dot', ' 2024.03.06 ');
  await _seedLab(db, 'lab-d-cn', '2024年3月7日');
  await _seedLab(db, 'lab-e-no-derived', '2024-03-08T08:30', derived: false);
  await _seedLab(db, 'lab-g-empty', '');
  await _seedLab(db, 'lab-h-yesterday', '昨天');
  await _seedLab(db, 'lab-i-feb30', '2024-02-30');
  await _seedLab(db, 'lab-j-month13', '2024-13-01');
  // 非检验事件与没有对应检验记录的孤儿事件，都不能被误改。
  await db.insert('timeline_events', {
    'id': 'tl_exam_x',
    'type': 'exam',
    'at': '2024/3/5',
    'ref_id': 'exam:x',
    'title': '检查 · 与检验无关',
    'subtitle': '',
    'payload': '{}',
    'sort_weight': 60,
    'created_at': _seedTime,
  });
  await db.insert('timeline_events', {
    'id': 'tl_lab_ghost',
    'type': 'lab',
    'at': '2024/3/5',
    'ref_id': 'lab:ghost',
    'title': '检验 · 孤儿事件',
    'subtitle': '',
    'payload': '{}',
    'sort_weight': 50,
    'created_at': _seedTime,
  });
  await db.insert('lab_items', {
    'id': 'item-b-1',
    'lab_id': 'lab-b-slash',
    'name_norm': '血红蛋白',
    'name_raw': '血红蛋白',
    'value': 135.0,
    'unit': 'g/L',
  });
}

/// 整库快照（labs / lab_items / lab_wide / timeline_events），用于证明未写入。
Future<Map<String, dynamic>> _snapshot(Database db) async {
  final raw = <String, dynamic>{
    'labs': await db.query('labs', orderBy: 'id ASC'),
    'lab_items': await db.query('lab_items', orderBy: 'id ASC'),
    'lab_wide': await db.query('lab_wide', orderBy: 'lab_id ASC'),
    'timeline_events': await db.query('timeline_events', orderBy: 'id ASC'),
  };
  return jsonDecode(jsonEncode(raw)) as Map<String, dynamic>;
}

Future<Map<String, Map<String, dynamic>>> _rowsById(
  Database db,
  String table,
  String key,
) async {
  final rows = await db.query(table, orderBy: '$key ASC');
  return {
    for (final row in rows) '${row[key]}': Map<String, dynamic>.from(row),
  };
}

void main() {
  group('U14 纯计划 planLabDateCleanup', () {
    test('按 normalizeLabDate 同口径分类：规范 / 可归一 / 无法解析，不改数据', () {
      final plan = planLabDateCleanup(const [
        {'id': 'c1', 'date': '2024-03-05'},
        {'id': 'n1', 'date': '2024/3/5'},
        {'id': 'n2', 'date': '2024.03.06'},
        {'id': 'n3', 'date': '2024年3月7日'},
        {'id': 'n4', 'date': ' 2024-03-08 '},
        {'id': 'n5', 'date': '2024-03-09T08:30:00'},
        {'id': 'u1', 'date': ''},
        {'id': 'u2', 'date': '昨天'},
        {'id': 'u3', 'date': '2024-02-30'},
        {'id': 'u4', 'date': '2024-13-01'},
        {'id': 'u5', 'date': '20240305'},
        {'id': 'u6', 'date': null},
      ]);
      expect(plan.total, 12);
      expect(plan.canonicalCount, 1);
      expect(plan.normalizeCount, 5);
      expect(plan.unparseableCount, 6);
      expect(plan.hasNormalizableChanges, isTrue);
      expect(
        {for (final e in plan.changes) e.labId: e.normalizedDate},
        {
          'n1': '2024-03-05',
          'n2': '2024-03-06',
          'n3': '2024-03-07',
          'n4': '2024-03-08',
          'n5': '2024-03-09',
        },
      );
      expect(
        {for (final e in plan.unparseable) e.labId: e.rawDate},
        {
          'u1': '',
          'u2': '昨天',
          'u3': '2024-02-30',
          'u4': '2024-13-01',
          'u5': '20240305',
          'u6': '',
        },
      );
      for (final e in plan.unparseable) {
        expect(e.normalizedDate, isNull);
      }
      // 再算一遍结果完全一致（纯函数、幂等）。
      final again = planLabDateCleanup(const [
        {'id': 'c1', 'date': '2024-03-05'},
        {'id': 'n1', 'date': '2024/3/5'},
        {'id': 'u1', 'date': ''},
      ]);
      expect(again.normalizeCount, 1);
      expect(again.changes.single.normalizedDate, '2024-03-05');
    });
  });

  group('U14 已入库检验日期清洗（真实 sqflite 测试库）', () {
    late Database db;
    late LabRepository repo;

    setUp(() async {
      db = await openTestDb('ibders_lab_date_cleanup');
      await _seedMixed(db);
      repo = LabRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('默认 dry-run：只列待归一/无法解析清单与计数，整库零改动', () async {
      final before = await _snapshot(db);
      final report = await repo.cleanupInvalidLabDates();

      expect(report.applied, isFalse);
      expect(report.isDryRun, isTrue);
      expect(report.total, 9);
      expect(report.canonicalBefore, 1);
      expect(report.normalizableBefore, 4);
      expect(report.unparseableBefore, 4);
      expect(report.updatedLabs, 0);
      expect(report.labWideRowsUpdated, 0);
      expect(report.timelineRowsUpdated, 0);
      expect(report.canonicalAfter, 1);
      expect(report.normalizableAfter, 4);
      expect(report.unparseableAfter, 4);
      expect(report.hasRemainingNormalizable, isTrue);
      expect(
        {for (final e in report.normalizedEntries) e.labId: e.normalizedDate},
        {
          'lab-b-slash': '2024-03-05',
          'lab-c-dot': '2024-03-06',
          'lab-d-cn': '2024-03-07',
          'lab-e-no-derived': '2024-03-08',
        },
      );
      expect(
        {for (final e in report.unparseableEntries) e.labId: e.rawDate},
        {
          'lab-g-empty': '',
          'lab-h-yesterday': '昨天',
          'lab-i-feb30': '2024-02-30',
          'lab-j-month13': '2024-13-01',
        },
      );
      final text = report.toReportText();
      expect(text, contains('dry-run，未修改任何数据'));
      expect(text, contains('检验记录总数：9'));
      expect(text, contains('清洗前：规范 1 / 可归一 4 / 无法解析 4'));
      expect(text, contains('本次实际更新：检验 0 条，宽表 0 条，时间轴 0 条'));
      expect(text, contains('待归一清单'));
      expect(text, contains('lab-b-slash: "2024/3/5" → "2024-03-05"'));
      expect(text, contains('无法解析、保持原样'));
      expect(text, contains('lab-h-yesterday: "昨天"'));
      expect(text, contains('lab-i-feb30: "2024-02-30"'));

      // 整库快照逐字节相同：dry-run 没有写 labs/lab_items/lab_wide/timeline。
      expect(await _snapshot(db), before);
      final labs = await _rowsById(db, 'labs', 'id');
      expect(labs['lab-b-slash']!['date'], '2024/3/5');
      expect(labs['lab-g-empty']!['date'], '');
    });

    test('apply：同事务归一 labs 并同步宽表/时间轴；无法解析保留；二次执行 0 变更', () async {
      final before = await _snapshot(db);
      final applied = await repo.cleanupInvalidLabDates(apply: true);

      expect(applied.applied, isTrue);
      expect(applied.total, 9);
      expect(applied.canonicalBefore, 1);
      expect(applied.normalizableBefore, 4);
      expect(applied.unparseableBefore, 4);
      // lab-e 没有派生行：检验更新 4 条，宽表/时间轴各更新 3 条且不报错。
      expect(applied.updatedLabs, 4);
      expect(applied.labWideRowsUpdated, 3);
      expect(applied.timelineRowsUpdated, 3);
      expect(applied.canonicalAfter, 5);
      expect(applied.normalizableAfter, 0);
      expect(applied.unparseableAfter, 4);
      expect(applied.hasRemainingNormalizable, isFalse);
      final text = applied.toReportText();
      expect(text, contains('执行结果（apply=true）'));
      expect(text, contains('清洗前：规范 1 / 可归一 4 / 无法解析 4'));
      expect(text, contains('本次实际更新：检验 4 条，宽表 3 条，时间轴 3 条'));
      expect(text, contains('清洗后：规范 5 / 可归一 0 / 无法解析 4'));
      expect(text, contains('已归一清单'));

      final labs = await _rowsById(db, 'labs', 'id');
      final wide = await _rowsById(db, 'lab_wide', 'lab_id');
      final events = await _rowsById(db, 'timeline_events', 'id');
      const expectedDates = {
        'lab-b-slash': '2024-03-05',
        'lab-c-dot': '2024-03-06',
        'lab-d-cn': '2024-03-07',
        'lab-e-no-derived': '2024-03-08',
      };
      for (final entry in expectedDates.entries) {
        final id = entry.key;
        final date = entry.value;
        expect(labs[id]!['date'], date, reason: '$id labs.date');
        if (id == 'lab-e-no-derived') {
          expect(wide.containsKey(id), isFalse);
          expect(events.containsKey('tl_lab_$id'), isFalse);
        } else {
          expect(wide[id]!['date'], date, reason: '$id lab_wide.date');
          expect(events['tl_lab_$id']!['at'], date, reason: '$id timeline.at');
        }
      }
      // 非日期字段、规范行、无法解析行及派生行均保持原值。
      expect(labs['lab-a-canonical']!['date'], '2024-03-05');
      expect(labs['lab-b-slash']!['hospital'], '医院-lab-b-slash');
      expect(labs['lab-b-slash']!['source'], 'pdf');
      expect(labs['lab-b-slash']!['date_source'], 'report');
      expect(labs['lab-b-slash']!['created_at'], _seedTime);
      for (final id in [
        'lab-g-empty',
        'lab-h-yesterday',
        'lab-i-feb30',
        'lab-j-month13',
      ]) {
        expect(labs[id]!['date'],
            before['labs'].firstWhere((r) => r['id'] == id)['date']);
        expect(wide[id]!['date'], labs[id]!['date'],
            reason: '$id 无法解析时派生表保持原样');
        expect(events['tl_lab_$id']!['at'], labs[id]!['date']);
      }
      // 非检验事件、孤儿事件、指标行完全不受影响。
      final beforeById = {
        for (final r in before['timeline_events'] as List) r['id']: r,
      };
      expect(events['tl_exam_x'], beforeById['tl_exam_x']);
      expect(events['tl_lab_ghost'], beforeById['tl_lab_ghost']);
      expect(events['tl_lab_lab-b-slash']!['title'], '检验 · 医院-lab-b-slash');
      expect(events['tl_lab_lab-b-slash']!['sort_weight'], 50);
      expect(events['tl_lab_lab-b-slash']!['created_at'], _seedTime);
      final afterFirst = await _snapshot(db);
      expect(afterFirst['lab_items'], before['lab_items']);
      expect(wide['lab-b-slash']!['created_at'], _seedTime);

      // 幂等：第二次 apply 0 更新、计数不变、整库快照与第一次执行后一致。
      final second = await repo.cleanupInvalidLabDates(apply: true);
      expect(second.updatedLabs, 0);
      expect(second.labWideRowsUpdated, 0);
      expect(second.timelineRowsUpdated, 0);
      expect(second.canonicalBefore, 5);
      expect(second.normalizableBefore, 0);
      expect(second.unparseableBefore, 4);
      expect(second.canonicalAfter, 5);
      expect(second.normalizableAfter, 0);
      expect(second.unparseableAfter, 4);
      expect(second.normalizedEntries, isEmpty);
      expect(second.unparseableEntries.length, 4);
      expect(second.toReportText(), contains('本次实际更新：检验 0 条，宽表 0 条，时间轴 0 条'));
      expect(await _snapshot(db), afterFirst);

      // 清洗后再 dry-run：已无待归一，无法解析仍列出。
      final dryAgain = await repo.cleanupInvalidLabDates();
      expect(dryAgain.applied, isFalse);
      expect(dryAgain.normalizableBefore, 0);
      expect(dryAgain.unparseableBefore, 4);
      expect(dryAgain.updatedLabs, 0);
      expect(await _snapshot(db), afterFirst);
    });
  });
}
