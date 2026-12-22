import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('R14-04：诊断结论/与前次对比留空存 NULL，有值落列', () async {
    final db = await openTestDb('ibders_exam_conclusion');
    addTearDown(() => db.close());
    final repo = ExamRepository(database: db);

    final blankId = await repo.insert(
      date: '2026-11-01',
      type: '结肠镜',
      diagnosis: '   ',
      comparison: '',
    );
    final blank =
        (await db.query('exams', where: 'id = ?', whereArgs: [blankId])).single;
    expect(blank['diagnosis'], isNull);
    expect(blank['comparison'], isNull);

    final filledId = await repo.insert(
      date: '2026-11-20',
      type: '结肠镜',
      bodyPart: '乙状结肠',
      diagnosis: '慢性结肠炎，建议随访',
      comparison: '较上次好转',
    );
    final filled =
        (await db.query('exams', where: 'id = ?', whereArgs: [filledId]))
            .single;
    expect(filled['diagnosis'], '慢性结肠炎，建议随访');
    expect(filled['comparison'], '较上次好转');
  });

  test('R14-04：时间轴检查事件带结论与对比，空白不出现', () async {
    final db = await openTestDb('ibders_exam_conclusion_timeline');
    addTearDown(() => db.close());
    final repo = ExamRepository(database: db);
    await repo.insert(
      date: '2026-11-20',
      type: '结肠镜',
      bodyPart: '乙状结肠',
      findings: '黏膜充血',
      diagnosis: '慢性结肠炎',
      comparison: '较上次好转',
    );
    await repo.insert(
        date: '2026-11-21', type: '病理', diagnosis: '', comparison: '');

    final timeline = TimelineEventRepository(database: db);
    await timeline.syncIncremental();
    final window = await timeline.window(now: DateTime(2026, 12, 22));
    final exams = window.recent.where((e) => '${e['type']}' == 'exam').toList();
    expect(exams, hasLength(2));

    final withText =
        exams.firstWhere((e) => '${e['at']}'.startsWith('2026-11-20'));
    expect(withText['payload'], contains('"conclusion":"慢性结肠炎"'));
    expect(withText['payload'], contains('"compare":"较上次好转"'));

    final without =
        exams.firstWhere((e) => '${e['at']}'.startsWith('2026-11-21'));
    expect(without['payload'], isNot(contains('conclusion')));
    expect(without['payload'], isNot(contains('compare')));
  });
}
