import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/lab/lab_records_page.dart';

/// P1-3：检验记录页逐条改「值 + 单位」。
///
/// 用假仓库跑（真实 sqflite ffi 的 I/O 不能在 widget 测试的 FakeAsync 里
/// 直接 await，会永久挂起）；仓储层的落库口径由
/// `lab_item_update_repo_test.dart` 覆盖。
class _FakeLabRepo extends LabRepository {
  _FakeLabRepo(this._labs);

  final List<Map<String, dynamic>> _labs;

  /// 每次调用记一条 `itemId|valueText|unit`，unit 为空时记 `<null>`。
  final List<String> calls = [];

  Map<String, dynamic> _labsFirstItem() =>
      ((_labs.first['items'] as List).cast<Map<String, dynamic>>()).first;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => _labs;

  @override
  Future<List<List<Map<String, dynamic>>>> duplicateGroups() async => [];

  @override
  Future<void> updateItemValue(
    String itemId, {
    required String valueText,
    String? unit,
  }) async {
    calls.add('$itemId|$valueText|${unit ?? '<null>'}');
    final items = (_labs.first['items'] as List).cast<Map<String, dynamic>>();
    for (final it in items) {
      if ('${it['id']}' != itemId) continue;
      it['value_text'] = valueText;
      it['corrected'] = 1;
      it['unit'] = unit == null
          ? it['unit']
          : (unit.trim().isEmpty ? null : unit.trim());
    }
  }
}

void main() {
  late _FakeLabRepo repo;

  setUp(() {
    repo = _FakeLabRepo([
      {
        'id': 'lab-1',
        'date': '2026-12-01',
        'hospital': '某院',
        'source': 'manual',
        'items': [
          {
            'id': 'item-1',
            'name_norm': '超敏C反应蛋白',
            'name_raw': '超敏C反应蛋白',
            'value': 3.1,
            'unit': 'mg/L',
            'ref_max': 5.0,
            'flag': null,
            'corrected': 0,
          },
        ],
      },
    ]);
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildIbdTheme(), home: LabRecordsPage(labRepo: repo)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> expandLab(WidgetTester tester) async {
    await tester.tap(find.text('2026-12-01 · 某院'));
    await tester.pumpAndSettle();
  }

  /// ExpansionTile 的状态会被复用：保存后它可能仍是展开的，
  /// 再点一次标题会折叠回去。所以「确保展开」必须先探测。
  Future<void> ensureExpanded(WidgetTester tester) async {
    if (find.byTooltip('编辑数值').evaluate().isEmpty) {
      await expandLab(tester);
    }
  }

  Future<void> openItemDialog(WidgetTester tester) async {
    await ensureExpanded(tester);
    expect(find.byTooltip('编辑数值'), findsOneWidget);
    await tester.tap(find.byTooltip('编辑数值'));
    await tester.pumpAndSettle();
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('lab-item-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('展开可逐条编辑，改值后列表立即反映', (tester) async {
    await pumpPage(tester);
    expect(find.text('2026-12-01 · 某院'), findsOneWidget);
    // 未展开时不显示指标行。
    expect(find.text('超敏C反应蛋白'), findsNothing);

    await expandLab(tester);
    expect(find.text('超敏C反应蛋白'), findsOneWidget);
    expect(find.textContaining('3.1'), findsOneWidget);

    await openItemDialog(tester);
    expect(find.text('清除单位'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('lab-item-value-field')))
          .controller
          ?.text,
      '3.1',
    );

    await tester.enterText(
      find.byKey(const Key('lab-item-value-field')),
      '8.8',
    );
    await tapSave(tester);

    // 单位框预填了 mg/L 且没被改动 → 原样回传（非 null）。
    expect(repo.calls, ['item-1|8.8|mg/L']);
    // 保存后重新展开（可能本来就还展开着），应看到新值与留痕标记。
    await ensureExpanded(tester);
    expect(find.textContaining('8.8'), findsOneWidget);
    expect(find.textContaining('已人工修正'), findsOneWidget);
  });

  testWidgets('勾选「清除单位」传空串，不勾且留空则传 null', (tester) async {
    await pumpPage(tester);
    await openItemDialog(tester);

    await tester.tap(find.byKey(const Key('lab-item-clear-unit')));
    await tester.pumpAndSettle();
    // 勾上之后单位输入框必须禁用，避免用户填了又被清掉。
    final unitField = tester.widget<TextField>(
      find.byKey(const Key('lab-item-unit-field')),
    );
    expect(unitField.enabled, isFalse);

    await tapSave(tester);
    expect(repo.calls, ['item-1|3.1|']);
    expect((repo._labsFirstItem()['unit']), isNull);

    // 反例：不勾「清除单位」且单位框留空 → 传 null（单位不变）。
    await openItemDialog(tester);
    await tapSave(tester);
    expect(repo.calls.length, 2);
    expect(repo.calls.last, 'item-1|3.1|<null>');
  });

  testWidgets('值留空被拦截并提示，不调用仓储', (tester) async {
    await pumpPage(tester);
    await openItemDialog(tester);

    await tester.enterText(
      find.byKey(const Key('lab-item-value-field')),
      '   ',
    );
    await tapSave(tester);

    expect(find.textContaining('值不能为空'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });
}
