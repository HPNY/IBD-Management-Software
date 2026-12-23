import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/features/symptom/symptom_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_ibd_repos.dart';

/// S2-F5 回归：打卡草稿 800ms 节流必须有尾部写（trailing）。
/// 旧实现是纯 leading-edge 节流：窗口内的后续编辑被直接丢弃，
/// 应用被杀/离开页面时草稿停在首帧旧值。
///
/// 本文件只覆盖草稿落盘时机，不改变保存/恢复契约；
/// 既有 U4 用例见 checkin_draft_test.dart，U13 保存失败用例见
/// symptom_page_save_failure_test.dart。
const _draftKey = 'ibd_checkin_draft_v1';

void _useTallViewport(WidgetTester tester, {double height = 4200}) {
  tester.view.physicalSize = Size(390, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _pumpSymptom(
  WidgetTester tester,
  FakeSymptomRepository symptoms,
  FakeBathroomRepository bathroom,
) async {
  _useTallViewport(tester);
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

Future<Map<String, dynamic>?> _readDraft() async {
  final sp = await SharedPreferences.getInstance();
  final raw = sp.getString(_draftKey);
  if (raw == null) return null;
  return jsonDecode(raw) as Map<String, dynamic>;
}

void main() {
  late InMemoryIbdStore store;
  late FakeSymptomRepository symptoms;
  late FakeBathroomRepository bathroom;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = InMemoryIbdStore();
    symptoms = FakeSymptomRepository(store);
    bathroom = FakeBathroomRepository(store);
  });

  testWidgets('腹痛滑块 A → 800ms 内改为 B → 窗口结束后草稿为 B', (tester) async {
    await _pumpSymptom(tester, symptoms, bathroom);

    // 第一个滑块是「腹痛程度」0–10。
    final painSlider = find.byType(Slider).first;
    tester.widget<Slider>(painSlider).onChanged!(3);
    await tester.pump();
    await tester.pump();
    expect(find.text('3 / 10'), findsOneWidget);
    // leading：首帧立即落盘 A。
    expect((await _readDraft())?['pain'], 3.0);

    // 仍在同一个 800ms 窗口内改为 B。
    tester.widget<Slider>(painSlider).onChanged!(7);
    await tester.pump();
    await tester.pump();
    expect(find.text('7 / 10'), findsOneWidget);
    // 窗口内不追加写入：草稿暂时仍是 A（节流仍然生效）。
    expect((await _readDraft())?['pain'], 3.0);

    // 越过 800ms 窗口：trailing 写应把最新快照 B 落盘。
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect((await _readDraft())?['pain'], 7.0);
  });

  testWidgets('点开疲劳开关后 800ms 内把滑块拖到 10：草稿最终为 10', (tester) async {
    await _pumpSymptom(tester, symptoms, bathroom);

    // 复现走查场景：打开开关立即写首帧 fatigue=0。
    await tester.tap(find.text('疲劳感明显'));
    await tester.pump();
    await tester.pump();
    final first = await _readDraft();
    expect(first?['fatigueFlag'], isTrue);
    expect(first?['fatigue'], 0.0);

    // 窗口内拖到最右端 10：拖动过程多次 onChanged 应合并为一次尾部写。
    await tester.drag(
      find.byKey(const Key('symptom-fatigue-slider')),
      const Offset(600, 0),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('疲劳 10 / 10'), findsOneWidget);
    expect((await _readDraft())?['fatigue'], 0.0);

    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect((await _readDraft())?['fatigue'], 10.0);
  });

  testWidgets('窗口内离开页面：dispose 取消尾部 Timer、立即补写最新草稿', (tester) async {
    await _pumpSymptom(tester, symptoms, bathroom);

    final painSlider = find.byType(Slider).first;
    tester.widget<Slider>(painSlider).onChanged!(2);
    await tester.pump();
    await tester.pump();
    expect((await _readDraft())?['pain'], 2.0);

    // 窗口内再改一次：此刻尾部 Timer 已排队。
    tester.widget<Slider>(painSlider).onChanged!(8);
    await tester.pump();
    await tester.pump();

    // 不推进 800ms，直接卸载页面。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump();

    // dispose 应取消失效的尾部 Timer，并立即补写最新快照。
    expect((await _readDraft())?['pain'], 8.0);
    // 本测试不推进到原 800ms 窗口：若 dispose 未取消 Timer，
    // testWidgets 结束时的 pending timer 断言会直接报错。
  });

  testWidgets('窗口内保存成功：清除草稿，尾部 Timer 不再把草稿写回', (tester) async {
    await _pumpSymptom(tester, symptoms, bathroom);

    final painSlider = find.byType(Slider).first;
    tester.widget<Slider>(painSlider).onChanged!(4);
    await tester.pump();
    tester.widget<Slider>(painSlider).onChanged!(9);
    await tester.pump();
    await tester.pump();

    // 不等 800ms 窗口结束，直接保存。
    await tester.tap(find.text('保存今日打卡'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final diary = store.symptoms[uiTodayIso()];
    expect(diary, isNotNull);
    expect(diary!['pain_level'], 9);
    // _touched 语义不变：只碰了腹痛，其余字段仍写 null。
    expect(diary['diarrhea_count'], isNull);
    expect(diary['stool_type'], isNull);
    expect(diary['bowel_count'], isNull);
    expect(diary['bloody_stool'], isNull);
    expect(find.text('已保存到本机'), findsOneWidget);
    expect(await _readDraft(), isNull);

    // 越过原节流窗口：已取消的尾部写不得把草稿复活。
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump();
    expect(await _readDraft(), isNull);
  });

  testWidgets('跨日草稿仍被丢弃：不套用昨日值，也不留下旧草稿', (tester) async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final ymd =
        '${yesterday.year.toString().padLeft(4, '0')}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';
    SharedPreferences.setMockInitialValues({
      _draftKey: jsonEncode({'date': ymd, 'pain': 6.0, 'urgency': true}),
    });
    await _pumpSymptom(tester, symptoms, bathroom);
    await tester.pump();
    await tester.pump();

    // 草稿未被套用，旧草稿已清除。
    expect(find.text('已恢复上次未保存的草稿'), findsNothing);
    expect(await _readDraft(), isNull);
  });
}
