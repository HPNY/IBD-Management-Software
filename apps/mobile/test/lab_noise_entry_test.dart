import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

Future<void> pump(WidgetTester tester, LabEntryPage page) async {
  tester.view.physicalSize = const Size(390, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
  await tester.pump();
}

Map<String, dynamic> parsed({
  required String name,
  required Object value,
  String unit = '',
  double? refMax,
}) =>
    {
      'nameNorm': name,
      'nameRaw': name,
      'value': value,
      'valueText': '$value',
      'unit': unit,
      'refMin': null,
      'refMax': refMax,
    };

void main() {
  testWidgets('V13-26：病案号行不进表单，解析日志显示过滤计数', (tester) async {
    await pump(
      tester,
      const LabEntryPage(
        emphasizeParse: true,
        seedParsedItems: [
          {'nameNorm': '病案号', 'value': '13070186', 'valueText': '13070186'},
          {
            'nameNorm': '超敏C反应蛋白',
            'value': 3.1,
            'valueText': '3.1',
            'unit': 'mg/L',
            'refMax': 5.0,
          },
        ],
      ),
    );
    expect(find.text('解析待确认项'), findsOneWidget);
    expect(find.textContaining('超敏C反应蛋白'), findsWidgets);
    // 病案号被过滤：只剩 1 个待确认项（表单里没有「病案号」这一行）。
    expect(find.text('解析 1 项'), findsOneWidget);
    expect(find.text('病案号'), findsNothing);
    expect(
      find.textContaining('已过滤 1 条非检验数值'),
      findsWidgets,
    );
  });

  testWidgets('V13-26：整份只解析出病案号时给出明确说明', (tester) async {
    await pump(
      tester,
      const LabEntryPage(
        emphasizeParse: true,
        seedParsedItems: [
          {'nameNorm': '病案号', 'value': '13070186', 'valueText': '13070186'},
        ],
      ),
    );
    expect(find.textContaining('已过滤 1 条非检验数值'), findsWidgets);
    // 解析日志会写明被滤掉的是哪一条（但表单里没有这一行）。
    expect(find.textContaining('长数字流水号「13070186」'), findsOneWidget);
    expect(find.text('病案号'), findsNothing);
  });
}
