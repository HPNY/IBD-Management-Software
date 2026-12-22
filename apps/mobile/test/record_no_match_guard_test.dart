// B3 / task-28：页面级负向测试——「筛选把列表滤空」不得被报成「搜索无匹配」。
//
// 背景（docs/IBDers-remediation/B3.md §6.5 第 2 条）：A9 只有正向断言——disease_page
// 按类型筛选滤空时「还没有确诊记录。」会出现；但没有任何测试断言 RecordNoMatchView
// **不**出现，所以守卫（disease_page.dart:243 的
// `if (_rows.isNotEmpty && _query.trim().isNotEmpty)`）被误删时现有测试仍会全绿。
// 本文件把这条不变量钉死。
//
// 文案取值以当前磁盘源码为准（不是照抄报告）：
//   core/ui/record_actions.dart:300  '没有找到与「${query.trim()}」匹配的记录。'（末尾带句号）
//   core/ui/record_actions.dart:310  '记录还在，只是不匹配这个关键词。'
//   features/records/disease_page.dart:258-261
//     _filter == null ? '暂无疾病事件。…' : '还没有${_filter!.label}记录。'
//
// 为什么独立成文件：本文件横跨 disease_page / nutrition_page，只断言同一条不变量；
// 那两个页面的既有测试是功能测试，且当前均未被 git 跟踪（B3 验收 §6.4-2 已确认），
// 并入会让别的批次的改动更难隔离。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/records/disease_facts.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/core/ui/record_actions.dart';
import 'package:ibd_mobile/features/records/disease_page.dart';
import 'package:ibd_mobile/features/records/nutrition_page.dart';

/// RecordNoMatchView 的文案特征串（record_actions.dart:300）。
const String _noMatchLead = '没有找到与';

/// 假疾病事件仓储：只覆盖 listAll / insert（做法同 disease_page_test.dart）。
class _FakeDiseaseRepo extends DiseaseEventRepository {
  _FakeDiseaseRepo(this.rows);

  final List<Map<String, dynamic>> rows;
  int _seq = 0;

  @override
  Future<List<Map<String, dynamic>>> listAll({String? type}) async {
    final code = diseaseEventTypeFromCode(type)?.code;
    if (type != null && type.trim().isNotEmpty && code == null) return const [];
    final list = code == null
        ? [...rows]
        : [
            for (final r in rows)
              if (r['event_type'] == code) r
          ];
    list.sort((a, b) => '${b['event_date']}'.compareTo('${a['event_date']}'));
    return list;
  }

  @override
  Future<String> insert({
    required String date,
    String? type,
    String? description,
    String? note,
  }) async {
    final row = <String, dynamic>{
      'id': 'D${_seq++}',
      'event_date': date,
      'event_type': diseaseEventTypeOrDefault(type).code,
      'description': description,
      'note': note,
      'created_at': '2026-01-01T00:00:00.000',
    };
    rows.add(row);
    return '${row['id']}';
  }
}

/// 假营养仓储：只覆盖 listAll / insert。
class _FakeNutritionRepo extends NutritionRepository {
  _FakeNutritionRepo(this.rows);

  List<Map<String, dynamic>> rows;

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
      'id': 'new-${rows.length + 1}',
      'record_date': date,
      if (weightKg != null) 'weight_kg': weightKg,
      if (heightCm != null) 'height_cm': heightCm,
      'bmi': bmiFrom(weightKg: weightKg, heightCm: heightCm),
    };
    rows = [row, ...rows];
    return '${row['id']}';
  }
}

Future<void> _pumpDisease(WidgetTester tester, _FakeDiseaseRepo repo) async {
  await tester.pumpWidget(MaterialApp(home: DiseaseEventPage(repo: repo)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpNutrition(WidgetTester tester, _FakeNutritionRepo repo) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: NutritionPage(repo: repo)));
  await tester.pump();
  await tester.pump();
}

Map<String, dynamic> _diseaseRow({
  required String date,
  required String type,
  String? description,
  String id = 'D1',
}) =>
    {
      'id': id,
      'event_date': date,
      'event_type': type,
      'description': description,
      'note': null,
      'created_at': '${date}T00:00:00.000',
    };

void main() {
  testWidgets('disease：查询词无匹配 → 显示「没有找到与…」', (tester) async {
    final repo = _FakeDiseaseRepo([
      _diseaseRow(date: '2026-05-01', type: 'relapse', description: '腹痛反复'),
    ]);
    await _pumpDisease(tester, repo);

    await tester.enterText(find.byType(TextField), 'zzz-不存在的关键词');
    await tester.pump();

    expect(
      find.text('没有找到与「zzz-不存在的关键词」匹配的记录。'),
      findsOneWidget,
    );
    expect(find.byType(RecordNoMatchView), findsOneWidget);
    expect(find.text('腹痛反复'), findsNothing);
  });

  testWidgets('disease：查询词为空、仅按类型筛选滤空 → 筛选空态，不得显示「没有找到与」', (tester) async {
    // 只有一条「复发」，把筛选切到「确诊」→ 列表被筛选滤空，但查询词是空的。
    final repo = _FakeDiseaseRepo([
      _diseaseRow(date: '2026-05-01', type: 'relapse', description: '腹痛反复'),
    ]);
    await _pumpDisease(tester, repo);

    // 前置：搜索框确实是空的（没有输入过任何关键词）。
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '');

    await tester.tap(find.text('确诊 0'));
    await tester.pump();

    // 筛选空态出现——这才是「没数据」的正确说法。
    expect(find.text('还没有确诊记录。'), findsOneWidget);
    // 负向断言：绝不能报成「搜索无匹配」。
    expect(find.textContaining(_noMatchLead), findsNothing);
    expect(find.byType(RecordNoMatchView), findsNothing);
    // 记录仍在，只是被筛掉了。
    expect(find.text('腹痛反复'), findsNothing);
  });

  testWidgets('nutrition：查询词为空 + 有数据 → 列表可见，不得显示「没有找到与」', (tester) async {
    // nutrition_page 刻意不加守卫，因为它**没有筛选控件**（无 _filter / FilterChip），
    // 「筛选滤空」在该页不可能发生：_visible 为空只可能来自查询词。
    final repo = _FakeNutritionRepo([
      {
        'id': 'N1',
        'record_date': '2026-05-01',
        'weight_kg': 60.0,
        'height_cm': 170.0,
      },
    ]);
    await _pumpNutrition(tester, repo);

    expect(find.textContaining('2026-05-01'), findsOneWidget);
    expect(find.textContaining(_noMatchLead), findsNothing);
    expect(find.byType(RecordNoMatchView), findsNothing);
    // 结构证据：该页没有任何筛选控件，「筛选滤空」无入口。
    expect(find.byType(FilterChip), findsNothing);
    expect(find.text('全部'), findsNothing);
  });

  testWidgets('nutrition：只有输入不匹配关键词才出现「没有找到与」', (tester) async {
    // 上一条的对照面：证明 RecordNoMatchView 只由查询词触发。
    final repo = _FakeNutritionRepo([
      {
        'id': 'N1',
        'record_date': '2026-05-01',
        'weight_kg': 60.0,
        'height_cm': 170.0,
      },
    ]);
    await _pumpNutrition(tester, repo);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();

    expect(find.text('没有找到与「zzz」匹配的记录。'), findsOneWidget);
    expect(find.byType(RecordNoMatchView), findsOneWidget);
  });
}
