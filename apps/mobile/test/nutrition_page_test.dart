import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/features/records/nutrition_page.dart';

class _FakeNutritionRepo extends NutritionRepository {
  _FakeNutritionRepo(this.rows);

  List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll() async => List.of(rows);

  @override
  Future<String> insert({
    required String date,
    double? weightKg,
    double? heightCm,
    String? specialDiet,
    String? dietStart,
    String? dietEnd,
    String? note,
  }) async {
    final row = <String, dynamic>{
      'id': 'new-${inserted.length + 1}',
      'record_date': date,
      if (weightKg != null) 'weight_kg': weightKg,
      if (heightCm != null) 'height_cm': heightCm,
      'bmi': bmiFrom(weightKg: weightKg, heightCm: heightCm),
      if (specialDiet != null) 'special_diet': specialDiet,
      if (dietStart != null) 'diet_start': dietStart,
      if (dietEnd != null) 'diet_end': dietEnd,
    };
    inserted.add(row);
    rows = [row, ...rows];
    return 'new-${inserted.length}';
  }
}

Future<void> _pump(WidgetTester tester, _FakeNutritionRepo repo) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: NutritionPage(repo: repo)));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('BMI 只读展示，没有 BMI 输入框', (tester) async {
    final repo = _FakeNutritionRepo(const []);
    await _pump(tester, repo);

    expect(find.textContaining('暂无营养记录'), findsOneWidget);
    await tester.tap(find.text('记录一次体重'));
    await tester.pumpAndSettle();

    // BMI 只出现在只读说明块里，绝不是一个可编辑字段。
    expect(find.widgetWithText(TextField, 'BMI'), findsNothing);
    expect(find.textContaining('BMI：未记录'), findsOneWidget);
    expect(find.textContaining('不能手改'), findsWidgets);

    await tester.enterText(
      find.widgetWithText(TextField, '体重（kg，可空）'),
      '70',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '身高（cm，可空）'),
      '175',
    );
    await tester.pump();
    expect(find.text('BMI：22.9（派生）'), findsOneWidget);
  });

  testWidgets('特殊饮食起止与体重身高一起保存', (tester) async {
    final repo = _FakeNutritionRepo(const []);
    await _pump(tester, repo);
    await tester.tap(find.text('记录一次体重'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, '体重（kg，可空）'), '58');
    await tester.enterText(find.widgetWithText(TextField, '身高（cm，可空）'), '175');
    await tester.enterText(find.widgetWithText(TextField, '特殊饮食（可选）'), '低渣饮食');
    await tester.enterText(
      find.widgetWithText(TextField, '饮食开始（yyyy-MM-dd，可选）'),
      '2026-10-01',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '饮食结束（yyyy-MM-dd，可选）'),
      '2026-11-01',
    );
    await tester.tap(find.text('保存营养记录'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(repo.inserted, hasLength(1));
    expect(repo.inserted.first['weight_kg'], 58);
    expect(repo.inserted.first['height_cm'], 175);
    expect(repo.inserted.first['bmi'], closeTo(18.938, 0.01));
    expect(repo.inserted.first['special_diet'], '低渣饮食');
    expect(repo.inserted.first['diet_start'], '2026-10-01');
    expect(
        find.textContaining('低渣饮食（2026-10-01 → 2026-11-01）'), findsOneWidget);
  });

  testWidgets('结束早于开始被挡住，空表单可保存', (tester) async {
    final repo = _FakeNutritionRepo(const []);
    await _pump(tester, repo);
    await tester.tap(find.text('记录一次体重'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, '饮食开始（yyyy-MM-dd，可选）'),
      '2026-12-01',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '饮食结束（yyyy-MM-dd，可选）'),
      '2026-11-01',
    );
    await tester.tap(find.text('保存营养记录'));
    await tester.pumpAndSettle();

    expect(find.text('特殊饮食的结束日期不能早于开始日期'), findsOneWidget);
    expect(repo.inserted, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, '饮食结束（yyyy-MM-dd，可选）'),
      '',
    );
    await tester.tap(find.text('保存营养记录'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(repo.inserted, hasLength(1));
    expect(repo.inserted.first.containsKey('weight_kg'), isFalse);
  });
}
