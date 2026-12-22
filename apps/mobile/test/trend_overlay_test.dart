import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/features/analysis/trend_page.dart';

import 'fake_ibd_repos.dart';

class _FakeLabs extends LabSeriesRepository {
  _FakeLabs(this.byName);

  final Map<String, List<Map<String, dynamic>>> byName;

  @override
  Future<List<Map<String, dynamic>>> seriesByName(String nameNorm) async =>
      byName[nameNorm] ?? const [];

  @override
  Future<Map<String, Map<String, dynamic>>> latestCore() async => const {};
}

class _FakeChanges extends MedicationChangeRepository {
  _FakeChanges(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll(
          {String? type, String? drug}) async =>
      rows;
}

Map<String, dynamic> _row(String date, double value) =>
    {'date': date, 'value': value, 'unit': 'mg/L'};

Future<void> _pump(
  WidgetTester tester, {
  Map<String, List<Map<String, dynamic>>>? labs,
  List<Map<String, dynamic>> changes = const [],
}) async {
  tester.view.physicalSize = const Size(1000, 4600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: TrendPage(
        embedded: false,
        repo: _FakeLabs(labs ?? const {}),
        symptomRepo: FakeSymptomRepository(InMemoryIbdStore()),
        changes: _FakeChanges(changes),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('R14-06：默认单指标，可再叠加第二个指标同轴', (tester) async {
    await _pump(tester, labs: {
      '超敏C反应蛋白': [_row('2026-11-01', 12.0), _row('2026-12-01', 8.0)],
      '血沉': [_row('2026-11-15', 30.0)],
    });
    expect(find.textContaining('超敏C反应蛋白：min'), findsOneWidget);
    expect(find.textContaining('血沉：min'), findsNothing);

    await tester.tap(find.text('血沉'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('血沉：min'), findsOneWidget);
    expect(find.textContaining('超敏C反应蛋白：min'), findsOneWidget);
  });

  testWidgets('R14-06：最多同轴 3 个指标，第 4 个只提示不选中', (tester) async {
    await _pump(tester, labs: {
      '超敏C反应蛋白': [_row('2026-11-01', 12.0)],
      '血沉': [_row('2026-11-01', 30.0)],
      '粪便钙卫蛋白': [_row('2026-11-01', 120.0)],
      '血红蛋白': [_row('2026-11-01', 130.0)],
    });
    for (final m in ['血沉', '粪便钙卫蛋白', '血红蛋白']) {
      await tester.tap(find.text(m));
      await tester.pump();
      await tester.pump();
    }
    expect(find.textContaining('最多同时比较 3 个指标'), findsOneWidget);
    expect(find.textContaining('血红蛋白：min'), findsNothing);
    expect(find.textContaining('粪便钙卫蛋白：min'), findsOneWidget);
  });

  testWidgets('R14-06：默认近 1 年，切到全部才看到旧数据', (tester) async {
    await _pump(tester, labs: {
      '超敏C反应蛋白': [_row('2025-01-05', 20.0)],
    });
    expect(find.textContaining('在「1Y」的数据'), findsOneWidget);
    expect(find.textContaining('超敏C反应蛋白：min'), findsNothing);

    await tester.tap(find.text('全部'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('超敏C反应蛋白：min'), findsOneWidget);
  });

  testWidgets('R14-06：用药变更日期出现在图上说明里', (tester) async {
    await _pump(
      tester,
      labs: {
        '超敏C反应蛋白': [_row('2026-11-01', 12.0)],
      },
      changes: [
        {'change_date': '2026-06-01', 'drug': '美沙拉嗪', 'change_type': 'start'},
        {'change_date': '2026-07-01', 'drug': '乌帕替尼', 'change_type': 'start'},
      ],
    );
    expect(
      find.textContaining('用药变更节点：2026-06-01、2026-07-01'),
      findsOneWidget,
    );
  });
}
