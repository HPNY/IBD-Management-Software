import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/core/medication/monitoring_frequency.dart';
import 'package:ibd_mobile/features/medication/medication_history_section.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  group('V13-29 监测计划：7 种可创建状态', () {
    test('PRD 六值 + 不设频率均可创建', () async {
      final db = await openTestDb('ibders_monitoring_options');
      addTearDown(() => db.close());
      final repo = MonitoringItemRepository(database: db);

      for (final f in kMonitoringFrequencies) {
        await repo.insert(drug: '乌帕替尼', item: f.code, frequency: f.code);
      }
      // 第 7 种：不设频率（仅记录）
      await repo.insert(
        drug: '乌帕替尼',
        item: '仅记录',
        frequency: null,
      );

      final rows = await repo.listAll();
      expect(rows, hasLength(kMonitoringFrequencyOptionCount));
      expect(kMonitoringFrequencyOptionCount, 7);
      final unset = rows.firstWhere((r) => r['item'] == '仅记录');
      expect(unset['planned_frequency'], '');
      expect(monitoringFrequencyFromCode(''), isNull);
    });

    test('未知频率仍被拒绝，不静默落 as_directed', () async {
      final db = await openTestDb('ibders_monitoring_unknown');
      addTearDown(() => db.close());
      final repo = MonitoringItemRepository(database: db);

      await expectLater(
        repo.insert(drug: '乌帕替尼', item: '肝功能', frequency: 'P2W'),
        throwsA(isA<ArgumentError>()),
      );
      expect(await repo.listAll(), isEmpty);
    });
  });

  group('V13-29 逾期判定与留痕', () {
    test('as_directed 与不设频率永不逾期', () async {
      final db = await openTestDb('ibders_monitoring_asdirected');
      addTearDown(() => db.close());
      final repo = MonitoringItemRepository(database: db);

      await repo.insert(
        drug: '乌帕替尼',
        item: '肝功能',
        frequency: 'as_directed',
        lastDate: '2020-01-01',
      );
      await repo.insert(
        drug: '乌帕替尼',
        item: '血脂',
        frequency: null,
        lastDate: '2020-01-01',
      );

      expect(await repo.overdue(now: DateTime(2026, 12, 21)), isEmpty);
      final rows = await repo.listAll();
      expect(
        monitoringStatusLabel(
          monitoringStatus(
            lastDate: rows.first['last_date'] as String?,
            frequencyCode: rows.first['planned_frequency'] as String?,
            now: DateTime(2026, 12, 21),
          ),
        ),
        contains('按医嘱'),
      );
    });

    test('P1M 逾期出现，复查留痕后不再逾期且保留日期', () async {
      final db = await openTestDb('ibders_monitoring_overdue');
      addTearDown(() => db.close());
      final repo = MonitoringItemRepository(database: db);

      final id = await repo.insert(
        drug: '乌帕替尼',
        item: '肝功能',
        frequency: 'P1M',
        lastDate: '2026-11-01',
      );

      final overdue = await repo.overdue(now: DateTime(2026, 12, 21));
      expect(overdue, hasLength(1));
      // P1M：2026-11-01 + 1 个月 = 2026-12-01，到 12-21 逾期 20 天。
      expect(overdue.single.daysOverdue, 20);

      await repo.markReviewed(id, date: '2026-12-20', result: 'ALT 28 U/L');

      expect(await repo.overdue(now: DateTime(2026, 12, 21)), isEmpty);
      final row = (await repo.listAll()).single;
      expect(row['last_date'], '2026-12-20');
      expect(row['last_result'], 'ALT 28 U/L');
      expect(row['reviewed'], 1);
    });
  });

  group('V13-29 监测清单界面', () {
    testWidgets('逾期的排在前面并给出计数，复查后消失', (tester) async {
      tester.view.physicalSize = const Size(400, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _FakeMonitoringRepo([
        {
          'id': 'a',
          'drug': '乌帕替尼',
          'item': '血脂',
          'planned_frequency': 'P1M',
          'last_date': '2026-11-01',
          'reviewed': 0,
        },
        {
          'id': 'b',
          'drug': '乌帕替尼',
          'item': '肝功能',
          'planned_frequency': 'as_directed',
          'last_date': '2026-11-01',
          'reviewed': 0,
        },
      ]);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MonitoringSection(repo: repo))),
      );
      await tester.pump();

      expect(find.textContaining('有 1 项监测已到期'), findsOneWidget);
      // 逾期的那条（血脂）在按医嘱那条（肝功能）之前
      expect(
        tester.getTopLeft(find.text('乌帕替尼 · 血脂')).dy,
        lessThan(tester.getTopLeft(find.text('乌帕替尼 · 肝功能')).dy),
      );

      await tester.tap(find.text('标记已复查').first);
      await tester.pumpAndSettle();
      expect(find.text('保存复查'), findsOneWidget);
      expect(find.textContaining('复查日期'), findsOneWidget);

      await tester.tap(find.text('保存复查'));
      await tester.pump();
      await tester.pump();

      expect(repo.reviewed, ['a']);
    });

    testWidgets('无监测项时显示中性空态', (tester) async {
      final repo = _FakeMonitoringRepo(const []);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MonitoringSection(repo: repo))),
      );
      await tester.pump();

      expect(find.textContaining('暂无监测项'), findsOneWidget);
      expect(find.textContaining('已到期'), findsNothing);
    });
  });
}

class _FakeMonitoringRepo extends MonitoringItemRepository {
  _FakeMonitoringRepo(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<String> reviewed = [];

  @override
  Future<List<Map<String, dynamic>>> listAll({String? drug}) async => rows;

  @override
  Future<void> markReviewed(
    String id, {
    required String date,
    String? result,
    String? note,
  }) async {
    reviewed.add(id);
  }
}
