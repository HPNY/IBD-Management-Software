import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/report/annual_report.dart';
import 'package:ibd_mobile/core/ui/cards.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/analysis/annual_report_page.dart';
import 'package:ibd_mobile/features/medication/medication_page.dart';

/// U2（P2-E）：年度报告页 / 用药管理页的语义色必须取自当前 ThemeData 的
/// IbdPalette（context.ibd.*）。浅色与深色各渲染一遍，断言颜色随主题切换，
/// 不再落回硬编码的 Colors.grey / Colors.orange / Colors.black54 等固定值。

class _FakeReportBuilder extends AnnualReportBuilder {
  _FakeReportBuilder({this.failures = const []});

  /// 按调用次序消费：null 表示成功，非 null 表示该次 build 抛出此异常。
  final List<Object?> failures;
  int calls = 0;

  @override
  Future<AnnualReport> build({int? year}) async {
    final i = calls++;
    if (i < failures.length && failures[i] != null) throw failures[i]!;
    return AnnualReport(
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
}

class _FakeTrendBuilder extends AnnualTrendBuilder {
  _FakeTrendBuilder(this.series, {this.fail = false});

  final List<AnnualTrendSeries> series;
  final bool fail;
  int calls = 0;

  @override
  Future<List<AnnualTrendSeries>> build({required int year}) async {
    calls++;
    if (fail) throw Exception('趋势库不可用');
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

Future<void> _pumpThemed(
  WidgetTester tester,
  Widget home, {
  required Brightness brightness,
}) async {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildIbdTheme(),
    darkTheme: buildIbdDarkTheme(),
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    home: home,
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Text _textWidget(WidgetTester tester, Finder finder) =>
    tester.widget<Text>(finder);

Finder _trendPainterFinder() => find.byWidgetPredicate((w) =>
    w is CustomPaint &&
    w.painter != null &&
    w.painter.runtimeType.toString() == '_AnnualTrendPainter');

void _expectMedicationPalette(WidgetTester tester, IbdPalette p) {
  expect(find.byType(IbdSectionHeader), findsNWidgets(3));
  for (final title in ['注射用药', '当前用药', '用药历史']) {
    final t = _textWidget(tester, find.text(title));
    expect(t.style?.color, p.textPrimary, reason: '$title 标题色');
    expect(t.style?.fontWeight, FontWeight.w700);
    expect(t.style?.fontSize, 16);
  }
  for (final sub in ['来自「注射排期」的药品', '按开始时间']) {
    final t = _textWidget(tester, find.text(sub));
    expect(t.style?.color, p.textSecondary, reason: '$sub 说明色');
    expect(t.style?.fontSize, 12);
  }
  final countSub = _textWidget(tester, find.textContaining('项（口服/其他）'));
  expect(countSub.style?.color, p.textSecondary);
  expect(find.widgetWithText(TextButton, '去排期'), findsOneWidget);
  expect(find.widgetWithText(TextButton, '服药打卡'), findsOneWidget);
}

void main() {
  testWidgets('U2 深色：年度报告页提示/摘要/趋势图取深色语义色', (tester) async {
    const p = IbdPalette.dark;
    final c = _series('超敏C反应蛋白', [18, 6.5, 12], unit: 'mg/L');
    final s = _series('血沉', [22], unit: 'mm/h');
    await _pumpThemed(
      tester,
      AnnualReportPage(
        builder: _FakeReportBuilder(),
        trends: _FakeTrendBuilder([c, s]),
      ),
      brightness: Brightness.dark,
    );

    final year = AnnualReportBuilder.defaultRecentCompleteYear();
    expect(
      Theme.of(tester.element(find.byType(AnnualReportPage))).brightness,
      Brightness.dark,
    );
    expect(
      _textWidget(
        tester,
        find.text('默认展示 $year 年（最近完整年），可用箭头切换。'),
      ).style?.color,
      p.textSecondary,
    );
    expect(
      _textWidget(
        tester,
        find.text('$year 年 · 只呈现记录值，不判断缓解/达标。'),
      ).style?.color,
      p.textSecondary,
    );
    final summary = '${c.summary}（mg/L）';
    expect(find.text(summary), findsOneWidget);
    expect(
        _textWidget(tester, find.text(summary)).style?.color, p.textSecondary);
    expect(p.textSecondary, isNot(IbdPalette.light.textSecondary));

    final chart = _trendPainterFinder();
    expect(chart, findsOneWidget);
    final dynamic painter = tester.widget<CustomPaint>(chart).painter;
    expect(painter.lineColor, p.brandInk);
    expect(painter.labelColor, p.textSecondary);
    expect(painter.gridColor, p.divider);
    expect(painter.lineColor, isNot(IbdPalette.light.brandInk));
    expect(painter.gridColor, isNot(IbdPalette.light.divider));

    // 单点指标：不出趋势线，提示文字同样取深色 textSecondary。
    await tester.tap(find.text('血沉'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    const singleHint = '本年度该指标只有 1 个数据点，暂不出趋势线。';
    expect(_textWidget(tester, find.text(singleHint)).style?.color,
        p.textSecondary);
    expect(_textWidget(tester, find.text('${s.summary}（mm/h）')).style?.color,
        p.textSecondary);
    expect(chart, findsNothing);
  });

  testWidgets('U2 浅色：年度报告页仍取浅色语义色', (tester) async {
    const p = IbdPalette.light;
    final c = _series('血红蛋白', [120, 130], unit: 'g/L');
    await _pumpThemed(
      tester,
      AnnualReportPage(
        builder: _FakeReportBuilder(),
        trends: _FakeTrendBuilder([c]),
      ),
      brightness: Brightness.light,
    );

    final year = AnnualReportBuilder.defaultRecentCompleteYear();
    expect(
      Theme.of(tester.element(find.byType(AnnualReportPage))).brightness,
      Brightness.light,
    );
    expect(
      _textWidget(
        tester,
        find.text('默认展示 $year 年（最近完整年），可用箭头切换。'),
      ).style?.color,
      p.textSecondary,
    );
    final summary = '${c.summary}（g/L）';
    expect(
        _textWidget(tester, find.text(summary)).style?.color, p.textSecondary);
    final dynamic painter =
        tester.widget<CustomPaint>(_trendPainterFinder()).painter;
    expect(painter.lineColor, p.brandInk);
    expect(painter.labelColor, p.textSecondary);
    expect(painter.gridColor, p.divider);
  });

  testWidgets('U2 深色：年度报告页生成失败/趋势降级提示取 danger', (tester) async {
    const p = IbdPalette.dark;
    await _pumpThemed(
      tester,
      AnnualReportPage(
        builder: _FakeReportBuilder(failures: [null, Exception('库被锁')]),
        trends: _FakeTrendBuilder(const [], fail: true),
      ),
      brightness: Brightness.dark,
    );

    const trendErr = '趋势数据读取失败：趋势库不可用';
    expect(_textWidget(tester, find.text(trendErr)).style?.color, p.danger);

    // 再次生成：报告失败但旧报告仍在 → 顶部行内错误文案，不替换整页。
    await tester.tap(find.text('重新生成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_textWidget(tester, find.text('生成失败：库被锁')).style?.color, p.danger);
    expect(_textWidget(tester, find.text(trendErr)).style?.color, p.danger);
    expect(p.danger, isNot(IbdPalette.light.danger));
  });

  testWidgets('U2 深色：用药管理页标题/说明取深色语义色且走共享 IbdSectionHeader', (tester) async {
    await _pumpThemed(
      tester,
      const MedicationPage(),
      brightness: Brightness.dark,
    );
    expect(
      Theme.of(tester.element(find.byType(MedicationPage))).brightness,
      Brightness.dark,
    );
    expect(IbdPalette.dark.textPrimary, isNot(IbdPalette.light.textPrimary));
    _expectMedicationPalette(tester, IbdPalette.dark);
  });

  testWidgets('U2 浅色：用药管理页标题/说明取浅色语义色且走共享 IbdSectionHeader', (tester) async {
    await _pumpThemed(
      tester,
      const MedicationPage(),
      brightness: Brightness.light,
    );
    _expectMedicationPalette(tester, IbdPalette.light);
  });
}
