import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// V13-18：v18→v19 exams 增报告索引与服务端同步列（幂等，旧行留空）。
void main() {
  test('v18→v19：exams 增 report_path/server_id/synced_at，旧数据不丢不臆造', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final path = p.join(
      await factory.getDatabasesPath(),
      'ibders_exam_sync_v19.db',
    );
    await factory.deleteDatabase(path);
    var db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 18,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE exams (
              id TEXT PRIMARY KEY,
              date TEXT NOT NULL,
              type TEXT NOT NULL,
              type_code TEXT NOT NULL DEFAULT '',
              body_part TEXT,
              findings TEXT,
              diagnosis TEXT,
              score TEXT,
              score_type TEXT NOT NULL DEFAULT '',
              score_value REAL,
              score_raw TEXT,
              score_table_version TEXT,
              comparison TEXT,
              created_at TEXT NOT NULL
            )
          ''');
          await db.insert('exams', {
            'id': 'old-1',
            'date': '2026-11-01',
            'type': '肠镜',
            'type_code': 'colonoscopy',
            'findings': '回肠末端充血',
            'score_type': 'SES-CD',
            'score_value': 12.0,
            'score_raw': 'SES-CD 12',
            'created_at': '2026-11-01T00:00:00.000',
          });
        },
      ),
    );
    await db.close();

    db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 19,
        onUpgrade: (db, from, to) async {
          if (from < 19) {
            await LocalDb.instance.addExamSyncColumns(db);
          }
        },
      ),
    );

    final info = await db.rawQuery('PRAGMA table_info(exams)');
    final columns = info.map((e) => e['name']).toSet();
    expect(columns,
        containsAll(<String>['report_path', 'server_id', 'synced_at']));

    // 旧行三列留空（不臆造索引、不伪造同步状态），既有字段逐字保留。
    final row =
        (await db.query('exams', where: 'id = ?', whereArgs: ['old-1'])).single;
    expect(row['findings'], '回肠末端充血');
    expect(row['score_raw'], 'SES-CD 12');
    expect(row['report_path'], isNull);
    expect(row['server_id'], isNull);
    expect(row['synced_at'], isNull);

    // 写入新列后可读、可更新，说明列类型可用。
    await db.update(
      'exams',
      {
        'report_path': 'exams/2026-11-01/a.pdf',
        'server_id': 'srv-1',
        'synced_at': '2026-12-21T00:00:00.000',
      },
      where: 'id = ?',
      whereArgs: ['old-1'],
    );
    final updated =
        (await db.query('exams', where: 'id = ?', whereArgs: ['old-1'])).single;
    expect(updated['report_path'], 'exams/2026-11-01/a.pdf');
    expect(updated['server_id'], 'srv-1');

    // 幂等：重复调用不报错、列数不变。
    final before = (await db.rawQuery('PRAGMA table_info(exams)')).length;
    await LocalDb.instance.addExamSyncColumns(db);
    final after = (await db.rawQuery('PRAGMA table_info(exams)')).length;
    expect(after, before);

    await db.close();
    await factory.deleteDatabase(path);
  });
}
