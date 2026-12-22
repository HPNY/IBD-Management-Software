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
}
