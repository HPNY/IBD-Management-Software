import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/nutrition_facts.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'support/test_db.dart';

void main() {
  test('身高体重落库且 BMI 是派生列，记录按日期倒序', () async {
    final db = await openTestDb('ibd_nutrition_module');
    final repo = NutritionRepository(database: db);

    await repo.insert(
      date: '2026-11-01',
      weightKg: 60,
      heightCm: 175,
      specialDiet: '低渣饮食',
      dietStart: '2026-11-01',
    );
    await repo.insert(date: '2026-12-21', weightKg: 58, heightCm: 175);

    final rows = await repo.listAll();
    expect(rows, hasLength(2));
    expect('${rows.first['record_date']}', '2026-12-21');
    expect('${rows.last['record_date']}', '2026-11-01');

    final first = rows.first;
    expect(first['height_cm'], 175);
    expect(first['bmi'], closeTo(18.938, 0.01));
    expect(bmiOfRow(first), closeTo(18.938, 0.01));
    // 旧数据兜底：只有 bmi 列、没有身高体重时按落库值展示。
    expect(bmiOfRow({'bmi': 24.0}), 24.0);
    await db.close();
  });

  test('营养检验不双写：表里没有检验列，也没有营养检验表', () async {
    final db = await openTestDb('ibd_nutrition_no_dup');
    final cols = await db.rawQuery('PRAGMA table_info(nutrition_records)');
    final names = cols.map((c) => '${c['name']}').toSet();

    expect(
      names.containsAll(
          ['record_date', 'weight_kg', 'height_cm', 'bmi', 'special_diet']),
      isTrue,
    );
    for (final banned in [
      'crp',
      'albumin',
      'ferritin',
      'value',
      'value_text'
    ]) {
      expect(names.contains(banned), isFalse,
          reason: 'nutrition_records 不应有 $banned 列');
    }
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%nutrition%'",
    );
    expect(tables.map((t) => '${t['name']}').toList(), ['nutrition_records']);
    await db.close();
  });

  test('v27→v28：补 height_cm 列，旧行与既有列不动', () async {
    final db = await openTestDb('ibd_nutrition_v28');
    await db.execute('DROP TABLE nutrition_records');
    await db.execute('''
      CREATE TABLE nutrition_records (
        id TEXT PRIMARY KEY,
        record_date TEXT NOT NULL,
        weight_kg REAL,
        bmi REAL,
        special_diet TEXT,
        diet_start TEXT,
        diet_end TEXT,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.insert('nutrition_records', {
      'id': 'old-1',
      'record_date': '2026-01-01',
      'weight_kg': 62,
      'bmi': 20.2,
      'created_at': '2026-01-01T00:00:00.000',
    });

    await LocalDb.instance.addNutritionHeightColumn(db);
    final cols = await db.rawQuery('PRAGMA table_info(nutrition_records)');
    expect(cols.map((c) => '${c['name']}').toList(), contains('height_cm'));

    final old = (await db.query('nutrition_records')).single;
    expect(old['height_cm'], isNull);
    expect(old['weight_kg'], 62);
    expect(old['bmi'], 20.2);
    expect(bmiOfRow(old), 20.2); // 缺身高体重信息时按落库值

    // 幂等：重复调用列数不变。
    final before = cols.length;
    await LocalDb.instance.addNutritionHeightColumn(db);
    final after = await db.rawQuery('PRAGMA table_info(nutrition_records)');
    expect(after.length, before);
    await db.close();
  });
}
