import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/features/analysis/clinical_pages.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

class _FakeExamRepo extends ExamRepository {
  @override
  Future<List<Map<String, dynamic>>> listAll() async => const [];
}

class _FakeSurgeryRepo extends SurgeryRepository {
  final List<Map<String, dynamic>> rows = [];
  final List<Map<String, dynamic>> inserted = [];
  final List<Map<String, dynamic>> updated = [];

  @override
  Future<List<Map<String, dynamic>>> listAll() async => List.of(rows);

  @override
  Future<String> insert({
    required String date,
    String? type,
    String? bodyPart,
    String? findings,
    String? procedure,
    double? resectedLengthCm,
    String? anastomosis,
    String? surgeon,
    String? notes,
  }) async {
    final id = 'S${rows.length + 1}';
    inserted.add({
      'id': id,
      'date': date,
      'type': type,
      'bodyPart': bodyPart,
      'findings': findings,
      'procedure': procedure,
      'resectedLengthCm': resectedLengthCm,
      'anastomosis': anastomosis,
      'surgeon': surgeon,
      'notes': notes,
    });
    return id;
  }

  @override
  Future<void> update({
    required String id,
    String? date,
    String? type,
    String? bodyPart,
    String? findings,
    String? procedure,
    double? resectedLengthCm,
    String? anastomosis,
    String? surgeon,
    String? notes,
  }) async {
    updated.add({
      'id': id,
      'date': date,
      'findings': findings,
      'anastomosis': anastomosis,
    });
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('R14-05：术中所见/吻合方式留空存 NULL，有值落列，可改', () async {
    final db = await openTestDb('ibders_surgery_findings');
    addTearDown(() => db.close());
    final repo = SurgeryRepository(database: db);

    final blankId = await repo.insert(
      date: '2025-03-01',
      type: '切除',
      findings: '   ',
      anastomosis: '',
    );
    final blank =
        (await db.query('surgeries', where: 'id = ?', whereArgs: [blankId]))
            .single;
    expect(blank['findings'], isNull);
    expect(blank['anastomosis'], isNull);

    final filledId = await repo.insert(
      date: '2025-05-01',
      type: '切除',
      findings: '回盲部多发溃疡',
      anastomosis: 'KONO-S',
    );
    final filled =
        (await db.query('surgeries', where: 'id = ?', whereArgs: [filledId]))
            .single;
    expect(filled['findings'], '回盲部多发溃疡');
    expect(filled['anastomosis'], 'KONO-S');

    // 可改：编辑后覆盖原值；把吻合方式清空则写回 NULL。
    await repo.update(
      id: filledId,
      findings: '吻合口愈合良好',
      anastomosis: '',
    );
    final edited =
        (await db.query('surgeries', where: 'id = ?', whereArgs: [filledId]))
            .single;
    expect(edited['findings'], '吻合口愈合良好');
    expect(edited['anastomosis'], isNull);
  });

  testWidgets('R14-05：新增手术可填术中所见与吻合方式', (tester) async {
    final surgery = _FakeSurgeryRepo();
    await tester.pumpWidget(MaterialApp(
      home: ExamPage(repo: _FakeExamRepo(), surgeryRepo: surgery),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加手术'));
    await tester.pumpAndSettle();

    // 弹窗 TextField 顺序：0 日期 / 1 类型 / 2 部位 / 3 术式 / 4 术中所见 / 5 吻合方式。
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(4), '回盲部多发溃疡，肠腔狭窄');
    await tester.enterText(fields.at(5), 'KONO-S');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(surgery.inserted, hasLength(1));
    expect(surgery.inserted.single['findings'], '回盲部多发溃疡，肠腔狭窄');
    expect(surgery.inserted.single['anastomosis'], 'KONO-S');
  });

  testWidgets('R14-05：已有手术可编辑术中所见', (tester) async {
    final surgery = _FakeSurgeryRepo()
      ..rows.add({
        'id': 'S1',
        'date': '2025-03-01',
        'type': '切除',
        'body_part': '小肠',
        'procedure': '切除吻合',
        'surgeon': '张医生',
        'resected_length_cm': 15.0,
        'findings': null,
        'anastomosis': null,
      });
    await tester.pumpWidget(MaterialApp(
      home: ExamPage(repo: _FakeExamRepo(), surgeryRepo: surgery),
    ));
    await tester.pumpAndSettle();

    final edit = find.byTooltip('编辑手术记录');
    await tester.scrollUntilVisible(edit, 300);
    await tester.ensureVisible(edit);
    await tester.pump();
    await tester.tap(edit);
    await tester.pumpAndSettle();

    expect(find.text('编辑手术'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(4), '吻合口愈合良好');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(surgery.updated, hasLength(1));
    expect(surgery.updated.single['id'], 'S1');
    expect(surgery.updated.single['findings'], '吻合口愈合良好');
  });
}
