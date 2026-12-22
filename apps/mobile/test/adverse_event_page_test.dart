import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/adverse_facts.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/features/records/adverse_event_page.dart';

class _FakeAdverseRepo extends AdverseEventRepository {
  _FakeAdverseRepo();

  final List<Map<String, dynamic>> rows = [];
  final List<AdverseEventDraftRecord> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll({String? medicationId}) async {
    if (medicationId == null) return List.of(rows);
    return [
      for (final r in rows)
        if ('${r['medication_id']}' == medicationId) r
    ];
  }

  @override
  Future<String> insert({
    required String medicationId,
    required String title,
    String severity = 'mild',
    required String occurredAt,
    String? notes,
  }) async {
    inserted.add(
      AdverseEventDraftRecord(
        medicationId: medicationId,
        title: title,
        severity: severity,
        occurredAt: occurredAt,
        notes: notes,
      ),
    );
    rows.insert(0, {
      'id': 'A${rows.length + 1}',
      'medication_id': medicationId,
      'title': title,
      'severity': severity,
      'occurred_at': occurredAt,
      'notes': notes,
      'medication_name': '乌帕替尼',
    });
    return 'A${rows.length}';
  }
}

class AdverseEventDraftRecord {
  const AdverseEventDraftRecord({
    required this.medicationId,
    required this.title,
    required this.severity,
    required this.occurredAt,
    this.notes,
  });

  final String medicationId;
  final String title;
  final String severity;
  final String occurredAt;
  final String? notes;
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

List<Map<String, dynamic>> _meds() => [
      {'id': 'M1', 'drug_name': '乌帕替尼'},
    ];

void main() {
  testWidgets('无用药记录时不给录入入口，只提示先加药', (tester) async {
    await _pump(
      tester,
      AdverseEventPage(repo: _FakeAdverseRepo(), medications: () async => []),
    );
    expect(find.textContaining('还没有在用药记录'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '记录一次不良反应'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('有用药但无记录时提示暂无，并按程度筛选', (tester) async {
    final repo = _FakeAdverseRepo()
      ..rows.addAll([
        {
          'id': 'A1',
          'medication_id': 'M1',
          'title': '带状疱疹',
          'severity': 'moderate',
          'occurred_at': '2026-03-01',
          'medication_name': '乌帕替尼',
        },
        {
          'id': 'A2',
          'medication_id': 'M1',
          'title': '皮疹',
          'severity': 'mild',
          'occurred_at': '2026-02-01',
          'medication_name': '乌帕替尼',
        },
      ]);
    await _pump(
      tester,
      AdverseEventPage(repo: repo, medications: () async => _meds()),
    );
    expect(find.text('轻度 1'), findsOneWidget);
    expect(find.text('中度 1'), findsOneWidget);
    expect(find.text('重度 0'), findsOneWidget);

    await tester.tap(find.text('重度 0'));
    await tester.pump();
    expect(find.textContaining('还没有重度记录'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pump();
    expect(find.text('带状疱疹'), findsOneWidget);
    expect(find.text('皮疹'), findsOneWidget);
    expect(kAdverseBoundary, isNot(contains('建议')));
  });

  testWidgets('记录一次不良反应：名称必填、选药、日期必填', (tester) async {
    final repo = _FakeAdverseRepo();
    await _pump(
      tester,
      AdverseEventPage(repo: repo, medications: () async => _meds()),
    );
    expect(find.textContaining('暂无不良反应'), findsOneWidget);

    await tester.tap(find.text('记录一次不良反应'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('记录不良反应'), findsOneWidget);

    // 先不填名称，直接保存 → 校验拦下。
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.textContaining('请填写反应名称'), findsOneWidget);
    expect(repo.inserted, isEmpty);

    // 页面顶部有搜索框（也是 TextField），字段必须限定在弹窗内取：
    // 0=名称、1=日期、2=备注。
    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    // 填名称 + 选中度，日期仍为空 → 提示填日期。
    await tester.enterText(dialogFields.first, '带状疱疹');
    await tester.tap(find.text('中度'));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('请填写发生日期'), findsOneWidget);

    // 通过日期选择器补日期（默认今天）。
    await tester.tap(dialogFields.at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('保存'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(repo.inserted, hasLength(1));
    expect(repo.inserted.single.medicationId, 'M1');
    expect(repo.inserted.single.title, '带状疱疹');
    expect(repo.inserted.single.severity, 'moderate');
    expect(find.text('带状疱疹'), findsOneWidget);
    expect(find.textContaining('中度'), findsWidgets);
    expect(find.textContaining('时间轴会同步出现'), findsOneWidget);
  });

  testWidgets('R14-07：同步按钮回显结果，失败不丢本机记录', (tester) async {
    final repo = _FakeAdverseRepo()
      ..rows.add({
        'id': 'A1',
        'medication_id': 'M1',
        'title': '带状疱疹',
        'severity': 'moderate',
        'occurred_at': '2026-03-01',
        'medication_name': '乌帕替尼',
      });
    var calls = 0;
    await _pump(
      tester,
      AdverseEventPage(
        repo: repo,
        medications: () async => _meds(),
        sync: () async {
          calls += 1;
          return '同步完成：已同步 1 条';
        },
      ),
    );
    await tester.tap(find.byTooltip('同步到服务端'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, 1);
    expect(find.textContaining('同步完成：已同步 1 条'), findsOneWidget);
    expect(find.text('带状疱疹'), findsOneWidget);
  });

  testWidgets('R14-07：同步异常只提示，不阻断页面', (tester) async {
    final repo = _FakeAdverseRepo()
      ..rows.add({
        'id': 'A1',
        'medication_id': 'M1',
        'title': '带状疱疹',
        'severity': 'moderate',
        'occurred_at': '2026-03-01',
        'medication_name': '乌帕替尼',
      });
    await _pump(
      tester,
      AdverseEventPage(
        repo: repo,
        medications: () async => _meds(),
        sync: () async => throw Exception('network down'),
      ),
    );
    await tester.tap(find.byTooltip('同步到服务端'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('同步失败（数据仍在本机）'), findsOneWidget);
    expect(find.text('带状疱疹'), findsOneWidget);
  });
}
