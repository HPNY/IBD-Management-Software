import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('补录只改四项，该日已有的腹痛/排便/睡眠列原样保留', () async {
    final db = await openTestDb('ibders_backfill_preserve');
    addTearDown(() => db.close());
    final repo = SymptomRepository(database: db);

    await repo.upsert(
      date: '2026-12-20',
      painLevel: 6,
      diarrheaCount: 4,
      stoolType: 6,
      bloodyStool: 'trace',
      bowelCount: 4,
      nausea: true,
      overallFeeling: 'worse',
      sleepHours: 5.5,
      nightWakes: 3,
      stressLevel: 8,
      weightKg: 60,
      feverC: 36.8,
    );

    await repo.upsertWellness(
      date: '2026-12-20',
      weightKg: 58.5,
      weightTouched: true,
      feverC: 39.2,
      feverTouched: true,
      flareFlag: true,
      flareTouched: true,
    );

    final row = (await repo.getByDate('2026-12-20'))!;
    // 四项按补录值更新
    expect(row['weight_kg'], 58.5);
    expect(row['fever_c'], 39.2);
    expect(row['flare_flag'], 1);
    expect(row['nocturnal_symptom'], isNull);
    // 其他列一字未动
    expect(row['pain_level'], 6);
    expect(row['diarrhea_count'], 4);
    expect(row['stool_type'], 6);
    expect(row['bloody_stool'], 'trace');
    expect(row['bowel_count'], 4);
    expect(row['nausea'], 1);
    expect(row['overall_feeling'], 'worse');
    expect(row['sleep_hours'], 5.5);
    expect(row['night_wakes'], 3);
    expect(row['stress_level'], 8);
  });

  test('该日没有记录时补录只新建四项，其余为 NULL', () async {
    final db = await openTestDb('ibders_backfill_new');
    addTearDown(() => db.close());
    final repo = SymptomRepository(database: db);

    await repo.upsertWellness(
      date: '2026-12-18',
      weightKg: 57,
      weightTouched: true,
      nocturnalSymptom: true,
      nocturnalTouched: true,
    );

    final rows = await repo.listAll();
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row['date'], '2026-12-18');
    expect(row['weight_kg'], 57);
    expect(row['nocturnal_symptom'], 1);
    expect(row['fever_c'], isNull);
    expect(row['flare_flag'], isNull);
    expect(row['pain_level'], isNull);
    expect(row['diarrhea_count'], isNull);
  });

  test('未触碰的字段保持原值，触碰后可清空', () async {
    final db = await openTestDb('ibders_backfill_touch');
    addTearDown(() => db.close());
    final repo = SymptomRepository(database: db);

    await repo.upsertWellness(
      date: '2026-12-17',
      weightKg: 61,
      weightTouched: true,
      feverC: 37,
      feverTouched: true,
      flareFlag: false,
      flareTouched: true,
    );

    // 只补录夜间症状，体重/体温/急性加重保持原值
    await repo.upsertWellness(
      date: '2026-12-17',
      nocturnalSymptom: false,
      nocturnalTouched: true,
    );
    var row = (await repo.getByDate('2026-12-17'))!;
    expect(row['weight_kg'], 61);
    expect(row['fever_c'], 37);
    expect(row['flare_flag'], 0);
    expect(row['nocturnal_symptom'], 0);

    // 显式清空体温与体重
    await repo.upsertWellness(
      date: '2026-12-17',
      weightTouched: true,
      feverTouched: true,
    );
    row = (await repo.getByDate('2026-12-17'))!;
    expect(row['weight_kg'], isNull);
    expect(row['fever_c'], isNull);
    expect(row['nocturnal_symptom'], 0);
  });

  test('同一天重复补录不新增行（date 唯一）', () async {
    final db = await openTestDb('ibders_backfill_unique');
    addTearDown(() => db.close());
    final repo = SymptomRepository(database: db);

    for (final w in [60.0, 59.0, 58.0]) {
      await repo.upsertWellness(
        date: '2026-12-16',
        weightKg: w,
        weightTouched: true,
      );
    }
    final rows = await repo.listAll();
    expect(rows, hasLength(1));
    expect(rows.single['weight_kg'], 58.0);
  });
}
