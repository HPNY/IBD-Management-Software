import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/features/symptom/symptom_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_ibd_repos.dart';

/// U13：可注入写库失败的打卡仓库。前 [failuresLeft] 次 upsert 抛异常，之后恢复。
/// 失败时不写入 store，模拟 SQLCipher / 磁盘写失败（尚未落库）。
class _FlakyWriteSymptomRepository extends FakeSymptomRepository {
  _FlakyWriteSymptomRepository(super.store, this.failuresLeft);

  int failuresLeft;
  int upsertCalls = 0;

  @override
  Future<void> upsert({
    required String date,
    int? painLevel,
    int? diarrheaCount,
    int? stoolType,
    String? bloodyStool,
    int? bloating,
    int? fatigue,
    bool? nausea,
    String? overallFeeling,
    bool? urgency,
    bool? mucus,
    int? bowelCount,
    bool? oralUlcer,
    bool? jointPain,
    String? jointPainSite,
    String? customItemsJson,
    double? sleepHours,
    int? sleepQuality,
    bool? sleepInsomnia,
    int? nightWakes,
    int? stressLevel,
    String? stressSource,
    double? weightKg,
    double? feverC,
    bool? flareFlag,
    bool? nocturnalSymptom,
  }) async {
    upsertCalls++;
    if (failuresLeft > 0) {
      failuresLeft--;
      throw Exception('database is locked');
    }
    return super.upsert(
      date: date,
      painLevel: painLevel,
      diarrheaCount: diarrheaCount,
      stoolType: stoolType,
      bloodyStool: bloodyStool,
      bloating: bloating,
      fatigue: fatigue,
      nausea: nausea,
      overallFeeling: overallFeeling,
      urgency: urgency,
      mucus: mucus,
      bowelCount: bowelCount,
      oralUlcer: oralUlcer,
      jointPain: jointPain,
      jointPainSite: jointPainSite,
      customItemsJson: customItemsJson,
      sleepHours: sleepHours,
      sleepQuality: sleepQuality,
      sleepInsomnia: sleepInsomnia,
      nightWakes: nightWakes,
      stressLevel: stressLevel,
      stressSource: stressSource,
      weightKg: weightKg,
      feverC: feverC,
      flareFlag: flareFlag,
      nocturnalSymptom: nocturnalSymptom,
    );
  }
}

const _draftKey = 'ibd_checkin_draft_v1';
const _failureBanner = '保存失败：database is locked。已填内容仍保留在本页，请重试';

Future<void> _pumpPage(
  WidgetTester tester,
  FakeSymptomRepository symptoms,
  FakeBathroomRepository bathroom,
) async {
  tester.view.physicalSize = const Size(390, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: SymptomPage(
        embedded: true,
        symptomRepo: symptoms,
        bathroomRepo: bathroom,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pump();
  await tester.tap(finder, warnIfMissed: false);
  await tester.pump();
  await tester.pump();
}

/// 录入「疲劳明显 = 10」：打开开关并拖动滑块到最右端。
Future<void> _fillFatigue(WidgetTester tester) async {
  await _tapVisible(tester, find.text('疲劳感明显'));
  await tester.drag(
    find.byKey(const Key('symptom-fatigue-slider')),
    const Offset(600, 0),
  );
  await tester.pump();
  await tester.pump();
  expect(find.text('疲劳 10 / 10'), findsOneWidget);
}

void main() {
  late InMemoryIbdStore store;
  late _FlakyWriteSymptomRepository symptoms;
  late FakeBathroomRepository bathroom;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = InMemoryIbdStore();
    symptoms = _FlakyWriteSymptomRepository(store, 1);
    bathroom = FakeBathroomRepository(store);
  });

  testWidgets('U13 写库失败：给出可见错误、不误报已保存、保留已填内容与草稿', (tester) async {
    await _pumpPage(tester, symptoms, bathroom);
    await _fillFatigue(tester);

    // 用户编辑触发草稿节流写入（首次 _markDirty 立即写）。
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_draftKey), isNotNull);

    await _tapVisible(tester, find.text('保存今日打卡'));
    await tester.pump();

    // 写库被调用一次且失败：没有任何行落入 store。
    expect(symptoms.upsertCalls, 1);
    expect(store.symptoms, isEmpty);

    // 1) 用户可见反馈：SnackBar 展示剥壳后的单行错误文案。
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text(_failureBanner), findsOneWidget);
    expect(find.textContaining('Exception:'), findsNothing);

    // 2) 不误报已保存：保存按钮仍是可重试的「保存今日打卡」，无任何已保存标记。
    expect(find.text('保存今日打卡'), findsOneWidget);
    expect(find.text('已保存到本机'), findsNothing);
    expect(find.text('已保存'), findsNothing);

    // 3) 不丢用户已填数据：表单值原样保留，草稿也未被清除。
    expect(find.text('疲劳 10 / 10'), findsOneWidget);
    expect(prefs.getString(_draftKey), isNotNull);
    final draft = jsonDecode(prefs.getString(_draftKey)!) as Map<String, dynamic>;
    // 草稿节流（≤1 次/800ms）可能落的是拖动途中的中间值，但开关与数值都在、
    // 且失败后未被 _clearDraft 删除；表单本身仍显示最终值 10。
    expect(draft['date'], uiTodayIso());
    expect(draft['fatigueFlag'], isTrue);
    expect(draft['fatigue'], greaterThan(0));
  });

  testWidgets('U13 写库失败后重试成功：落库、显示已保存并清除草稿', (tester) async {
    await _pumpPage(tester, symptoms, bathroom);
    await _fillFatigue(tester);

    await _tapVisible(tester, find.text('保存今日打卡'));
    await tester.pump();
    expect(find.text(_failureBanner), findsOneWidget);
    expect(store.symptoms, isEmpty);

    // 等失败提示自动收起，再点同一按钮重试（此时写库恢复正常）。
    await tester.pumpAndSettle(); // 入场动画结束，SnackBar 开始计时
    await tester.pump(const Duration(seconds: 5)); // 计时到点，开始退场
    await tester.pumpAndSettle();
    expect(find.text(_failureBanner), findsNothing);

    await _tapVisible(tester, find.text('保存今日打卡'));
    await tester.pump();
    await tester.pump();

    expect(symptoms.upsertCalls, 2);
    final diary = store.symptoms[uiTodayIso()];
    expect(diary, isNotNull);
    expect(diary!['fatigue'], 10);
    expect(find.text('已保存到本机'), findsOneWidget);
    expect(find.text('保存今日打卡'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_draftKey), isNull);
  });
}
