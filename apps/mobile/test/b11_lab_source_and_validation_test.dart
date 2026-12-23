import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/lab/lab_record_key.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';
import 'package:ibd_mobile/features/lab/lab_records_page.dart';

/// B11 / S8-2：检验页两处小体验回归。
/// - S2-F2：记录卡副标题把 labs.source 内部枚举显示为中文用户文案；
/// - S2-F3：录入页空表 + 非法日期同现时，优先显示日期错误，不再被 items 掩盖。
void main() {
  group('S2-F2 检验记录卡来源标签', () {
    testWidgets('manual 渲染为「手工录入」，页面不出现裸 manual', (tester) async {
      final repo = _RecordsFakeLabRepo([
        _labRow(id: 'lab-manual', date: '2026-12-20', source: 'manual'),
      ]);
      await _pumpRecords(tester, repo);

      expect(find.text('2026-12-20 · 未填医院'), findsOneWidget);
      expect(find.text('1 项 · 来源 手工录入'), findsOneWidget);
      expect(find.textContaining('manual'), findsNothing);
    });

    testWidgets('skill/ai 均显示「报告解析」，import 显示「备份导入」，未知值不回显',
        (tester) async {
      final repo = _RecordsFakeLabRepo([
        _labRow(id: 'lab-skill', date: '2026-12-01', source: 'skill'),
        _labRow(id: 'lab-ai', date: '2026-12-02', source: 'ai'),
        _labRow(id: 'lab-import', date: '2026-12-03', source: 'import'),
        _labRow(id: 'lab-unknown', date: '2026-12-04', source: 'legacy_x'),
      ]);
      await _pumpRecords(tester, repo);

      expect(find.text('1 项 · 来源 报告解析'), findsNWidgets(2));
      expect(find.text('1 项 · 来源 备份导入'), findsOneWidget);
      expect(find.text('1 项 · 来源 其他来源'), findsOneWidget);
      expect(find.textContaining('来源 skill'), findsNothing);
      expect(find.textContaining('来源 ai'), findsNothing);
      expect(find.textContaining('来源 import'), findsNothing);
      expect(find.textContaining('legacy_x'), findsNothing);
    });

    testWidgets('缺省/空串显示「手工录入」，历史值 pdf/parse 归入「报告解析」', (tester) async {
      final repo = _RecordsFakeLabRepo([
        _labRow(id: 'lab-null', date: '2026-12-05', source: null),
        _labRow(id: 'lab-blank', date: '2026-12-06', source: '  '),
        _labRow(id: 'lab-pdf', date: '2026-12-07', source: 'pdf'),
        _labRow(id: 'lab-parse', date: '2026-12-08', source: 'PARSE'),
      ]);
      await _pumpRecords(tester, repo);

      expect(find.text('1 项 · 来源 手工录入'), findsNWidgets(2));
      expect(find.text('1 项 · 来源 报告解析'), findsNWidgets(2));
    });
  });

  group('S2-F3 空表与日期校验顺序', () {
    testWidgets('空表 + 非法日期 2024-13-45：不入库，优先显示日期错误而不报 items 错误',
        (tester) async {
      final repo = _EntryFakeLabRepo();
      await _pumpEntry(tester, LabEntryPage(labRepo: repo));
      await _setDate(tester, '2024-13-45');
      await _tapSave(tester);

      expect(repo.saved, isEmpty);
      // 行内 _error + SnackBar，至少日期文案可见。
      expect(find.textContaining('检验日期无效'), findsWidgets);
      expect(find.textContaining('请至少填写一项检验结果'), findsNothing);
    });

    testWidgets('空表 + 合法日期 2024-03-05：仍提示「请至少填写一项检验结果」，无日期错误',
        (tester) async {
      final repo = _EntryFakeLabRepo();
      await _pumpEntry(tester, LabEntryPage(labRepo: repo));
      await _setDate(tester, '2024-03-05');
      await _tapSave(tester);

      expect(repo.saved, isEmpty);
      expect(find.textContaining('请至少填写一项检验结果'), findsOneWidget);
      expect(find.textContaining('检验日期无效'), findsNothing);
    });

    testWidgets('空表 + 合法日期变体 2024/3/5：仍提示 items 错误，未保存前不改写日期输入',
        (tester) async {
      final repo = _EntryFakeLabRepo();
      await _pumpEntry(tester, LabEntryPage(labRepo: repo));
      await _setDate(tester, '2024/3/5');
      await _tapSave(tester);

      expect(repo.saved, isEmpty);
      expect(find.textContaining('请至少填写一项检验结果'), findsOneWidget);
      expect(find.textContaining('检验日期无效'), findsNothing);
      // 与调整前一致：items 为空直接返回，不提前回写日期框。
      expect(find.text('2024/3/5'), findsOneWidget);
    });

    testWidgets('已填项 + 非法日期：仍拦截、提示日期错误，不入库', (tester) async {
      final repo = _EntryFakeLabRepo();
      await _pumpEntry(
        tester,
        LabEntryPage(
          labRepo: repo,
          emphasizeParse: true,
          seedParsedItems: _seedParsedItems,
        ),
      );
      await _setDate(tester, '2024-13-45');
      await _tapSave(tester);

      expect(repo.saved, isEmpty);
      expect(find.textContaining('检验日期无效'), findsWidgets);
      expect(find.textContaining('请至少填写一项检验结果'), findsNothing);
    });

    testWidgets('已填项 + 合法日期：顺序调整后仍正常入库', (tester) async {
      final repo = _EntryFakeLabRepo();
      await _pumpEntry(
        tester,
        LabEntryPage(
          labRepo: repo,
          emphasizeParse: true,
          seedParsedItems: _seedParsedItems,
        ),
      );
      await _setDate(tester, '2024-03-05');
      await _tapSave(tester);

      expect(repo.saved, hasLength(1));
      expect(repo.saved.single['date'], '2024-03-05');
      expect(find.textContaining('检验日期无效'), findsNothing);
      expect(find.textContaining('请至少填写一项检验结果'), findsNothing);
    });
  });
}

const List<Map<String, dynamic>> _seedParsedItems = [
  {
    'nameNorm': '超敏C反应蛋白',
    'nameRaw': 'hs-CRP',
    'value': 3.1,
    'valueText': '3.1',
    'unit': 'mg/L',
    'refMax': 5.0,
  },
];

/// 折叠态记录卡需要的字段与 lab_item_edit_test.dart 的夹具一致；
/// hospital 留空以复现走查 T5 的「未填医院」场景。
Map<String, dynamic> _labRow({
  required String id,
  required String date,
  String? source,
}) =>
    {
      'id': id,
      'date': date,
      'hospital': null,
      'source': source,
      'items': [
        {
          'id': '$id-item-1',
          'name_norm': '超敏C反应蛋白',
          'name_raw': '超敏C反应蛋白',
          'value': 3.1,
          'unit': 'mg/L',
          'ref_max': 5.0,
          'flag': null,
          'corrected': 0,
        },
      ],
    };

Future<void> _pumpRecords(WidgetTester tester, _RecordsFakeLabRepo repo) async {
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: buildIbdTheme(), home: LabRecordsPage(labRepo: repo)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpEntry(WidgetTester tester, LabEntryPage page) async {
  tester.view.physicalSize = const Size(420, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
}

Future<void> _tapSave(WidgetTester tester) async {
  final btn = find.text('保存本次检验到本机');
  await tester.scrollUntilVisible(
    btn,
    300,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 200,
  );
  await tester.tap(btn);
  await tester.pumpAndSettle();
}

Future<void> _setDate(WidgetTester tester, String value) async {
  await tester.enterText(find.byKey(const Key('lab-entry-date-field')), value);
  await tester.pump();
}

class _RecordsFakeLabRepo extends LabRepository {
  _RecordsFakeLabRepo(this._labs);

  final List<Map<String, dynamic>> _labs;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => _labs;

  @override
  Future<List<List<Map<String, dynamic>>>> duplicateGroups() async => [];
}

class _EntryFakeLabRepo extends LabRepository {
  final List<Map<String, dynamic>> saved = [];
  final List<String> dateSources = [];

  @override
  Future<RecordInsertResult> insertWithDedupe({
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
    return const RecordInsertResult.created('lab-test');
  }

  @override
  Future<void> setDateSource(String labId, String source) async {
    dateSources.add(source);
  }
}
