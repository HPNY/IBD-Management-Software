import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/exam/exam_type.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('v15→v16：exams 补 type_code，按原 type 回填且原值不动', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final path = p.join(
      await factory.getDatabasesPath(),
      'ibders_exam_type_v16.db',
    );
    await factory.deleteDatabase(path);
    var db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 15,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE exams (
              id TEXT PRIMARY KEY,
              date TEXT NOT NULL,
              type TEXT NOT NULL,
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
          Future<void> seed(String id, String type) => db.insert('exams', {
                'id': id,
                'date': '2026-12-01',
                'type': type,
                'created_at': '2026-12-01T00:00:00.000',
              });
          await seed('a', '肠镜');
          await seed('b', 'CT');
          await seed('c', 'X光');
          await seed('d', 'CT小肠造影');
          await seed('e', '腹部超声');
          await seed('f', '胶囊内镜');
          await seed('g', '');
        },
      ),
    );
    await db.close();

    db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 16,
        onUpgrade: (db, from, to) async {
          if (from < 16) await LocalDb.instance.addExamTypeCodeColumn(db);
        },
      ),
    );
    addTearDown(() => db.close());

    final cols = (await db.rawQuery('PRAGMA table_info(exams)'))
        .map((c) => '${c['name']}')
        .toSet();
    expect(cols, contains('type_code'));

    final rows = await db.query('exams', orderBy: 'id');
    final byId = {for (final r in rows) '${r['id']}': r};

    // 六值回填正确，type 原值一字未改（原值留档可查）。
    expect(byId['a']!['type_code'], 'colonoscopy');
    expect(byId['b']!['type_code'], 'other');
    expect(byId['c']!['type_code'], 'other');
    expect(byId['d']!['type_code'], 'cte');
    expect(byId['e']!['type_code'], 'ultrasound');
    expect(byId['f']!['type_code'], 'other');
    expect(byId['g']!['type_code'], 'other');
    expect(byId['b']!['type'], 'CT');
    expect(byId['c']!['type'], 'X光');
    expect(byId['d']!['type'], 'CT小肠造影');
    expect(byId['f']!['type'], '胶囊内镜');

    // 迁移后按六值分组，总数守恒且无「未知」。
    final counts = countByExamType(rows);
    expect(counts.values.reduce((a, b) => a + b), rows.length);
    expect(counts.length, 6);
    expect(examTypeDisplayOfRow(byId['d']!), 'CT小肠造影（CTE）');

    // 幂等：重复调用不报错、列数不变、回填结果稳定。
    await LocalDb.instance.addExamTypeCodeColumn(db);
    final after = await db.rawQuery('PRAGMA table_info(exams)');
    expect(after.length, cols.length);
    final again = await db.query('exams', columns: ['id', 'type_code']);
    expect(
      {for (final r in again) '${r['id']}': r['type_code']},
      {for (final r in rows) '${r['id']}': r['type_code']},
    );
  });
}
