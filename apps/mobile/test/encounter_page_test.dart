import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/features/records/encounter_page.dart';

class _FakeEncounterRepo extends EncounterRepository {
  final List<Map<String, dynamic>> rows = [];
  final List<Map<String, dynamic>> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll({String? type}) async {
    final code = encounterTypeFromCode(type)?.code;
    return [
      for (final r in rows)
        if (code == null || r['encounter_type'] == code) r,
    ];
  }

  @override
  Future<String> insert({
    required String date,
    String? type,
    String? facility,
    String? department,
    String? doctor,
    String? chiefComplaint,
    String? management,
    String? admittedAt,
    String? dischargedAt,
    String? admissionNo,
    String? dischargeSummaryPath,
    String? note,
  }) async {
    final row = {
      'id': 'e${rows.length + 1}',
      'visit_date': date,
      'encounter_type': encounterTypeOrDefault(type).code,
      'facility': facility,
      'department': department,
      'doctor': doctor,
      'chief_complaint': chiefComplaint,
      'management': management,
      'admitted_at': admittedAt,
      'discharged_at': dischargedAt,
      'admission_no': admissionNo,
      'discharge_summary_path': dischargeSummaryPath,
      'note': note,
    };
    rows.add(row);
    inserted.add(row);
    return '${row['id']}';
  }
}

Future<void> _pump(WidgetTester tester, EncounterRepository repo) async {
  tester.view.physicalSize = const Size(390, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: EncounterPage(repo: repo)));
  await tester.pump();
  await tester.pump();
}

/// U5 / P1-5：前 N 次读取必抛（模拟 SQLCipher 异常），之后恢复正常。
class _FlakyEncounterRepo extends EncounterRepository {
  _FlakyEncounterRepo(this.failuresLeft);

  int failuresLeft;
  int calls = 0;

  @override
  Future<List<Map<String, dynamic>>> listAll({String? type}) async {
    calls++;
    if (failuresLeft > 0) {
      failuresLeft--;
      throw Exception('database is locked');
    }
    return const [];
  }
}

Future<void> _fillAndSave(
  WidgetTester tester, {
  required String date,
  required String complaint,
  String? management,
  String? typeLabel,
  String complaintLabel = '主诉',
  String managementLabel = '处理',
}) async {
  await tester.tap(find.text('记录一次就诊').last);
  await tester.pumpAndSettle();
  expect(find.text('保存就诊记录'), findsOneWidget);

  if (typeLabel != null) {
    await tester.tap(find.byType(DropdownButtonFormField<EncounterType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(typeLabel).last);
    await tester.pumpAndSettle();
  }

  await tester.enterText(
    find.widgetWithText(TextField, '日期（yyyy-MM-dd）'),
    date,
  );
  await tester.enterText(
    find.widgetWithText(TextField, complaintLabel),
    complaint,
  );
  if (management != null) {
    await tester.enterText(
      find.widgetWithText(TextField, managementLabel),
      management,
    );
  }
  await tester.tap(find.text('保存就诊记录'));
  await tester.pumpAndSettle();
  // 让 SnackBar 计时结束，避免它挡住下一次点击。
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  group('U5 读取失败错误态（P1-5 第 8 页）', () {
    testWidgets('读取失败：走 ibdErrorMessage 清洗并给重试入口，不显示空态', (tester) async {
      final repo = _FlakyEncounterRepo(1);
      await _pump(tester, repo);

      // 文案经 ibdErrorMessage：剥掉 Exception: 包装，只留可读原因。
      expect(find.text('读取就诊记录失败：database is locked'), findsOneWidget);
      expect(find.textContaining('Exception:'), findsNothing);
      expect(find.text('重试'), findsOneWidget);
      // 读取失败 ≠ 没记录：不得同时渲染「暂无就诊记录」空态。
      expect(find.textContaining('暂无就诊记录'), findsNothing);
    });

    testWidgets('点重试后恢复：错误条消失，空态与新增入口正常', (tester) async {
      final repo = _FlakyEncounterRepo(1);
      await _pump(tester, repo);
      expect(find.text('重试'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();

      expect(repo.calls, 2);
      expect(find.textContaining('读取就诊记录失败'), findsNothing);
      expect(find.text('重试'), findsNothing);
      expect(find.textContaining('暂无就诊记录'), findsOneWidget);
      expect(find.text('记录一次就诊'), findsOneWidget);
    });
  });

  testWidgets('无记录时空态正常，不报错', (tester) async {
    await _pump(tester, _FakeEncounterRepo());
    expect(find.textContaining('暂无就诊记录'), findsOneWidget);
    expect(find.text('记录一次就诊'), findsOneWidget);
  });

  testWidgets('三类各可创建 1 条，列表与筛选计数正确', (tester) async {
    final repo = _FakeEncounterRepo();
    await _pump(tester, repo);

    await _fillAndSave(
      tester,
      date: '2026-11-02',
      complaint: '腹痛三天',
      management: '开药，两周后复诊',
    );
    await _fillAndSave(
      tester,
      date: '2026-10-01',
      complaint: '便血加重',
      typeLabel: '住院',
    );
    await _fillAndSave(
      tester,
      date: '2026-09-15',
      complaint: '大量便血',
      typeLabel: '急诊',
      complaintLabel: '就诊原因',
      managementLabel: '去向 / 处理',
    );

    expect(repo.inserted, hasLength(3));
    expect(
      repo.inserted.map((r) => r['encounter_type']).toList(),
      ['outpatient', 'inpatient', 'emergency'],
    );
    expect(find.text('门诊 1'), findsOneWidget);
    expect(find.text('住院 1'), findsOneWidget);
    expect(find.text('急诊 1'), findsOneWidget);
    expect(find.textContaining('腹痛三天'), findsOneWidget);
    expect(find.textContaining('便血加重'), findsOneWidget);
    expect(find.textContaining('大量便血'), findsOneWidget);

    await tester.tap(find.text('住院 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('便血加重'), findsOneWidget);
    expect(find.textContaining('腹痛三天'), findsNothing);
  });

  testWidgets('不填主诉与处理不给保存，填了才能存', (tester) async {
    final repo = _FakeEncounterRepo();
    await _pump(tester, repo);

    await tester.tap(find.text('记录一次就诊').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '日期（yyyy-MM-dd）'),
      '2026-11-02',
    );
    await tester.tap(find.text('保存就诊记录'));
    await tester.pumpAndSettle();

    expect(find.textContaining('至少填写主诉或处理'), findsOneWidget);
    expect(repo.inserted, isEmpty);

    await tester.enterText(find.widgetWithText(TextField, '主诉'), '复查');
    await tester.tap(find.text('保存就诊记录'));
    await tester.pumpAndSettle();
    expect(repo.inserted, hasLength(1));
  });
}
