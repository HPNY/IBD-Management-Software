import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_date.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

/// V13-24：v24→v25 labs 增 date_source（幂等，旧行留空=来源未记录）。
void main() {
  test('v24→v25：labs 增 date_source，旧行留空、幂等', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final path = p.join(
      await factory.getDatabasesPath(),
      'ibders_lab_date_source_v25.db',
    );
    await factory.deleteDatabase(path);
    var db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 24,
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
          await db.insert('labs', {
            'id': 'old-lab-1',
            'date': '2026-11-01',
            'hospital': '某三甲医院A',
            'source': 'ai',
            'created_at': '2026-11-01T00:00:00.000',
          });
        },
      ),
    );
    await db.close();

    db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 25,
        onUpgrade: (db, from, to) async {
          if (from < 25) {
            await LocalDb.instance.addLabDateSourceColumn(db);
          }
        },
      ),
    );

    final columns = (await db.rawQuery('PRAGMA table_info(labs)'))
        .map((e) => e['name'])
        .toSet();
    expect(columns, contains('date_source'));

    // 旧行来源留空（不臆造成「手工录入」），既有字段逐字保留。
    final old =
        (await db.query('labs', where: 'id = ?', whereArgs: ['old-lab-1']))
            .single;
    expect(old['hospital'], '某三甲医院A');
    expect(old['date'], '2026-11-01');
    expect(old['date_source'], '');
    expect(labDateSourceLabel('${old['date_source']}'), '未记录');

    // 幂等：重复调用列数不变。
    final before = (await db.rawQuery('PRAGMA table_info(labs)')).length;
    await LocalDb.instance.addLabDateSourceColumn(db);
    final after = (await db.rawQuery('PRAGMA table_info(labs)')).length;
    expect(after, before);

    await db.close();
    await factory.deleteDatabase(path);
  });

  test('LabRepository.setDateSource 写入并可读回，来源为空不写', () async {
    final db = await openTestDb('ibders_lab_date_source_repo');
    addTearDown(() async {
      await db.close();
      await databaseFactoryFfi.deleteDatabase(
        p.join(await databaseFactoryFfi.getDatabasesPath(),
            'ibders_lab_date_source_repo.db'),
      );
    });
    final repo = LabRepository(database: db);

    final id = await repo.insert(
      date: '2024-03-05',
      hospital: '某三甲医院A',
      items: const [
        {'nameNorm': '超敏C反应蛋白', 'valueText': '3.1'},
      ],
    );

    // 默认未记录（新列 NOT NULL DEFAULT ''）。
    var row = (await db.query('labs', where: 'id = ?', whereArgs: [id])).single;
    expect(row['date_source'], '');

    await repo.setDateSource(id, LabDateSource.sample.code);
    row = (await db.query('labs', where: 'id = ?', whereArgs: [id])).single;
    expect(row['date_source'], 'sample');

    await repo.setDateSource(id, LabDateSource.filename.code);
    row = (await db.query('labs', where: 'id = ?', whereArgs: [id])).single;
    expect(row['date_source'], 'filename');

    // 空来源不写（避免把已有来源擦成空）。
    await repo.setDateSource(id, '  ');
    row = (await db.query('labs', where: 'id = ?', whereArgs: [id])).single;
    expect(row['date_source'], 'filename');
  });
}
