import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/ui/disclaimer.dart';

/// T7：非诊断/非治疗声明组件回归。
void main() {
  testWidgets('DisclaimerFooter 渲染非诊断声明', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DisclaimerFooter())),
    );
    await tester.pump();

    expect(find.text(kNonMedicalDisclaimer), findsOneWidget);
    expect(kNonMedicalDisclaimer, contains('非诊断'));
    expect(kNonMedicalDisclaimer, contains('非治疗建议'));
    expect(kNonMedicalDisclaimer, contains('遵医嘱'));

    // V13-01：边界回指与 §1.5 三边界关键词同屏可见。
    expect(find.text(kBoundaryRef), findsOneWidget);
    for (final kw in ['只记录', '只提醒', '只描述趋势', '不写诊断结论', '不写治疗建议']) {
      expect(kBoundaryRef, contains(kw), reason: '边界回指缺少关键词 $kw');
    }
  });
}
