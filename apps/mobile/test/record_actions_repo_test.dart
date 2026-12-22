import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// task-26：为 B3（P1-4）新增的删除/撤销能力补自动化单测。
///
/// 覆盖 B3.md U3 自述的三条缺口 + 一条白名单断言：
/// 1. `MedicationRepository.deleteBlockers` —— 打卡 / 变更史 / 不良反应三类引用
///    各自单独造一次，任一类 >0 都必须拦住硬删；
/// 2. `MedicationRepository.deleteById` —— 删行 + 清开始/停药两条时间轴投影，
///    `deleteTimelineProjection` 在 `timeline_events` 表缺失时不抛异常；
/// 3. `MedicationRepository.restoreRow` —— 重复撤销幂等；
/// 4. `_RecordRepoBase.updateById` —— 非白名单列被丢弃（查库确认原值不变）。
///
/// 实现取舍（与 B3.md §5 一致，测试按此断言）：
/// - `deleteById` 本身**不做**守卫，守卫在调用方：先问 `deleteBlockers`；
/// - `restoreRow` 只写回源行，时间轴投影由时间轴层按源行重建，故不在此处补写。

const String _sqlMedications =
    'CREATE TABLE medications (id TEXT PRIMARY KEY, name TEXT NOT NULL, '
    'status TEXT NOT NULL, start_date TEXT NOT NULL, end_date TEXT, '
    'dose TEXT, note TEXT, created_at TEXT NOT NULL)';

int _dbSeq = 0;

/// 每个用例开一个独立的临时库文件：`inMemoryDatabasePath` 在 ffi 下会被复用，
/// 第二个用例建表时会撞 `table medications already exists`。
Future<Database> _openRaw() async {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  final path = p.join(
    await factory.getDatabasesPath(),
    'b3_repo_test_${DateTime.now().microsecondsSinceEpoch}_${_dbSeq++}.db',
  );
  await factory.deleteDatabase(path);
  final db = await factory.openDatabase(path);
  addTearDown(() => db.close());
  return db;
}

Future<Database> _openDb() async {
  final db = await _openRaw();
  await db.execute(_sqlMedications);
  await db.execute(
    'CREATE TABLE medication_checkins (id TEXT PRIMARY KEY, '
    'medication_id TEXT NOT NULL, checked_at TEXT)',
  );
  await db.execute(
    'CREATE TABLE medication_changes (id TEXT PRIMARY KEY, '
    'medication_id TEXT NOT NULL, changed_at TEXT)',
  );
  await db.execute(
    'CREATE TABLE adverse_events (id TEXT PRIMARY KEY, medication_id TEXT, '
    'title TEXT NOT NULL, severity TEXT NOT NULL, occurred_at TEXT NOT NULL, '
    'notes TEXT, created_at TEXT)',
  );
  await db.execute(
    'CREATE TABLE timeline_events (id TEXT PRIMARY KEY, ref_id TEXT, '
    'title TEXT, kind TEXT)',
  );
  await db.execute(
    'CREATE TABLE disease_events (id TEXT PRIMARY KEY, event_date TEXT NOT NULL, '
    'event_type TEXT, description TEXT, note TEXT, created_at TEXT)',
  );
  return db;
}

/// 只有 medications 一张表的库：用来证明「引用表不存在」不等于「删不掉」。
Future<Database> _openBareDb() async {
  final db = await _openRaw();
  await db.execute(_sqlMedications);
  return db;
}

Future<void> _seedMedication(Database db, String id) async {
  await db.insert('medications', {
    'id': id,
    'name': '美沙拉嗪',
    'status': 'active',
    'start_date': '2026-01-01',
    'dose': '1g qd',
    'created_at': '2026-01-01 08:00:00',
  });
}

Future<void> _seedProjection(Database db, String projectionId, String refId) async {
  await db.insert('timeline_events', {
    'id': projectionId,
    'ref_id': refId,
    'title': '投影',
    'kind': 'medication',
  });
}

void main() {
  group('1. deleteBlockers：三类下游引用各自单独验证（P2-B 守卫）', () {
    test('无任何下游引用 → 返回空列表，允许硬删', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      final blockers = await MedicationRepository(database: db).deleteBlockers('m1');
      expect(blockers, isEmpty);
    });

    test('① 只有服药打卡 → 拦住，且点名打卡条数', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await db.insert('medication_checkins', {
        'id': 'c1',
        'medication_id': 'm1',
        'checked_at': '2026-01-02 08:00:00',
      });
      final blockers = await MedicationRepository(database: db).deleteBlockers('m1');
      expect(blockers, hasLength(1));
      expect(blockers.single, contains('服药打卡'));
      expect(blockers.single, contains('1 条'));
    });

    test('② 只有用药变更史 → 拦住，且点名变更条数', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await db.insert('medication_changes', {
        'id': 'ch1',
        'medication_id': 'm1',
        'changed_at': '2026-02-01 09:00:00',
      });
      final blockers = await MedicationRepository(database: db).deleteBlockers('m1');
      expect(blockers, hasLength(1));
      expect(blockers.single, contains('用药变更史'));
      expect(blockers.single, contains('1 条'));
    });

    test('③ 只有不良反应记录 → 拦住，并点名级联删除风险', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await db.insert('adverse_events', {
        'id': 'a1',
        'medication_id': 'm1',
        'title': '皮疹',
        'severity': 'mild',
        'occurred_at': '2026-03-01',
      });
      final blockers = await MedicationRepository(database: db).deleteBlockers('m1');
      expect(blockers, hasLength(1));
      expect(blockers.single, contains('不良反应'));
      expect(blockers.single, contains('级联删除'));
    });

    test('三类引用同时存在 → 三条原因全部报出（不是只报第一条）', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await db.insert('medication_checkins', {'id': 'c1', 'medication_id': 'm1'});
      await db.insert('medication_changes', {'id': 'ch1', 'medication_id': 'm1'});
      await db.insert('adverse_events', {
        'id': 'a1',
        'medication_id': 'm1',
        'title': '皮疹',
        'severity': 'mild',
        'occurred_at': '2026-03-01',
      });
      final blockers = await MedicationRepository(database: db).deleteBlockers('m1');
      expect(blockers, hasLength(3));
    });

    test('引用表不存在（旧库）→ 不抛异常，且不误判为「有引用」', () async {
      final db = await _openBareDb();
      await _seedMedication(db, 'm1');
      final blockers = await MedicationRepository(database: db).deleteBlockers('m1');
      expect(blockers, isEmpty);
    });
  });

  group('2. deleteById：删行 + 清时间轴投影 + 表缺失不抛', () {
    test('删除成功 → 返回被删行快照，行确实没了', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      final snapshot = await MedicationRepository(database: db).deleteById('m1');
      expect(snapshot, isNotNull);
      expect(snapshot!['id'], 'm1');
      expect(snapshot['name'], '美沙拉嗪');
      expect(snapshot['status'], 'active');
      expect(await db.query('medications', where: 'id = ?', whereArgs: ['m1']), isEmpty);
    });

    test('开始/停药两条投影都消失，指向别的药的投影不动', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await _seedProjection(db, 'p_start', 'med_start:m1');
      await _seedProjection(db, 'p_end', 'med_end:m1');
      await _seedProjection(db, 'p_other', 'med_start:m2');
      await MedicationRepository(database: db).deleteById('m1');
      final left = await db.query('timeline_events');
      expect(left.map((r) => r['id']), ['p_other']);
    });

    test('不存在的 id → 返回 null，不抛异常', () async {
      final db = await _openDb();
      expect(await MedicationRepository(database: db).deleteById('nope'), isNull);
    });

    test('timeline_events 表不存在（旧库）→ 不抛异常，行照删', () async {
      final db = await _openBareDb();
      await _seedMedication(db, 'm1');
      final snapshot = await MedicationRepository(database: db).deleteById('m1');
      expect(snapshot?['id'], 'm1');
      expect(await db.query('medications'), isEmpty);
    });

    test('deleteTimelineProjection 在表缺失时是 no-op（不抛、不影响其它表）', () async {
      final db = await _openBareDb();
      await deleteTimelineProjection(db, 'med_start', 'm1');
      expect(await db.query('medications'), isEmpty);
    });
  });

  group('3. restoreRow：撤销幂等', () {
    test('删除→撤销→再撤销：不报唯一键冲突，库里只剩一行', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      final repo = MedicationRepository(database: db);
      final snapshot = await repo.deleteById('m1');
      expect(snapshot, isNotNull);
      await repo.restoreRow(snapshot!);
      await repo.restoreRow(snapshot);
      final rows = await db.query('medications', where: 'id = ?', whereArgs: ['m1']);
      expect(rows, hasLength(1));
      expect(rows.single['name'], '美沙拉嗪');
      expect(rows.single['start_date'], '2026-01-01');
    });

    test('撤销后原值可查回（status / end_date 不被清空）', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await db.update(
        'medications',
        {'status': 'stopped', 'end_date': '2026-06-01'},
        where: 'id = ?',
        whereArgs: ['m1'],
      );
      final repo = MedicationRepository(database: db);
      final snapshot = await repo.deleteById('m1');
      await repo.restoreRow(snapshot!);
      final rows = await db.query('medications', where: 'id = ?', whereArgs: ['m1']);
      expect(rows.single['status'], 'stopped');
      expect(rows.single['end_date'], '2026-06-01');
    });

    test('撤销后源行在；时间轴投影由时间轴层按源行重建（restoreRow 不补写投影）', () async {
      final db = await _openDb();
      await _seedMedication(db, 'm1');
      await _seedProjection(db, 'p_start', 'med_start:m1');
      final repo = MedicationRepository(database: db);
      final snapshot = await repo.deleteById('m1');
      await repo.restoreRow(snapshot!);
      expect(await db.query('medications'), hasLength(1));
      expect(await db.query('timeline_events'), isEmpty, reason: '投影由 TimelineRepository 派生，不在 restoreRow 里补写');
    });
  });

  group('4. updateById：editableColumns 白名单', () {
    test('非白名单列（created_at / id）被丢弃，白名单列生效', () async {
      final db = await _openDb();
      await db.insert('disease_events', {
        'id': 'd1',
        'event_date': '2026-07-01',
        'event_type': 'flare',
        'description': '确诊当日行肠镜',
        'created_at': '原始时间',
      });
      await DiseaseEventRepository(database: db).updateById('d1', {
        'description': '改过的描述',
        'created_at': '被篡改的时间',
        'id': 'd9',
      });
      final rows = await db.query('disease_events');
      expect(rows, hasLength(1));
      expect(rows.single['id'], 'd1', reason: 'id 不在白名单，不能被改');
      expect(rows.single['created_at'], '原始时间', reason: 'created_at 不在白名单，不能被改');
      expect(rows.single['description'], '改过的描述');
    });

    test('只有非白名单列 → 直接返回，不产生 UPDATE', () async {
      final db = await _openDb();
      await db.insert('disease_events', {
        'id': 'd1',
        'event_date': '2026-07-01',
        'description': '原文',
        'created_at': '原始时间',
      });
      await DiseaseEventRepository(database: db).updateById('d1', {'created_at': '篡改'});
      final rows = await db.query('disease_events', where: 'id = ?', whereArgs: ['d1']);
      expect(rows.single['created_at'], '原始时间');
      expect(rows.single['description'], '原文');
    });

    test('adverse_events 的 editableColumns 不含 medication_id（U4 裁定）', () {
      final repo = AdverseEventRepository();
      expect(repo.editableColumns, isNot(contains('medication_id')));
      expect(repo.editableColumns, contains('title'));
      expect(repo.editableColumns, contains('severity'));
      expect(repo.editableColumns, contains('occurred_at'));
    });
  });

  group('5. 记录类删除：投影同步清 + 可撤销', () {
    test('DiseaseEventRepository.deleteById 删行 + 删 disease: 投影，restoreRow 能写回', () async {
      final db = await _openDb();
      await db.insert('disease_events', {
        'id': 'd1',
        'event_date': '2026-07-01',
        'description': '确诊当日行肠镜',
        'created_at': '原始时间',
      });
      await _seedProjection(db, 'p1', 'disease:d1');
      await _seedProjection(db, 'p2', 'encounter:e9');
      final repo = DiseaseEventRepository(database: db);
      final snapshot = await repo.deleteById('d1');
      expect(snapshot?['description'], '确诊当日行肠镜');
      expect(await db.query('disease_events'), isEmpty);
      final left = await db.query('timeline_events');
      expect(left.map((r) => r['id']), ['p2'], reason: '只清自己的投影');
      await repo.restoreRow(snapshot!);
      expect(await db.query('disease_events'), hasLength(1));
    });
  });
}