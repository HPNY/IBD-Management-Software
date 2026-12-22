import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/diagnostics/data_integrity_check.dart';
import 'package:ibd_mobile/features/settings/data_check_page.dart';

Future<DataIntegrityReport> _report() async => DataIntegrityReport(
      checks: [
        IntegrityCheck(
          id: 'version',
          title: kIntegrityCheckTitles['version']!,
          status: IntegrityStatus.pass,
          detail: '库版本 ${29}，与本版本一致。',
        ),
        IntegrityCheck(
          id: 'reviewQueue',
          title: kIntegrityCheckTitles['reviewQueue']!,
          status: IntegrityStatus.fail,
          detail: '待核对 2 条（解析失败或未解析出指标）。',
          fix: IntegrityFix.reviewQueue,
        ),
        IntegrityCheck(
          id: 'injectionDue',
          title: kIntegrityCheckTitles['injectionDue']!,
          status: IntegrityStatus.unknown,
          detail: '尚无注射记录，无法判定下次注射日期。',
        ),
      ],
      ranAt: DateTime(2026, 12, 22),
    );

Widget _page(Future<DataIntegrityReport> Function() runner) =>
    MaterialApp(home: DataCheckPage(runner: runner));

void main() {
  testWidgets('三态都渲染，失败项给修复入口', (tester) async {
    await tester.pumpWidget(_page(_report));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.text('通过 1 项 · 失败 1 项 · 无法判定 1 项'), findsOneWidget);
    expect(find.text('失败'), findsOneWidget);
    expect(find.text('无法判定'), findsOneWidget);
    expect(find.text('待核对 2 条（解析失败或未解析出指标）。'), findsOneWidget);
    expect(find.text('去待核对队列处理'), findsOneWidget);
    // 通过的项不给入口，避免误以为需要处理。
    expect(find.text('库版本 29，与本版本一致。'), findsOneWidget);
  });

  testWidgets('重新自检会重跑并刷新结论', (tester) async {
    var calls = 0;
    Future<DataIntegrityReport> runner() async {
      calls++;
      return _report();
    }

    await tester.pumpWidget(_page(runner));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(calls, 1);

    await tester.tap(find.byTooltip('重新自检'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(calls, 2);
  });
}
