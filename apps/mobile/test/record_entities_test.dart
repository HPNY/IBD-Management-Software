import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('实体口径：就诊三值、疫苗/筛查两类、未知不猜', () {
    expect(kEncounterTypes.length, 3);
    expect(kEncounterTypes.map((e) => e.code).toSet().length, 3);
    expect(encounterTypeFromCode('emergency'), EncounterType.emergency);
    expect(encounterTypeFromCode('  inpatient '), EncounterType.inpatient);
    expect(encounterTypeFromCode('telehealth'), isNull);
    expect(encounterTypeFromCode(null), isNull);
    expect(encounterTypeOrDefault('telehealth'), EncounterType.outpatient);

    expect(kImmunizationCategories.length, 2);
    expect(immunizationCategoryFromCode('screening'),
        ImmunizationCategory.screening);
    expect(immunizationCategoryFromCode('unknown'), isNull);
    expect(immunizationCategoryOrDefault(''), ImmunizationCategory.vaccine);
  });

  test('BMI：身高缺失留空不估算，非法值不产生 NaN', () {
    expect(bmiFrom(weightKg: 70, heightCm: 175), closeTo(22.857, 0.001));
    expect(bmiFrom(weightKg: 70, heightCm: null), isNull);
    expect(bmiFrom(weightKg: null, heightCm: 175), isNull);
    expect(bmiFrom(weightKg: 70, heightCm: 0), isNull);
    expect(bmiFrom(weightKg: -1, heightCm: 175), isNull);
    expect(bmiLabel(null), '未记录（缺身高）');
    expect(bmiLabel(22.857), '22.9');
  });

  test('体重下降信号：近 4 周 ≥2 条、间隔 ≥7 天、降幅 ≥5%', () {
    final now = DateTime(2026, 12, 21);
    Map<String, dynamic> row(String day, double kg) => {
          'record_date': day,
          'weight_kg': kg,
        };
    final drop = weightDropSignal(
      [
        row('2026-11-30', 70.0),
        row('2026-12-07', 69.0),
        row('2026-12-19', 65.0),
      ],
      now: now,
    );
    expect(drop, isNotNull);
    expect(drop!.peakKg, 70.0);
    expect(drop.latestKg, 65.0);
    expect(drop.dropPercent, closeTo(7.14, 0.01));
    expect(drop.note, contains('复诊时提及'));

    // 间隔不足 7 天 / 降幅不足 5% / 只有 1 条 → 不提示。
    expect(
      weightDropSignal([row('2026-12-18', 70.0), row('2026-12-20', 65.0)],
          now: now),
      isNull,
    );
    expect(
      weightDropSignal([row('2026-11-30', 70.0), row('2026-12-19', 68.0)],
          now: now),
      isNull,
    );
    expect(weightDropSignal([row('2026-12-19', 65.0)], now: now), isNull);
    // 4 周窗口外的旧高点不参与。
    expect(
      weightDropSignal([row('2026-10-01', 80.0), row('2026-12-19', 65.0)],
          now: now),
      isNull,
    );
  });

  test('心理筛查分值越界只提示，不阻断', () {
    expect(psychScoreIssue(phq2: 3, gad2: 2, workAffectedDays: 1), isNull);
    expect(psychScoreIssue(phq2: 7), contains('PHQ-2 应在 0–6'));
    expect(psychScoreIssue(gad2: -1), contains('GAD-2 应在 0–6'));
    expect(psychScoreIssue(workAffectedDays: 8), contains('受影响天数应在 0–7'));
    expect(psychScoreIssue(phq2: null, gad2: null), isNull);
  });

  test('四类表读写：就诊/疫苗/筛查/营养/心理 5 个实体均可落库回读', () async {
    final db = await openTestDb('ibders_records');
    addTearDown(() => db.close());
    await LocalDb.instance.ensureRecordTables(db);

    final encounters = EncounterRepository(database: db);
    final id = await encounters.insert(
      date: '2026-12-01',
      type: 'inpatient',
      facility: '某院',
      department: '消化科',
      chiefComplaint: '腹痛',
      management: '补液观察',
      admittedAt: '2026-12-01',
      dischargedAt: '2026-12-05',
      admissionNo: 'A-1',
      note: '  ',
    );
    final enc = (await encounters.listAll()).single;
    expect(enc['id'], id);
    expect(enc['visit_date'], '2026-12-01');
    expect(enc['encounter_type'], 'inpatient');
    expect(enc['facility'], '某院');
    expect(enc['note'], isNull, reason: '空白存 NULL，不存空串');
    expect(await encounters.listAll(type: 'emergency'), isEmpty);

    final imm = ImmunizationRepository(database: db);
    await imm.insert(
      date: '2026-11-10',
      category: 'vaccine',
      item: '带状疱疹（重组）',
      doseNo: 1,
      note: '  ', // 空白转 NULL
    );
    await imm.insert(
      date: '2026-11-20',
      category: 'screening',
      item: '结核 IGRA',
      result: '阴性',
    );
    expect(await imm.listAll(), hasLength(2));
    expect(await imm.listAll(category: 'vaccine'), hasLength(1));
    expect(await imm.listAll(category: 'screening'), hasLength(1));

    final nutrition = NutritionRepository(database: db);
    await nutrition.insert(
      date: '2026-12-15',
      weightKg: 65.0,
      heightCm: 170.0,
      specialDiet: '肠内营养阶段',
      dietStart: '2026-12-01',
      dietEnd: '2026-12-15',
    );
    await nutrition.insert(date: '2026-12-19', weightKg: 64.5);
    final nutRows = await nutrition.listAll();
    expect(nutRows, hasLength(2));
    expect(nutRows.first['bmi'], isNull, reason: '缺身高不估算');
    expect(nutRows.last['bmi'], closeTo(22.49, 0.01));

    final psych = PsychCheckRepository(database: db);
    await psych.insert(
      date: '2026-12-10',
      phq2: 3,
      gad2: 2,
      workAffectedDays: 1,
    );
    final psychRows = await psych.listAll();
    expect(psychRows.single['phq2'], 3);
    expect(psychRows.single['work_affected_days'], 1);
  });

  test('v21→v22：旧库无记录表 → 建表幂等，既有数据不受影响', () async {
    final db = await openTestDb('ibders_records_migrate');
    addTearDown(() => db.close());
    // 模拟 v21：只有注射表，没有记录型实体表。
    await db.execute('DROP TABLE injections');
    await db.execute('''
      CREATE TABLE injections (
        id TEXT PRIMARY KEY,
        drug TEXT NOT NULL,
        planned_date TEXT NOT NULL,
        actual_date TEXT,
        phase TEXT NOT NULL,
        dose TEXT NOT NULL,
        route TEXT NOT NULL,
        week_number INTEGER NOT NULL,
        notes TEXT,
        next_appointment TEXT,
        schedule_rule TEXT NOT NULL DEFAULT '',
        deviation_days INTEGER,
        deviation_reason TEXT,
        deviation_note TEXT,
        reschedule_log TEXT
      )
    ''');
    await db.insert('injections', {
      'id': 'i1',
      'drug': 'Skyrizi',
      'planned_date': '2026-01-05',
      'phase': 'induction',
      'dose': '1 针',
      'route': '皮下',
      'week_number': 0,
    });

    await LocalDb.instance.ensureRecordTables(db);
    final tables = (await db
            .rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
        .map((r) => '${r['name']}')
        .toSet();
    for (final required in [
      'encounters',
      'immunizations',
      'nutrition_records',
      'psych_checks',
    ]) {
      expect(tables, contains(required));
    }
    // 幂等：重复调用不报错，也不产生重复表/列。
    await LocalDb.instance.ensureRecordTables(db);
    expect(
      (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((r) => '${r['name']}')
          .toSet(),
      tables,
    );
    // 既有数据不动。
    final inj = (await db.query('injections')).single;
    expect(inj['planned_date'], '2026-01-05');
    expect(inj['schedule_rule'], '');
  });
}
