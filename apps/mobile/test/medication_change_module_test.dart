import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/medication/medication_change.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/features/medication/medication_history_section.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('V13-30 停药原因规则', () {
    test('只有停止强制填原因', () {
      for (final type in kMedicationChangeTypes) {
        expect(
          medicationChangeRequiresReason(type),
          type == MedicationChangeType.stop,
          reason: type.code,
        );
      }
    });

    test('停药空原因给出文案，其余六类不拦', () {
      final issue = medicationChangeReasonIssue(MedicationChangeType.stop, '');
      expect(issue, isNotNull);
      expect(issue, contains('停药需填写原因'));
      expect(
        medicationChangeReasonIssue(MedicationChangeType.stop, '  医嘱减量  '),
        isNull,
      );
      expect(medicationChangeReasonIssue(MedicationChangeType.doseChange, ''),
          isNull);
      expect(
          medicationChangeReasonIssue(MedicationChangeType.hold, null), isNull);
    });
  });

  group('V13-30 变更史写入与时间轴', () {
    test('停药无原因被仓储拒绝，写 0 行', () async {
      final db = await openTestDb('ibd_change_module_stop');
      final repo = MedicationChangeRepository(database: db);
      await expectLater(
        repo.insert(date: '2026-12-01', drug: '乌帕替尼', changeType: 'stop'),
        throwsA(isA<ArgumentError>()),
      );
      expect(await repo.listAll(), isEmpty);
      await db.close();
    });

    test('停药带原因可写入，剂量调整生成 1 条变更 + 1 条时间轴', () async {
      final db = await openTestDb('ibd_change_module_timeline');
      final repo = MedicationChangeRepository(database: db);
      await repo.insert(
        date: '2026-12-01',
        drug: '乌司奴单抗',
        changeType: 'stop',
        reason: '医嘱停用',
      );
      final id = await repo.insert(
        date: '2026-12-05',
        drug: '乌帕替尼',
        changeType: 'dose_change',
        before: '15mg qd',
        after: '15mg qod',
        reason: '门诊调整',
        source: '门诊',
      );
      final rows = await repo.listAll();
      expect(rows, hasLength(2));
      final change = rows.firstWhere((r) => r['id'] == id);
      expect(change['change_type'], 'dose_change');
      expect(change['before_text'], '15mg qd');
      expect(change['after_text'], '15mg qod');
      expect(change['legacy_code'], isNull);

      final events = await db.query(
        'timeline_events',
        where: 'type = ?',
        whereArgs: ['medication_change'],
      );
      expect(events, hasLength(2));
      final payload = events.firstWhere((e) => '${e['ref_id']}'.contains(id));
      expect(payload['payload'], contains('15mg qd'));
      expect(payload['payload'], contains('15mg qod'));
      await db.close();
    });

    test('旧编码写入时原值留档在 legacy_code', () async {
      final db = await openTestDb('ibd_change_module_legacy');
      final repo = MedicationChangeRepository(database: db);
      await repo.insert(
        date: '2026-11-01',
        drug: '英夫利昔单抗',
        changeType: 'adjust',
      );
      final rows = await repo.listAll();
      expect(rows.single['change_type'], 'dose_change');
      expect(rows.single['legacy_code'], 'adjust');
      await db.close();
    });
  });

  group('V13-30 变更史与当前方案一致性', () {
    Map<String, dynamic> med(String name, String status) => {
          'id': name,
          'drug_name': name,
          'status': status,
        };

    test('最近一次是停止但当前用药仍在用 → 报不一致', () {
      final entries = medicationChangeTimeline([
        {
          'id': '1',
          'change_date': '2026-10-01',
          'drug': '乌帕替尼',
          'change_type': 'start',
        },
        {
          'id': '2',
          'change_date': '2026-12-01',
          'drug': '乌帕替尼',
          'change_type': 'stop',
        },
      ]);
      final issues = medicationPlanIssues(entries, [med('乌帕替尼', 'active')]);
      expect(issues, hasLength(1));
      expect(issues.single.kind, MedicationPlanIssueKind.stoppedStillActive);
      expect(issues.single.label, contains('在用'));
      expect(issues.single.label, contains('停止'));
    });

    test('最近一次是开始则一致；暂停 + hold 也一致', () {
      final entries = medicationChangeTimeline([
        {
          'id': '1',
          'change_date': '2026-12-01',
          'drug': ' 乌帕替尼 ', // 名称空格不应造成误报
          'change_type': 'start',
        },
      ]);
      expect(
        medicationPlanIssues(entries, [med('乌帕替尼', 'paused')]),
        isEmpty,
      );
      final holdEntries = medicationChangeTimeline([
        {
          'id': '2',
          'change_date': '2026-12-02',
          'drug': '乌帕替尼',
          'change_type': 'hold',
        },
      ]);
      expect(
        medicationPlanIssues(holdEntries, [med('乌帕替尼', 'paused')]),
        isEmpty,
      );
    });

    test('变更史显示在用但当前用药没有记录 → 报缺记录', () {
      final entries = medicationChangeTimeline([
        {
          'id': '1',
          'change_date': '2026-12-01',
          'drug': '利生奇珠单抗',
          'change_type': 'resume',
        },
      ]);
      final issues = medicationPlanIssues(entries, const []);
      expect(issues, hasLength(1));
      expect(issues.single.kind, MedicationPlanIssueKind.missingCurrentRecord);
    });

    test('停用状态的当前用药不参与比对', () {
      final entries = medicationChangeTimeline([
        {
          'id': '1',
          'change_date': '2026-12-01',
          'drug': '甲氨蝶呤',
          'change_type': 'start',
        },
      ]);
      expect(
        medicationPlanIssues(entries, [med('甲氨蝶呤', 'stopped')]),
        hasLength(1),
      ); // 该药不在当前用药里，仍应提示缺记录
      expect(
        medicationPlanIssues(entries, [med('甲氨蝶呤', 'active')]),
        isEmpty,
      );
    });

    test('当前方案按药名去重取最近一次', () {
      final entries = medicationChangeTimeline([
        {
          'id': '1',
          'change_date': '2026-12-01',
          'drug': '乌帕替尼',
          'change_type': 'dose_change',
        },
        {
          'id': '2',
          'change_date': '2026-10-01',
          'drug': '乌帕替尼',
          'change_type': 'start',
        },
        {
          'id': '3',
          'change_date': '2026-11-01',
          'drug': '利生奇珠单抗',
          'change_type': 'stop',
        },
      ]);
      final plan = currentPlanFromChanges(entries);
      expect(plan.map((e) => e.drug).toList(), ['乌帕替尼', '利生奇珠单抗']);
      expect(medicationPlanStateOf(plan.first.type).label, '在用');
      expect(medicationPlanStateOf(plan.last.type).label, '已停止');
    });
  });

  group('V13-30 界面', () {
    testWidgets('停药不填原因被挡住，填了才能保存', (tester) async {
      final repo = _FakeChangeRepo(const []);
      final meds = _FakeMedsRepo(const []);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MedicationChangeSection(repo: repo, medsRepo: meds),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('记录一次变更'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '药物'),
        '乌帕替尼',
      );
      // 选「停止」
      await tester
          .tap(find.byType(DropdownButtonFormField<MedicationChangeType>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('停止').last);
      await tester.pumpAndSettle();
      expect(find.text('原因/依据（停药必填）'), findsOneWidget);

      await tester.tap(find.text('保存变更'));
      await tester.pumpAndSettle();
      expect(find.textContaining('停药需填写原因'), findsOneWidget);
      expect(repo.inserted, isEmpty);
      expect(find.text('记录用药变更'), findsOneWidget); // 弹窗没关

      await tester.enterText(
        find.widgetWithText(TextField, '原因/依据（停药必填）'),
        '医嘱停用',
      );
      await tester.tap(find.text('保存变更'));
      await tester.pumpAndSettle();
      expect(repo.inserted, hasLength(1));
      expect(repo.inserted.single['changeType'], 'stop');
      expect(repo.inserted.single['reason'], '医嘱停用');
      expect(find.text('记录用药变更'), findsNothing);
    });

    testWidgets('不一致时给出横幅与当前方案推导', (tester) async {
      final repo = _FakeChangeRepo([
        {
          'id': '1',
          'change_date': '2026-12-01',
          'drug': '乌帕替尼',
          'change_type': 'stop',
          'reason': '医嘱停用',
        },
      ]);
      final meds = _FakeMedsRepo([
        {'id': 'm1', 'drug_name': '乌帕替尼', 'status': 'active'},
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MedicationChangeSection(repo: repo, medsRepo: meds),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('变更史与当前用药有 1 处不一致'), findsOneWidget);
      expect(find.textContaining('但当前用药仍标为「在用」'), findsOneWidget);
      expect(find.text('当前方案（据变更史推导）'), findsOneWidget);
      expect(find.text('乌帕替尼 · 已停止'), findsOneWidget);
    });
  });
}

class _FakeChangeRepo extends MedicationChangeRepository {
  _FakeChangeRepo(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<Map<String, Object?>> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll(
          {String? type, String? drug}) async =>
      List<Map<String, dynamic>>.from(rows);

  @override
  Future<String> insert({
    required String date,
    required String drug,
    required String changeType,
    String? before,
    String? after,
    String? reason,
    String? source,
    String? medicationId,
    String? note,
  }) async {
    inserted.add({
      'date': date,
      'drug': drug,
      'changeType': changeType,
      'reason': reason,
    });
    rows.add({
      'id': 'new',
      'change_date': date,
      'drug': drug,
      'change_type': changeType,
      'reason': reason,
    });
    return 'new';
  }
}

class _FakeMedsRepo extends MedicationRepository {
  _FakeMedsRepo(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async =>
      List<Map<String, dynamic>>.from(rows);
}
