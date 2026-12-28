// U4=B：DisclaimerFooter 必挂清单的渲染守卫（就诊摘要页）。
//
// 源码级清单断言见 boundary_copy_test.dart；本文件补验 VisitSummaryPage
// 实际渲染时页脚常驻可见。约定同 encounter_summary_test.dart：注入 loader，
// 禁止 pumpAndSettle，只 pump 固定次数。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/ui/copy_policy.dart';
import 'package:ibd_mobile/core/ui/disclaimer.dart';
import 'package:ibd_mobile/features/analysis/clinical_pages.dart';

void main() {
  testWidgets('就诊摘要页渲染时可见 DisclaimerFooter 与完整声明文案', (tester) async {
    expect(kInterpretationPages, contains('clinical_pages.dart'));
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: VisitSummaryPage(
          loader: () async => composeVisitSummary(now: DateTime(2026, 12, 22)),
        ),
      ),
    );
    // 禁止 pumpAndSettle；固定 pump 三次让异步 loader 落地。
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byType(DisclaimerFooter), findsOneWidget);
    expect(find.text(kNonMedicalDisclaimer), findsOneWidget);
    expect(find.text(kBoundaryRef), findsOneWidget);
    final footerRect = tester.getRect(find.byType(DisclaimerFooter));
    expect(footerRect.top, greaterThanOrEqualTo(0));
    expect(footerRect.bottom, lessThanOrEqualTo(2400));
  });
}
