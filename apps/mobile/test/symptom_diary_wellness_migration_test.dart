import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<List<String>> _columns(Database db, String table) async {
  final info = await db.rawQuery('PRAGMA table_info($table)');
  return info.map((r) => '${r['name']}').toList();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('v19→v20：四列补齐、旧行为 NULL、重复执行无变更', () async {
    final path = p.join(
      await databaseFactory.getDatabasesPath(),
      'ibders_sym_wellness_v20.db',
    );
    await databaseFactory.deleteDatabase(path);

    // 1) 手工建 v19 形态的 symptom_diaries（无四列）。
    var db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 19,
        onCreate: (d, _) async {
          await d.execute('''
            CREATE TABLE symptom_diaries (
              id TEXT PRIMARY KEY,
              date TEXT NOT NULL UNIQUE,
              pain_level INTEGER,
              diarrhea_count INTEGER,
              stool_type INTEGER,
              bloody_stool TEXT,
              bloating INTEGER,
              fatigue INTEGER,
              nausea INTEGER,
              overall_feeling TEXT,
              urgency INTEGER,
              mucus INTEGER,
              bowel_count INTEGER,
              oral_ulcer INTEGER,
              joint_pain INTEGER,
              joint_pain_site TEXT,
              custom_items TEXT,
              sleep_hours REAL,
              sleep_quality INTEGER,
              sleep_insomnia INTEGER,
              night_wakes INTEGER,
              stress_level INTEGER,
              stress_source TEXT,
              data_flags INTEGER NOT NULL DEFAULT 0
            )
          ''');
        },
      ),
    );
    await db.insert('symptom_diaries', {
      'id': 'sym-2026-01-01',
      'date': '2026-01-01',
      'pain_level': 3,
      'overall_feeling': '一般',
    });
    await db.close();

    // 2) 以 v20 打开，触发 onUpgrade。
    db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 20,
        onCreate: (d, v) async {},
        onUpgrade: (d, from, to) async {
          if (from < 20) {
            await LocalDb.instance.addSymptomWellnessColumns(d);
          }
        },
      ),
    );

    final cols = await _columns(db, 'symptom_diaries');
    for (final c in [
      'weight_kg',
      'fever_c',
      'flare_flag',
      'nocturnal_symptom',
    ]) {
      expect(cols, contains(c), reason: '缺少列 $c');
    }

    final rows = await db.query('symptom_diaries');
    expect(rows, hasLength(1));
    expect(rows.single['weight_kg'], isNull);
    expect(rows.single['fever_c'], isNull);
    expect(rows.single['flare_flag'], isNull);
    expect(rows.single['nocturnal_symptom'], isNull);
    expect(rows.single['pain_level'], 3);
    expect(rows.single['overall_feeling'], '一般');

    final before = await _columns(db, 'symptom_diaries');
    await LocalDb.instance.addSymptomWellnessColumns(db);
    expect(await _columns(db, 'symptom_diaries'), before);
    expect(await db.query('symptom_diaries'), hasLength(1));
    await db.close();
  });
}
