import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';

class _FakeLabRepository extends LabRepository {
  final List<Map<String, dynamic>> saved = [];

  @override
  Future<String> insert({
    required String date,
    String? hospital,
    String source = 'manual',
    required List<Map<String, dynamic>> items,
  }) async {
    saved.add({
      'date': date,
      'hospital': hospital,
      'source': source,
      'items': items,
    });
    return 'lab-trace-1';
  }
}

Future<void> _pumpEntry(WidgetTester tester, LabEntryPage page) async {
  tester.view.physicalSize = const Size(390, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('V13-11：解析项展示置信度/命中别名/来源文件，无样本显示暂无', (tester) async {
    final repo = _FakeLabRepository();
    await _pumpEntry(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedEngine: 'ai',
        seedParsedItems: const [
          {
            'nameNorm': '超敏C反应蛋白',
            'nameRaw': 'hs-CRP',
            'value': 8.2,
            'valueText': '8.2',
            'unit': 'mg/L',
            'refMax': 5.0,
            'confidence': 0.92,
            'aliasesHit': 'hs-CRP',
            'sourcePdf': '报告.pdf',
          },
          {
            // 旧数据/引擎未给置信度：不显示 0，也不显示 100%。
            'nameNorm': '血沉',
            'nameRaw': 'ESR',
            'value': 18,
            'valueText': '18',
            'unit': 'mm/h',
          },
        ],
      ),
    );

    expect(find.textContaining('置信度 0.92'), findsOneWidget);
    expect(find.textContaining('别名 hs-CRP'), findsOneWidget);
    expect(find.textContaining('来源 报告.pdf'), findsOneWidget);
    expect(find.textContaining('解析准确率：暂无'), findsOneWidget);
    // 无追溯字段的项不显示「置信度」。
    expect(find.textContaining('置信度'), findsOneWidget);
  });

  testWidgets('V13-11：保存时记录是否被人工改动（corrected）', (tester) async {
    final repo = _FakeLabRepository();
    await _pumpEntry(
      tester,
      LabEntryPage(
        labRepo: repo,
        emphasizeParse: true,
        seedParsedEngine: 'skill',
        seedParsedItems: const [
          {
            'nameNorm': '超敏C反应蛋白',
            'nameRaw': 'hs-CRP',
            'value': 8.2,
            'valueText': '8.2',
            'unit': 'mg/L',
            'refMax': 5.0,
            'confidence': 1.0,
          },
          {
            'nameNorm': '血沉',
            'nameRaw': 'ESR',
            'value': 18,
            'valueText': '18',
            'unit': 'mm/h',
          },
        ],
      ),
    );

    // 只改第一项：8.2 → 9.1。
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '9.1');
    await tester.pump();

    await tester.tap(find.text('保存本次检验到本机'));
    await tester.pumpAndSettle();

    expect(repo.saved, hasLength(1));
    final items = repo.saved.first['items'] as List<Map<String, dynamic>>;
    expect(items, hasLength(2));
    final crp = items.firstWhere((e) => e['nameNorm'] == '超敏C反应蛋白');
    final esr = items.firstWhere((e) => e['nameNorm'] == '血沉');
    expect(crp['corrected'], isTrue);
    expect(crp['confidence'], 1.0);
    expect(esr['corrected'], isFalse);
    expect(esr['confidence'], isNull);
  });
}
