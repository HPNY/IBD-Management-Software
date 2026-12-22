import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_record_key.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

/// V13-17 记录级去重：检验＝日期+项目，检查＝日期+类型。
void main() {
  setUpAll(sqfliteFfiInit);

  group('去重键', () {
    test('检验：项目排序去重，日期与项目名去空白', () {
      expect(
        buildLabRecordKey(date: '2026-12-01', names: ['CRP', 'ESR']),
        buildLabRecordKey(date: '2026-12-01', names: ['ESR', 'CRP', 'ESR']),
      );
      expect(buildLabRecordKey(date: ' 2026-12-01 ', names: const [' CRP ']),
          'lab|2026-12-01|CRP');
      expect(buildLabRecordKey(date: '2026-12-01', names: const []),
          'lab|2026-12-01|');
      // 空项目名不参与键，否则「空行」会与真实项目撞键。
      expect(buildLabRecordKey(date: '2026-12-01', names: const ['', 'CRP']),
          'lab|2026-12-01|CRP');
    });

    test('检查：日期 + 六值类型编码', () {
      expect(buildExamRecordKey(date: '2026-12-01', type: 'colonoscopy'),
          'exam|2026-12-01|colonoscopy');
      expect(buildExamRecordKey(date: ' 2026-12-01 ', type: ' cte '),
          'exam|2026-12-01|cte');
    });

    test('从录入条目取规范名：兼容 camelCase 与 snake_case', () {
      expect(
        labRecordNamesOfItems(const [
          {'nameNorm': '超敏C反应蛋白'},
          {'name_norm': '血沉'},
          {'name': '粪便钙卫蛋白'},
        ]),
        ['超敏C反应蛋白', '血沉', '粪便钙卫蛋白'],
      );
    });

    test('提示文案说明「不新增行、旧记录保持不变」', () {
      const r = RecordInsertResult.duplicate(
        id: 'lab-1',
        itemCount: 3,
        hint: '市一院',
      );
      expect(r.duplicate, isTrue);
      expect(r.created, isFalse);
      expect(labDuplicateMessage(r), contains('同一日期已有相同项目的检验记录'));
      expect(labDuplicateMessage(r), contains('市一院'));
      expect(labDuplicateMessage(r), contains('本次未新增行'));
      expect(examDuplicateMessage(r), contains('相同类型的检查记录'));
    });
  });

  group('检验记录级去重', () {
    late Database db;
    late LabRepository repo;

    setUp(() async {
      db = await openTestDb('ibders_lab_record_dedupe');
      repo = LabRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<int> labCount() async => (await db.query('labs')).length;
    Future<int> itemCount() async => (await db.query('lab_items')).length;

    test('同日期同项目重复保存：不新增行、不覆盖旧行', () async {
      final first = await repo.insertWithDedupe(
        date: '2026-12-01',
        hospital: '市一院',
        items: [
          {'nameNorm': '超敏C反应蛋白', 'value': 3.1, 'valueText': '3.1'},
          {'nameNorm': '血沉', 'value': 12, 'valueText': '12'},
        ],
      );
      expect(first.created, isTrue);

      // 值改了、顺序也变了：仍是同一份报告，只提示不写库。
      final second = await repo.insertWithDedupe(
        date: '2026-12-01',
        hospital: '市一院',
        items: [
          {'nameNorm': '血沉', 'value': 25, 'valueText': '25'},
          {'nameNorm': '超敏C反应蛋白', 'value': 9.9, 'valueText': '9.9'},
        ],
      );
      expect(second.duplicate, isTrue);
      expect(second.id, first.id);
      expect(second.itemCount, 2);
      expect(await labCount(), 1);
      expect(await itemCount(), 2);

      // 旧行原样保留：值没有被第二次保存覆盖。
      final rows = await db.query('lab_items', orderBy: 'name_norm');
      final crp = rows.firstWhere((r) => r['name_norm'] == '超敏C反应蛋白');
      expect((crp['value'] as num).toDouble(), 3.1);

      // 宽表同样只有一行。
      final wide = await db.query('lab_wide');
      expect(wide, hasLength(1));
    });

    test('不同日期同项目、同日期不同项目都正常新增', () async {
      await repo.insertWithDedupe(
        date: '2026-12-01',
        items: [
          {'nameNorm': '超敏C反应蛋白', 'value': 3.1},
        ],
      );
      final otherDate = await repo.insertWithDedupe(
        date: '2026-12-08',
        items: [
          {'nameNorm': '超敏C反应蛋白', 'value': 6.2},
        ],
      );
      expect(otherDate.created, isTrue);

      final otherItems = await repo.insertWithDedupe(
        date: '2026-12-01',
        items: [
          {'nameNorm': '超敏C反应蛋白', 'value': 3.1},
          {'nameNorm': '血沉', 'value': 12},
        ],
      );
      expect(otherItems.created, isTrue);
      expect(await labCount(), 3);
      expect(await itemCount(), 4);
    });
  });

  group('检查记录级去重', () {
    late Database db;
    late ExamRepository repo;

    setUp(() async {
      db = await openTestDb('ibders_exam_record_dedupe');
      repo = ExamRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('同日期同类型重复保存：不新增行', () async {
      final first = await repo.insertWithDedupe(
        date: '2026-12-01',
        type: '肠镜',
        typeCode: 'colonoscopy',
        findings: '未见明显异常',
      );
      expect(first.created, isTrue);

      // 原名称不同（结肠镜）但六值编码相同 → 仍判重复。
      final second = await repo.insertWithDedupe(
        date: '2026-12-01',
        type: '结肠镜',
      );
      expect(second.duplicate, isTrue);
      expect(second.id, first.id);
      expect((await db.query('exams')), hasLength(1));

      // 旧行原值保留：type 仍是第一次的「肠镜」。
      final rows = await db.query('exams');
      expect(rows.first['type'], '肠镜');
    });

    test('不同日期、不同六值类型都正常新增', () async {
      await repo.insertWithDedupe(
        date: '2026-12-01',
        type: '肠镜',
        typeCode: 'colonoscopy',
      );
      final otherType = await repo.insertWithDedupe(
        date: '2026-12-01',
        type: '腹部超声',
        typeCode: 'ultrasound',
      );
      expect(otherType.created, isTrue);
      final otherDate = await repo.insertWithDedupe(
        date: '2026-12-08',
        type: '肠镜',
        typeCode: 'colonoscopy',
      );
      expect(otherDate.created, isTrue);
      expect(await db.query('exams'), hasLength(3));
    });
  });

  group('界面提示', () {
    testWidgets('重复保存时弹提示，且不写入', (tester) async {
      final repo = _FakeDupLabRepository();
      tester.view.physicalSize = const Size(390, 2800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(home: LabEntryPage(labRepo: repo)),
      );
      await tester.pump();

      await tester.tap(find.text('血常规'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('lab-白细胞计数')),
        '7.2',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('保存本次检验到本机'));
      await tester.tap(find.text('保存本次检验到本机'));
      await tester.pump();
      await tester.pump();

      expect(find.text('这份检验已经录过了'), findsOneWidget);
      expect(find.textContaining('同一日期已有相同项目的检验记录'), findsOneWidget);
      expect(find.textContaining('本次未新增行'), findsOneWidget);
      expect(repo.insertCalls, 1);

      await tester.tap(find.text('知道了'));
      await tester.pump();
      await tester.pump();
      expect(find.text('这份检验已经录过了'), findsNothing);
    });
  });
}

class _FakeDupLabRepository extends LabRepository {
  int insertCalls = 0;

  @override
  Future<RecordInsertResult> insertWithDedupe({
    required String date,
    String? hospital,
    String source = 'manual',
    required List<Map<String, dynamic>> items,
  }) async {
    insertCalls += 1;
    return RecordInsertResult.duplicate(
      id: 'lab-existing',
      itemCount: items.length,
      hint: '市一院',
    );
  }
}
