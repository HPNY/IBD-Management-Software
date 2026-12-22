import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/features/records/psych_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePsychRepo extends PsychCheckRepository {
  _FakePsychRepo(this.rows);

  List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll() async => List.of(rows);

  @override
  Future<String> insert({
    required String date,
    int? phq2,
    int? gad2,
    int? workAffectedDays,
    String? note,
  }) async {
    final row = <String, dynamic>{
      'id': 'new-${inserted.length + 1}',
      'check_date': date,
      if (phq2 != null) 'phq2': phq2,
      if (gad2 != null) 'gad2': gad2,
      if (workAffectedDays != null) 'work_affected_days': workAffectedDays,
      if (note != null && note.trim().isNotEmpty) 'note': note,
    };
    inserted.add(row);
    rows = [row, ...rows];
    return 'new-${inserted.length}';
  }
}

Future<void> _pump(WidgetTester tester, _FakePsychRepo repo) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: PsychPage(repo: repo)));
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('可只填 PHQ-2，不必填 GAD-2 或 PHQ-9', (tester) async {
    final repo = _FakePsychRepo(const []);
    await _pump(tester, repo);

    expect(find.textContaining('暂无心理筛查记录'), findsOneWidget);
    await tester.tap(find.text('记录一次筛查'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'PHQ-2（0–6，可空）'),
      '2',
    );
    await tester.tap(find.text('保存筛查记录'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(repo.inserted, hasLength(1));
    expect(repo.inserted.first['phq2'], 2);
    expect(repo.inserted.first.containsKey('gad2'), isFalse);
    // 卡片行独有「影响 未记录」片段（SnackBar 文案里没有），用它断言卡片已回显。
    expect(find.textContaining('影响 未记录'), findsOneWidget);
    expect(find.text('记录一次筛查'), findsOneWidget);
  });

  testWidgets('≥3 分出现「提示进一步评估」，且不出现「建议」', (tester) async {
    final repo = _FakePsychRepo(const []);
    await _pump(tester, repo);
    await tester.tap(find.text('记录一次筛查'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'GAD-2（0–6，可空）'),
      '4',
    );
    await tester.pump();
    // 顶部量程说明也含「提示需要进一步评估」，用阳性提示独有的句子断言。
    expect(find.textContaining('有 ≥3 分的条目'), findsOneWidget);

    await tester.tap(find.text('保存筛查记录'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.textContaining('有 ≥3 分的条目'), findsOneWidget);
    for (final banned in ['建议', '应该补', '必须']) {
      expect(find.textContaining(banned), findsNothing, reason: banned);
    }
  });

  testWidgets('受影响天数越界被挡住，不写入', (tester) async {
    final repo = _FakePsychRepo(const []);
    await _pump(tester, repo);
    await tester.tap(find.text('记录一次筛查'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, '影响工作/日常的天数（0–31，可空）'),
      '40',
    );
    await tester.tap(find.text('保存筛查记录'));
    await tester.pumpAndSettle();

    expect(find.textContaining('0–31'), findsWidgets);
    expect(repo.inserted, isEmpty);
  });

  testWidgets('月度提醒到期只提示，可本期不再提醒，也可关闭', (tester) async {
    final repo = _FakePsychRepo(const [
      {'id': 'a', 'check_date': '2020-01-01', 'phq2': 1},
    ]);
    await _pump(tester, repo);

    expect(find.textContaining('距上次筛查已到一个月的节奏'), findsOneWidget);
    expect(find.text('月度提醒'), findsOneWidget);

    await tester.tap(find.text('本期不再提醒'));
    await tester.pumpAndSettle();
    expect(find.textContaining('距上次筛查已到一个月的节奏'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('psych_monthly_dismissed_for'), '2020-01-01');

    // 重新打开页面仍不提示（同一周期），关掉开关后也不提示。
    await _pump(tester, repo);
    expect(find.textContaining('距上次筛查已到一个月的节奏'), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    final prefs2 = await SharedPreferences.getInstance();
    expect(prefs2.getBool('psych_monthly_enabled'), isFalse);
  });
}
