import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/features/analysis/trend_page.dart';

import 'fake_ibd_repos.dart';

class _EmptyLabs extends LabSeriesRepository {
  @override
  Future<List<Map<String, dynamic>>> seriesByName(String nameNorm) async =>
      const [];

  @override
  Future<Map<String, Map<String, dynamic>>> latestCore() async => const {};
}

class _NoChanges extends MedicationChangeRepository {
  @override
  Future<List<Map<String, dynamic>>> listAll(
          {String? type, String? drug}) async =>
      const [];
}

Future<void> pumpTrend(
  WidgetTester tester,
  FakeSymptomRepository symptoms,
) async {
  tester.view.physicalSize = const Size(390, 4600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: TrendPage(
        embedded: false,
        repo: _EmptyLabs(),
        symptomRepo: symptoms,
        changes: _NoChanges(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('没有体重记录时给出引导，不画曲线', (tester) async {
    await pumpTrend(tester, FakeSymptomRepository(InMemoryIbdStore()));
    expect(find.textContaining('还没有记录体重'), findsOneWidget);
  });

  testWidgets('录了体重后趋势卡出现该点与最近值', (tester) async {
    final store = InMemoryIbdStore();
    store.symptoms['2026-01-01'] = {
      'date': '2026-01-01',
      'weight_kg': 62.0,
    };
    store.symptoms['2026-01-10'] = {
      'date': '2026-01-10',
      'weight_kg': 61.2,
    };
    await pumpTrend(tester, FakeSymptomRepository(store));
    expect(find.textContaining('体重趋势（来自每日打卡）'), findsOneWidget);
    expect(find.textContaining('最近 61.2 kg'), findsOneWidget);
    expect(find.textContaining('共 2 个点'), findsOneWidget);
    expect(find.textContaining('-0.8 kg'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
