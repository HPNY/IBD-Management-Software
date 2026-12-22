import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/adverse_facts.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

Future<Database> _dbWithMed(String name) async {
  final db = await openTestDb(name);
  await db.insert('medications', {
    'id': 'M1',
    'drug_name': '乌帕替尼',
    'dosage': '1 片',
    'frequency': '每日一次',
    'route': '口服',
    'start_date': '2026-01-01',
    'status': 'active',
  });
  return db;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('不良反应领域口径', () {
    test('三值编码、文案与未知值不猜', () {
      expect(kAdverseSeverities.map((e) => e.code), [
        'mild',
        'moderate',
        'severe',
      ]);
      expect(kAdverseSeverities.map((e) => e.label), ['轻度', '中度', '重度']);
      expect(adverseSeverityFromCode(' SEVERE '), AdverseSeverity.severe);
      expect(adverseSeverityFromCode(''), isNull);
      expect(adverseSeverityFromCode('unknown'), isNull);
      expect(adverseSeverityOrDefault('unknown'), AdverseSeverity.mild);
      // 未知原码不静默丢弃：标签里保留原值。
      expect(adverseSeverityLabel('severe'), '重度');
      expect(adverseSeverityLabel('unknown'), '轻度（unknown）');
      expect(adverseSeverityLabel(''), '轻度');
      expect(adverseSeverityRank('severe'),
          greaterThan(adverseSeverityRank('mild')));
    });

    test('标题、副标题与边界文案只含事实', () {
      expect(adverseEventTitle('带状疱疹'), '不良反应 · 带状疱疹');
      expect(adverseEventTitle('  '), '不良反应 · 未填写名称');
      expect(
        adverseEventSubtitle(
          severity: 'moderate',
          medication: '乌帕替尼',
          notes: ' 两周后缓解 ',
        ),
        '中度 · 乌帕替尼 · 备注：两周后缓解',
      );
      expect(adverseEventSubtitle(severity: 'mild'), '轻度');
      expect(kAdverseBoundary, contains('只记录'));
      expect(kAdverseBoundary, isNot(contains('建议')));
      expect(adverseEventTitleIssue(''), isNotNull);
      expect(adverseEventTitleIssue('带状疱疹'), isNull);
      expect(adverseSeverityIssue('severe'), isNull);
      expect(adverseSeverityIssue('bad'), contains('三值枚举'));
    });
  });

  group('不良反应仓储与时间轴', () {
    test('写入校验 + 联表带出药物名 + 日期倒序', () async {
      final db = await _dbWithMed('ibders_adverse_repo');
      addTearDown(() => db.close());
      final repo = AdverseEventRepository(database: db);

      await repo.insert(
        medicationId: 'M1',
        title: '带状疱疹',
        severity: 'moderate',
        occurredAt: '2026-03-01',
        notes: '两周后缓解',
      );
      await repo.insert(
        medicationId: 'M1',
        title: '反复感染',
        occurredAt: '2026-05-01',
      );
      // 未记录药物时显示「未知药物」，不假装是某种药。
      await db.insert('adverse_events', {
        'id': 'A3',
        'medication_id': 'MISSING',
        'title': '皮疹',
        'severity': 'mild',
        'occurred_at': '2026-04-01',
      });

      final rows = await repo.listAll();
      expect(rows.map((r) => r['occurred_at']), [
        '2026-05-01',
        '2026-04-01',
        '2026-03-01',
      ]);
      expect(rows.first['medication_name'], '乌帕替尼');
      expect(rows.first['notes'], isNull);
      expect(rows[1]['medication_name'], '未知药物');
      expect(rows[2]['notes'], '两周后缓解');

      final byMed = await repo.listAll(medicationId: 'M1');
      expect(byMed, hasLength(2));
    });

    test('缺药物/缺名称/未知程度/缺日期都被拒绝', () async {
      final db = await _dbWithMed('ibders_adverse_guard');
      addTearDown(() => db.close());
      final repo = AdverseEventRepository(database: db);
      expect(
        () => repo.insert(
            medicationId: ' ', title: 'x', occurredAt: '2026-01-01'),
        throwsArgumentError,
      );
      expect(
        () => repo.insert(
            medicationId: 'M1', title: ' ', occurredAt: '2026-01-01'),
        throwsArgumentError,
      );
      expect(
        () => repo.insert(
          medicationId: 'M1',
          title: 'x',
          severity: 'bad',
          occurredAt: '2026-01-01',
        ),
        throwsArgumentError,
      );
      expect(
        () => repo.insert(medicationId: 'M1', title: 'x', occurredAt: ' '),
        throwsArgumentError,
      );
      expect(await repo.listAll(), isEmpty);
    });

    test('syncIncremental 生成权重 75 的时间轴事件，同日排在注射之前', () async {
      final db = await _dbWithMed('ibders_adverse_timeline');
      addTearDown(() => db.close());
      final repo = AdverseEventRepository(database: db);
      final id = await repo.insert(
        medicationId: 'M1',
        title: '带状疱疹',
        severity: 'severe',
        occurredAt: '2026-06-01',
        notes: '门诊处理',
      );
      await db.insert('injections', {
        'id': 'INJ1',
        'drug': '乌司奴单抗',
        'planned_date': '2026-06-01',
        'actual_date': '2026-06-01',
        'phase': 'maintenance',
        'dose': '90mg',
        'route': '皮下',
        'week_number': 12,
      });

      final timeline = TimelineEventRepository(database: db);
      await timeline.syncIncremental();
      final win = await timeline.window(now: DateTime(2026, 12, 20));
      final rows = win.recent;
      // 同日（2026-06-01）按权重降序：注射 80 在不良反应 75 之前。
      expect(rows[0]['ref_id'], 'inj:INJ1');
      expect(rows[1]['ref_id'], 'adverse:$id');
      final adverse = rows[1];
      expect(adverse['type'], 'adverse');
      expect(adverse['sort_weight'], 75);
      expect(adverse['title'], '不良反应 · 带状疱疹');
      expect(adverse['subtitle'], '重度 · 乌帕替尼 · 备注：门诊处理');
      expect(await timeline.syncIncremental(), 0);
    });
  });
}
