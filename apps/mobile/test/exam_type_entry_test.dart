import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/exam/exam_type.dart';
import 'package:ibd_mobile/features/analysis/clinical_pages.dart';

class _FakeExamRepo extends ExamRepository {
  final List<Map<String, dynamic>> saved = [];

  @override
  Future<String> insert({
    required String date,
    required String type,
    String? bodyPart,
    String? findings,
    String? diagnosis,
    String? score,
    String? scoreType,
    double? scoreValue,
    String? scoreRaw,
    String? scoreTableVersion,
    String? comparison,
    String? typeCode,
    String? reportPath,
    String? note,
  }) async {
    saved.add({
      'date': date,
      'type': type,
      'typeCode': typeCode,
      'scoreType': scoreType,
      'scoreRaw': scoreRaw,
      'reportPath': reportPath,
      // R14-04：结论与对比也要能被断言到。
      'diagnosis': diagnosis,
      'comparison': comparison,
    });
    return 'id-${saved.length}';
  }

  @override
  Future<List<Map<String, dynamic>>> listAll() async => const [];
}

void main() {
  testWidgets('新增检查类型只能是六值，保存时落 type_code', (tester) async {
    final repo = _FakeExamRepo();
    await tester.pumpWidget(MaterialApp(home: ExamPage(repo: repo)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '检查'));
    await tester.pumpAndSettle();

    // 类型是下拉（不是自由文本），展开后恰好六值。
    final dropdown = find.byType(DropdownButtonFormField<ExamType>);
    expect(dropdown, findsOneWidget);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    for (final t in kExamTypes) {
      expect(find.text(t.label), findsWidgets, reason: '缺少六值项 ${t.label}');
    }

    await tester.tap(find.text('病理').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(repo.saved, hasLength(1));
    expect(repo.saved.single['type'], '病理');
    expect(repo.saved.single['typeCode'], 'pathology');
  });

  testWidgets('R14-04：检查可填诊断结论与前次对比，随记录保存', (tester) async {
    final repo = _FakeExamRepo();
    await tester.pumpWidget(MaterialApp(home: ExamPage(repo: repo)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '检查'));
    await tester.pumpAndSettle();

    // 弹窗内 TextField 顺序：0 日期 / 1 部位 / 2 所见 / 3 诊断结论 / 4 对比。
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(2), '乙状结肠见连续性糜烂');
    await tester.enterText(fields.at(3), '慢性结肠炎，建议随访');
    await tester.enterText(fields.at(4), '较上次好转');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(repo.saved, hasLength(1));
    expect(repo.saved.single['diagnosis'], '慢性结肠炎，建议随访');
    expect(repo.saved.single['comparison'], '较上次好转');
  });
}
