import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/checkin/checkin_patch.dart';
import 'package:ibd_mobile/core/db/repositories.dart';

import 'support/test_db.dart';

void main() {
  test('25 个字段全 touch → patch 键与 kCheckinColumns 一一对应', () {
    final draft = CheckinDraft();
    const samples = <String, Object?>{
      'pain_level': 5,
      'diarrhea_count': 2,
      'stool_type': 4,
      'bloody_stool': 'none',
      'bloating': 3,
      'fatigue': 4,
      'nausea': true,
      'overall_feeling': 'same',
      'urgency': false,
      'mucus': false,
      'bowel_count': 3,
      'oral_ulcer': true,
      'joint_pain': false,
      'joint_pain_site': '膝,踝',
      'custom_items': '[]',
      'sleep_hours': 7.0,
      'sleep_quality': 3,
      'sleep_insomnia': false,
      'night_wakes': 1,
      'stress_level': 4,
      'stress_source': '工作',
      'weight_kg': 60.0,
      'fever_c': 36.6,
      'flare_flag': false,
      'nocturnal_symptom': false,
    };
    for (final c in kCheckinColumns) {
      draft.touch(c, samples[c]);
    }

    final patch = draft.toPatch();
    expect(patch.keys.toSet(), kCheckinColumns.toSet());
    // 布尔列按 upsert 口径转 1/0。
    expect(patch['nausea'], 1);
    expect(patch['urgency'], 0);
    expect(patch['flare_flag'], 0);
  });

  test('未知列名不会漏进 patch', () {
    final draft = CheckinDraft()..touch('bogus_column', 1);
    expect(draft.toPatch(), isEmpty);
  });

  test('fromRow 只预填不标改动，打开页面不算改动', () {
    final draft = CheckinDraft.fromRow({
      'date': '2026-03-05',
      'pain_level': 6,
      'stool_type': 4,
      'sleep_hours': 7.0,
      'nausea': 1,
    });
    expect(draft.toPatch(), isEmpty);
    // 预填值仍然读得到。
    expect(draft.painLevel, 6);
    expect(draft.sleepHours, 7.0);
    expect(draft.nausea, isTrue);
    expect(CheckinDraft.fromRow(null).toPatch(), isEmpty);
  });

  test('upsertPatch 只改 patch 里的列，其余列保持原值', () async {
    final db = await openTestDb('ibders_checkin_patch');
    addTearDown(() => db.close());
    final repo = SymptomRepository(database: db);
    const day = '2026-03-05';

    await repo.upsert(date: day, painLevel: 5, stoolType: 4, sleepHours: 7.0);
    await repo.upsertPatch(date: day, patch: {'pain_level': 7});

    final rows = await db.query(
      'symptom_diaries',
      where: 'date = ?',
      whereArgs: [day],
    );
    expect(rows, hasLength(1));
    expect(rows.single['pain_level'], 7);
    // 没进 patch 的两列必须还是原值，不能被写成 NULL。
    expect(rows.single['stool_type'], 4);
    expect((rows.single['sleep_hours'] as num).toDouble(), 7.0);
  });

  test('U12 toFullRow 输出全部 25 列：与 kCheckinColumns 双向差集为空且顺序一致', () {
    final row = CheckinDraft().toFullRow();
    final defined = kCheckinColumns.toSet();
    final emitted = row.keys.toSet();
    // 双向差集：少写一列（defined - emitted）或多写一列（emitted - defined）都失败。
    expect(defined.difference(emitted), isEmpty);
    expect(emitted.difference(defined), isEmpty);
    expect(row.keys.toList(), kCheckinColumns);
    expect(row, hasLength(25));
    // 未提供的字段同样落键，值为 null；id/date/data_flags 不属于可写列。
    expect(row.values.every((v) => v == null), isTrue);
    expect(row.containsKey('id'), isFalse);
    expect(row.containsKey('date'), isFalse);
    expect(row.containsKey('data_flags'), isFalse);
  });

  test('U12 upsert 整行写入：实际列与 kCheckinColumns 双向一致，取值口径不变', () async {
    final db = await openTestDb('ibders_checkin_upsert_columns');
    addTearDown(() => db.close());
    final repo = SymptomRepository(database: db);
    const day = '2026-03-06';

    // 25 个字段全部给互不相同的非空值，参数错位/漏写都会在下面被抓住。
    await repo.upsert(
      date: day,
      painLevel: 5,
      diarrheaCount: 2,
      stoolType: 4,
      bloodyStool: 'none',
      bloating: 3,
      fatigue: 4,
      nausea: true,
      overallFeeling: 'better',
      urgency: false,
      mucus: true,
      bowelCount: 3,
      oralUlcer: true,
      jointPain: false,
      jointPainSite: '膝,踝',
      customItemsJson: '["腹胀"]',
      sleepHours: 7.5,
      sleepQuality: 3,
      sleepInsomnia: false,
      nightWakes: 1,
      stressLevel: 4,
      stressSource: '工作',
      weightKg: 61.5,
      feverC: 36.8,
      flareFlag: true,
      nocturnalSymptom: false,
    );

    final rows = await db.query(
      'symptom_diaries',
      where: 'date = ?',
      whereArgs: [day],
    );
    expect(rows, hasLength(1));
    final row = rows.single;
    final writable = row.keys.toSet()
      ..removeAll(const {'id', 'date', 'data_flags'});
    final defined = kCheckinColumns.toSet();
    // 双向差集：表里可写列不能少（upsert 漏列）也不能多（kCheckinColumns 漏登记）。
    expect(defined.difference(writable), isEmpty);
    expect(writable.difference(defined), isEmpty);
    expect(writable, hasLength(25));
    expect(row['id'], isA<String>());
    expect(row['date'], day);
    expect(row['data_flags'], 0);

    const expected = <String, Object?> {
      'pain_level': 5,
      'diarrhea_count': 2,
      'stool_type': 4,
      'bloody_stool': 'none',
      'bloating': 3,
      'fatigue': 4,
      'nausea': 1,
      'overall_feeling': 'better',
      'urgency': 0,
      'mucus': 1,
      'bowel_count': 3,
      'oral_ulcer': 1,
      'joint_pain': 0,
      'joint_pain_site': '膝,踝',
      'custom_items': '["腹胀"]',
      'sleep_hours': 7.5,
      'sleep_quality': 3,
      'sleep_insomnia': 0,
      'night_wakes': 1,
      'stress_level': 4,
      'stress_source': '工作',
      'weight_kg': 61.5,
      'fever_c': 36.8,
      'flare_flag': 1,
      'nocturnal_symptom': 0,
    };
    expect(expected.keys.toSet(), defined);
    for (final c in kCheckinColumns) {
      expect(row[c], expected[c], reason: '列 $c 的落库值与 upsert 口径不一致');
    }
  });
}
