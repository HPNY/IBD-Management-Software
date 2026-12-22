import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/injection/injection_schedule.dart';
import 'package:ibd_mobile/features/injection/injection_schedule_ui.dart';

void main() {
  testWidgets('下次注射卡片：预约优先 + 参考位移提示 + 清除预约', (tester) async {
    var picked = 0;
    var cleared = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NextInjectionCard(
            next: const NextInjection(
              date: '2026-03-06',
              fromAppointment: true,
              referenceNote: '与 8 周参考值（2026-04-26）相差 7 天，已按预约延后记录，未改动医嘱',
            ),
            onPick: () => picked++,
            onClear: () => cleared++,
          ),
        ),
      ),
    );
    expect(find.text('下次注射（医嘱优先）'), findsOneWidget);
    expect(find.text('2026-03-06'), findsOneWidget);
    expect(find.text('来自预约（医嘱优先）'), findsOneWidget);
    expect(find.textContaining('未改动医嘱'), findsOneWidget);
    expect(find.text('清除预约'), findsOneWidget);

    await tester.tap(find.text('修改下次预约'));
    await tester.tap(find.text('清除预约'));
    expect(picked, 1);
    expect(cleared, 1);
  });

  testWidgets('未设预约时只显示计划日期，不显示清除入口', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NextInjectionCard(
            next: NextInjection(date: '2026-03-01', fromAppointment: false),
          ),
        ),
      ),
    );
    expect(find.text('按 8 周计划推算'), findsOneWidget);
    expect(find.text('2026-03-01'), findsOneWidget);
    expect(find.text('清除预约'), findsNothing);
  });

  testWidgets('完成注射对话框：偏差≥1 天可选理由，准时只显示偏差', (tester) async {
    InjectionCompletionInput? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                saved = await showCompleteInjectionDialog(
                  ctx,
                  planned: '2026-03-01',
                  appointment: '2026-03-06',
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('记录这次注射'), findsOneWidget);
    expect(find.text('计划 2026-03-01 · 预约 2026-03-06'), findsOneWidget);
    // 实际日期默认今天，与预约相差至少 1 天 → 出现选填理由区。
    expect(find.textContaining('可补一句理由'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
    expect(find.text('偏差原因（选填）'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
  });
}
