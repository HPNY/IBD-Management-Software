import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/features/symptom/symptom_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_ibd_repos.dart';

/// V13-19：打卡可记录体重 / 体温 / 夜间症状 / 急性加重，未填保持「未记录」。
void useTallViewport(WidgetTester tester, {double height = 4600}) {
  tester.view.physicalSize = Size(390, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> pumpSymptom(
  WidgetTester tester,
  FakeSymptomRepository symptoms,
  FakeBathroomRepository bathroom,
) async {
  useTallViewport(tester);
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

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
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
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await scrollTo(tester, finder);
  await tester.tap(finder, warnIfMissed: false);
  await tester.pump();
  await tester.pump();
}

void main() {
  late InMemoryIbdStore store;
  late FakeSymptomRepository symptoms;
  late FakeBathroomRepository bathroom;

  setUp(() {
    store = InMemoryIbdStore();
    symptoms = FakeSymptomRepository(store);
    bathroom = FakeBathroomRepository(store);
  });

  testWidgets('填体重与体温后保存，四字段入库；不填保持 null', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpSymptom(tester, symptoms, bathroom);

    await scrollTo(tester, find.byKey(const ValueKey('checkin-weight')));
    await tester.enterText(
      find.byKey(const ValueKey('checkin-weight')),
      '62.5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('checkin-fever')),
      '38.6',
    );
    await tester.pump();

    // 超过 38℃ 立刻给出提示，不必等保存。
    expect(find.textContaining('保存后发作预警会标为'), findsOneWidget);

    await tapVisible(tester, find.byKey(const ValueKey('checkin-nocturnal')));
    await tapVisible(tester, find.byKey(const ValueKey('checkin-flare')));
    await tapVisible(tester, find.text('保存今日打卡'));
    await tester.pump();

    final row = store.symptoms[_today()];
    expect(row, isNotNull);
    expect(row!['weight_kg'], 62.5);
    expect(row['fever_c'], 38.6);
    expect(row['nocturnal_symptom'], 1);
    expect(row['flare_flag'], 1);
  });

  testWidgets('未填体重与体温时保存，四字段为 null（不是 0）', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpSymptom(tester, symptoms, bathroom);

    await tapVisible(tester, find.text('保存今日打卡'));
    await tester.pump();

    final row = store.symptoms[_today()];
    expect(row, isNotNull);
    expect(row!['weight_kg'], isNull);
    expect(row['fever_c'], isNull);
    expect(row['nocturnal_symptom'], isNull);
    expect(row['flare_flag'], isNull);
    expect(find.textContaining('保存后发作预警会标为'), findsNothing);
  });
}

String _today() {
  final now = DateTime.now();
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '${now.year}-$m-$d';
}
