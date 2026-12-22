import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/flare/flare_repository.dart';

import 'support/test_db.dart';

void main() {
  test('R14-11：评估落库可倒序读回，依据往返不丢', () async {
    final db = await openTestDb('ibders_flare_assess');
    await LocalDb.instance.ensureFlareAssessmentTable(db);
    final repo = FlareAssessmentRepository(database: db);

    await repo.insert(
      level: 'red',
      headline: '警告 · 请尽快联系医生/就医',
      reasons: const ['出现便血（日记/排便）', '腹痛 ≥8 分'],
      advice: '请携带就诊摘要与检验数据，按需急诊/门诊。本应用不替代医生。',
      at: DateTime(2026, 12, 22, 9),
    );
    await repo.insert(
      level: 'green',
      headline: '正常 · 继续观察',
      reasons: const ['近期症状相对稳定'],
      advice: '保持打卡与用药；异常变化再打开本页。',
      at: DateTime(2026, 12, 21, 9),
    );

    expect(await repo.count(), 2);
    final rows = await repo.listAll();
    expect(rows.map((e) => e.level), ['red', 'green']);
    expect(rows.first.levelLabel, '警告');
    expect(rows.first.reasons, ['出现便血（日记/排便）', '腹痛 ≥8 分']);
    expect(rows.first.parsedLevel?.name, 'red');
    // 只取最近 n 条
    expect((await repo.listAll(limit: 1)).single.level, 'red');

    expect(await repo.clear(), 2);
    expect(await repo.count(), 0);
    await db.close();
  });

  test('R14-11：级别只接受三值，未知值拒绝且不落库', () async {
    final db = await openTestDb('ibders_flare_level');
    await LocalDb.instance.ensureFlareAssessmentTable(db);
    final repo = FlareAssessmentRepository(database: db);

    await expectLater(
      repo.insert(
        level: 'orange',
        headline: '未知',
        reasons: const [],
        advice: '',
      ),
      throwsArgumentError,
    );
    expect(await repo.count(), 0);

    // 空 reasons 存 '[]'，读回是空列表而不是 ['']
    await repo.insert(
      level: 'yellow',
      headline: '关注 · 数据不足',
      reasons: const [],
      advice: '连续记录 3 天症状与排便后再看预警。',
      at: DateTime(2026, 12, 20),
    );
    expect((await repo.listAll()).single.reasons, isEmpty);
    await db.close();
  });

  test('R14-11：依据列兼容脏数据，未知级别原样显示', () {
    expect(decodeFlareReasons(null), isEmpty);
    expect(decodeFlareReasons(''), isEmpty);
    expect(decodeFlareReasons('["a"," b "]'), ['a', 'b']);
    expect(decodeFlareReasons('不是 JSON'), ['不是 JSON']);
    expect(decodeFlareReasons(['x', 1]), ['x', '1']);
    expect(flareLevelLabelOf('red'), '警告');
    expect(flareLevelLabelOf(''), '未标注');
    expect(flareLevelLabelOf('purple'), 'purple');
    expect(flareLevelFromCode('GREEN'), isNull);
  });
}
