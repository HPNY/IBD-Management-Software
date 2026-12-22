import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

/// V13-24：解析结果 → 日期 + 来源的接线（四层优先级逻辑本身在 lab_date_test）。
void main() {
  Future<void> pump(WidgetTester tester, LabEntryPage page) async {
    tester.view.physicalSize = const Size(390, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump();
    await tester.pump();
  }

  const seed = [
    {
      'nameNorm': '超敏C反应蛋白',
      'nameRaw': 'hs-CRP',
      'value': 3.1,
      'valueText': '3.1',
      'unit': 'mg/L',
      'refMax': 5.0,
    },
  ];

  testWidgets('文件名带日期 → 日期框自动填入并显示来源「文件名」', (tester) async {
    await pump(
      tester,
      const LabEntryPage(
        emphasizeParse: true,
        seedParsedItems: seed,
        seedFileName: '血常规_2024.03.05.pdf',
      ),
    );

    expect(find.text('2024-03-05'), findsOneWidget);
    expect(find.textContaining('来源：文件名'), findsOneWidget);
    // 不出现「手工录入」来源（说明确实走了第 4 层）。
    expect(find.textContaining('来源：手工录入'), findsNothing);
  });

  testWidgets('报告里没有日期 → 不填假日期，来源仍是手工录入', (tester) async {
    await pump(
      tester,
      const LabEntryPage(
        emphasizeParse: true,
        seedParsedItems: seed,
        seedFileName: '血常规报告.pdf',
      ),
    );

    // 没有命中任何一层：不能出现任何「来源：文件名/样本号…」的自动标记。
    expect(find.textContaining('来源：文件名'), findsNothing);
    expect(find.textContaining('来源：样本号'), findsNothing);
    expect(find.textContaining('来源：采集日期'), findsNothing);
    expect(find.textContaining('来源：报告时间'), findsNothing);
    expect(find.textContaining('来源：手工录入'), findsOneWidget);
    // 日期框仍是默认的今天，而不是从文件名里硬凑出来的日期。
    expect(find.text('2024-03-05'), findsNothing);
  });
}
