import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/report/annual_report.dart';
import 'package:ibd_mobile/features/analysis/annual_report_page.dart';

class _FakeReportBuilder extends AnnualReportBuilder {
  @override
  Future<AnnualReport> build({int? year}) async => AnnualReport(
        year: year ?? 2026,
        labCount: 0,
        medChanges: 0,
        symptomDays: 0,
        injectionCount: 0,
        avgPain: null,
        labs: const [],
        meds: const [],
      );
}

class _FakeTrends extends AnnualTrendBuilder {
  _FakeTrends(this.series);

  final List<AnnualTrendSeries> series;
  int calls = 0;

  @override
  Future<List<AnnualTrendSeries>> build({required int year}) async {
    calls++;
    return series;
  }
}

AnnualTrendSeries _series(String metric, List<double> values,
    {String unit = ''}) {
  return AnnualTrendSeries(
    metric: metric,
    unit: unit,
    points: [
      for (var i = 0; i < values.length; i++)
        AnnualTrendPoint(date: '2026-0${i + 1}-01', value: values[i]),
    ],
  );
}

Future<void> _pump(WidgetTester tester,
    {List<AnnualTrendSeries>? series}) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final trends = _FakeTrends(series ?? const []);
  await tester.pumpWidget(MaterialApp(
    home: AnnualReportPage(
      builder: _FakeReportBuilder(),
      trends: trends,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('R14-08：年报页显示年度关键指标趋势图与记录值摘要', (tester) async {
    await _pump(tester, series: [
      _series('超敏C反应蛋白', [18, 6.5, 12], unit: 'mg/L'),
      _series('血红蛋白', [120, 130], unit: 'g/L'),
    ]);

    expect(find.text('年度关键指标趋势'), findsOneWidget);
    expect(find.textContaining('不判断缓解/达标'), findsOneWidget);
    expect(find.text('超敏C反应蛋白'), findsOneWidget);
    expect(find.text('血红蛋白'), findsOneWidget);
    expect(
        find.textContaining('3 个点 · min 6.5 · max 18（mg/L）'), findsOneWidget);

    // 切换指标后摘要跟随切换。
    await tester.tap(find.text('血红蛋白'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
        find.textContaining('2 个点 · min 120 · max 130（g/L）'), findsOneWidget);
  });

  testWidgets('R14-08：单点指标提示暂不出趋势线', (tester) async {
    await _pump(tester, series: [
      _series('血沉', [22]),
    ]);
    expect(find.textContaining('只有 1 个数据点，暂不出趋势线'), findsOneWidget);
  });

  testWidgets('R14-08：本年度无指标数据时不显示趋势卡', (tester) async {
    await _pump(tester);
    expect(find.text('年度关键指标趋势'), findsNothing);
    expect(find.text('分享年度报告'), findsOneWidget);
  });
}
