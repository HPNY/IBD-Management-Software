import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/engagement/streak.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/symptom/quick_checkin_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// G1-MVP-1：极简打卡默认值/昨日模板/已有记录更新（纯内存仓储，避免 FakeAsync 下真实数据库 I/O 挂起）。
class _FakeSymptomRepository implements SymptomRepository {
  final Map<String, Map<String, dynamic>> rows =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>?> getByDate(String date) async {
    final row = rows[date];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> upsertPatch(
      {required String date, required Map<String, Object?> patch}) async {
    rows
        .putIfAbsent(
            date, () => <String, dynamic>{'id': 'row-$date', 'date': date})
        .addAll(patch);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final today = isoDayOf(now);
  final yesterday = isoDayOf(DateTime(now.year, now.month, now.day - 1));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  _FakeSymptomRepository open() => _FakeSymptomRepository();

  Future<void> pumpPage(WidgetTester tester, _FakeSymptomRepository h) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildIbdTheme(),
      home: QuickCheckinPage(repo: h),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('首次使用：常用默认值已填好，一键保存 5 个核心字段', (tester) async {
    final h = open();
    await pumpPage(tester, h);
    expect(find.text('极简打卡'), findsOneWidget);
    expect(find.text('已填好常用默认值，不改也可以直接保存。'), findsOneWidget);
    expect(find.text('保存今日记录'), findsOneWidget);
    // 其余细项默认折叠，不挡主流程。
    expect(find.text('打开详细记录'), findsNothing);

    await tester.tap(find.text('保存今日记录'));
    await tester.pumpAndSettle();

    final row = await h.getByDate(today);
    expect(row, isNotNull);
    expect(row!['pain_level'], 0);
    expect(row['bowel_count'], 0);
    expect(row['diarrhea_count'], 0);
    expect(row['stool_type'], 4);
    expect(row['overall_feeling'], 'same');
  });

  testWidgets('昨天有记录：带入昨日模板并明示，保存前可调整', (tester) async {
    final h = open();
    await h.upsertPatch(date: yesterday, patch: {
      'pain_level': 7,
      'bowel_count': 4,
      'diarrhea_count': 2,
      'stool_type': 6,
      'overall_feeling': 'better',
    });
    await pumpPage(tester, h);
    expect(find.textContaining('已带入昨日（$yesterday）的记录'), findsOneWidget);
    expect(find.text('7 / 10'), findsOneWidget);
    expect(find.text('更新今日记录'), findsNothing);

    // 点一下排便 +1，确认带入值可改且保存的是调整后的值。
    final plus = find.byKey(const ValueKey('quick_bowel_plus'));
    await tester.ensureVisible(plus);
    await tester.tap(plus);
    await tester.pump();
    await tester.ensureVisible(find.text('保存今日记录'));
    await tester.tap(find.text('保存今日记录'));
    await tester.pumpAndSettle();

    final row = await h.getByDate(today);
    expect(row, isNotNull);
    expect(row!['pain_level'], 7);
    expect(row['bowel_count'], 5);
    expect(row['diarrhea_count'], 2);
    expect(row['stool_type'], 6);
    expect(row['overall_feeling'], 'better');
  });

  testWidgets('今天已有记录：读取已有值，更新只写 5 个核心列不清掉详细字段', (tester) async {
    final h = open();
    await h.upsertPatch(date: today, patch: {
      'pain_level': 5,
      'bowel_count': 3,
      'sleep_hours': 7.5,
    });
    await pumpPage(tester, h);
    expect(find.text('已读取今天的记录，可调整后保存。'), findsOneWidget);
    expect(find.text('更新今日记录'), findsOneWidget);
    expect(find.text('5 / 10'), findsOneWidget);

    await tester.tap(find.text('更新今日记录'));
    await tester.pumpAndSettle();
    final row = await h.getByDate(today);
    expect(row, isNotNull);
    expect(row!['pain_level'], 5);
    expect(row['bowel_count'], 3);
    expect(row['stool_type'], 4);
    expect(row['overall_feeling'], 'same');
    expect((row['sleep_hours'] as num?)?.toDouble(), 7.5);
  });
}
