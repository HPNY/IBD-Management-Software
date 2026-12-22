import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/medication/medication_change.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/features/medication/medication_history_section.dart';

class _FakeChangeRepo extends MedicationChangeRepository {
  final List<Map<String, dynamic>> rows = [];
  final List<String> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll(
      {String? type, String? drug}) async {
    return rows;
  }

  @override
  Future<String> insert({
    required String date,
    required String drug,
    required String changeType,
    String? before,
    String? after,
    String? reason,
    String? source,
    String? medicationId,
    String? note,
  }) async {
    inserted.add(changeType);
    rows.add({
      'id': 'c1',
      'change_date': date,
      'drug': drug,
      'change_type': changeType,
      'reason': reason,
      'source': source,
      'note': note,
    });
    return 'c1';
  }
}

class _FakeMedsRepo extends MedicationRepository {
  _FakeMedsRepo(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;
}

class _FakeMonitoringRepo extends MonitoringItemRepository {
  _FakeMonitoringRepo(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll({String? drug}) async => rows;
}

void main() {
  testWidgets('变更史：七类各占一类，对话框写入默认「开始」', (tester) async {
    final repo = _FakeChangeRepo();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MedicationChangeSection(
              repo: repo,
              medsRepo: _FakeMedsRepo(const []),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('用药变更史'), findsOneWidget);
    for (final type in kMedicationChangeTypes) {
      expect(find.text('${type.label} 0'), findsOneWidget);
    }
    expect(find.textContaining('暂无变更记录'), findsOneWidget);

    await tester.tap(find.text('记录一次变更'));
    await tester.pumpAndSettle();
    expect(find.text('记录用药变更'), findsOneWidget);
    expect(find.text('变更类型'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '药物'), '乌司奴单抗');
    await tester.tap(find.text('保存变更'));
    await tester.pumpAndSettle();

    expect(repo.inserted, ['start']);
    // 变更史条目与「当前方案」Chip 各出现一次，故用 findsWidgets。
    expect(find.textContaining('乌司奴单抗'), findsWidgets);
    expect(find.text('开始 1'), findsOneWidget);
    expect(find.textContaining('已记录「开始」'), findsOneWidget);
  });

  testWidgets('监测卡：按医嘱不判逾期，P1M 过期显示逾期提示', (tester) async {
    final repo = _FakeMonitoringRepo([
      {
        'id': 'm1',
        'drug': '乌司奴单抗',
        'item': '肝功能',
        'planned_frequency': 'as_directed',
        'last_date': '2020-01-01',
      },
      {
        'id': 'm2',
        'drug': '英夫利西单抗',
        'item': '血脂',
        'planned_frequency': 'P1M',
        'last_date': '2020-01-01',
      },
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: MonitoringSection(repo: repo))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('用药监测'), findsOneWidget);
    expect(find.text('乌司奴单抗 · 肝功能'), findsOneWidget);
    expect(find.text('英夫利西单抗 · 血脂'), findsOneWidget);
    expect(find.textContaining('按医嘱'), findsWidgets);
    expect(find.textContaining('逾期'), findsWidgets);
    expect(find.textContaining('添加监测项'), findsOneWidget);
  });
}
