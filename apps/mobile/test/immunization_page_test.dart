import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/features/records/immunization_page.dart';

class _FakeImmunizationRepo extends ImmunizationRepository {
  final List<Map<String, dynamic>> rows = [];
  final List<Map<String, dynamic>> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll({String? category}) async {
    final code = immunizationCategoryFromCode(category)?.code;
    return [
      for (final r in rows)
        if (code == null || r['category'] == code) r,
    ];
  }

  @override
  Future<String> insert({
    required String date,
    String? category,
    required String item,
    int? doseNo,
    String? result,
    String? note,
  }) async {
    final row = {
      'id': 'i${rows.length + 1}',
      'record_date': date,
      'category': immunizationCategoryOrDefault(category).code,
      'item': item,
      'dose_no': doseNo,
      'result': result,
      'note': note,
    };
    rows.add(row);
    inserted.add(row);
    return '${row['id']}';
  }
}

Future<void> _pump(WidgetTester tester, ImmunizationRepository repo) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: ImmunizationPage(repo: repo)));
  await tester.pump();
  await tester.pump();
}

/// U5 / P1-5：前 N 次读取必抛（模拟 SQLCipher 异常），之后恢复正常。
class _FlakyImmunizationRepo extends ImmunizationRepository {
  _FlakyImmunizationRepo(this.failuresLeft);

  int failuresLeft;
  int calls = 0;

  @override
  Future<List<Map<String, dynamic>>> listAll({String? category}) async {
    calls++;
    if (failuresLeft > 0) {
      failuresLeft--;
      throw Exception('database is locked');
    }
    return const [];
  }
}

Future<void> _addOne(
  WidgetTester tester, {
  required String item,
  String? categoryLabel,
  String? dose,
  String? result,
}) async {
  await tester.tap(find.text('记录一条接种或筛查'));
  await tester.pumpAndSettle();
  expect(find.text('保存记录'), findsOneWidget);

  if (categoryLabel != null) {
    await tester
        .tap(find.byType(DropdownButtonFormField<ImmunizationCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(categoryLabel).last);
    await tester.pumpAndSettle();
  }

  await tester.enterText(
    find.widgetWithText(TextField, '项目'),
    item,
  );
  if (dose != null) {
    await tester.enterText(
      find.widgetWithText(TextField, '剂次（可选）'),
      dose,
    );
  }
  if (result != null) {
    await tester.enterText(
      find.widgetWithText(TextField, '结果（可选）'),
      result,
    );
  }
  await tester.tap(find.text('保存记录'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  group('U5 读取失败错误态（P1-5 第 8 页）', () {
    testWidgets('读取失败：走 ibdErrorMessage 清洗并给重试入口，不显示空态', (tester) async {
      final repo = _FlakyImmunizationRepo(1);
      await _pump(tester, repo);

      // 文案经 ibdErrorMessage：剥掉 Exception: 包装，只留可读原因。
      expect(find.text('读取记录失败：database is locked'), findsOneWidget);
      expect(find.textContaining('Exception:'), findsNothing);
      expect(find.text('重试'), findsOneWidget);
      // 读取失败 ≠ 没记录：不得同时渲染「暂无记录」空态。
      expect(find.textContaining('暂无记录'), findsNothing);
    });

    testWidgets('点重试后恢复：错误条消失，空态与新增入口正常', (tester) async {
      final repo = _FlakyImmunizationRepo(1);
      await _pump(tester, repo);
      expect(find.text('重试'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();

      expect(repo.calls, 2);
      expect(find.textContaining('读取记录失败'), findsNothing);
      expect(find.text('重试'), findsNothing);
      expect(find.textContaining('暂无记录'), findsOneWidget);
      expect(find.text('记录一条接种或筛查'), findsOneWidget);
    });
  });

  testWidgets('空态文案中性：不催促、不建议接种', (tester) async {
    await _pump(tester, _FakeImmunizationRepo());
    expect(find.textContaining('暂无记录'), findsOneWidget);
    expect(find.textContaining('建议接种'), findsNothing);
    expect(find.textContaining('需要补种'), findsNothing);
    expect(find.textContaining('应接种'), findsNothing);
    expect(find.textContaining('咨询医生'), findsOneWidget);
  });

  testWidgets('疫苗可录入剂次与结果', (tester) async {
    final repo = _FakeImmunizationRepo();
    await _pump(tester, repo);
    await _addOne(tester, item: '流感疫苗', dose: '1', result: '已完成');

    expect(repo.inserted, hasLength(1));
    expect(repo.inserted.first['category'], 'vaccine');
    expect(repo.inserted.first['item'], '流感疫苗');
    expect(repo.inserted.first['dose_no'], 1);
    expect(find.textContaining('流感疫苗'), findsWidgets);
    expect(find.text('疫苗 1'), findsOneWidget);
  });

  testWidgets('筛查可录入结果，剂次留空', (tester) async {
    final repo = _FakeImmunizationRepo();
    await _pump(tester, repo);
    await _addOne(
      tester,
      item: '结核筛查',
      categoryLabel: '感染筛查',
      result: '阴性',
    );

    expect(repo.inserted.first['category'], 'screening');
    expect(repo.inserted.first['dose_no'], isNull);
    expect(find.text('感染筛查 1'), findsOneWidget);
    expect(find.textContaining('结核筛查'), findsWidgets);

    await tester.tap(find.text('感染筛查 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('结核筛查'), findsWidgets);
  });

  testWidgets('不填项目不给保存，剂次填字母也给提示', (tester) async {
    final repo = _FakeImmunizationRepo();
    await _pump(tester, repo);

    await tester.tap(find.text('记录一条接种或筛查'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存记录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请填写项目'), findsOneWidget);
    expect(repo.inserted, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, '项目'),
      '流感疫苗',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '剂次（可选）'),
      '第一针',
    );
    await tester.tap(find.text('保存记录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('剂次请填正整数'), findsOneWidget);
    expect(repo.inserted, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, '剂次（可选）'),
      '1',
    );
    await tester.tap(find.text('保存记录'));
    await tester.pumpAndSettle();
    expect(repo.inserted, hasLength(1));
  });
}
