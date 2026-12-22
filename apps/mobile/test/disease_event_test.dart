import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/disease_facts.dart';
import 'package:ibd_mobile/core/records/record_repositories.dart';
import 'package:ibd_mobile/core/timeline/timeline_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/test_db.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('疾病事件领域口径', () {
    test('三值编码、文案与未知值不猜', () {
      expect(kDiseaseEventTypes.length, 3);
      expect(kDiseaseEventTypes.map((e) => e.code), [
        'diagnosis',
        'relapse',
        'complication',
      ]);
      expect(kDiseaseEventTypes.map((e) => e.label), ['确诊', '复发', '并发症']);
      expect(diseaseEventTypeFromCode(' relapse '), DiseaseEventType.relapse);
      expect(diseaseEventTypeFromCode(''), isNull);
      expect(diseaseEventTypeFromCode('unknown'), isNull);
      expect(diseaseEventTypeOrDefault(''), DiseaseEventType.diagnosis);
      expect(diseaseEventTypeOrDefault('unknown'), DiseaseEventType.diagnosis);
    });

    test('标题只含类型事实，描述截断不臆造', () {
      expect(diseaseEventTitle('relapse'), '疾病事件 · 复发');
      expect(diseaseEventTitle(''), '疾病事件');
      expect(diseaseEventSummary(''), '未填写描述');
      expect(diseaseEventSummary('  回肠末端溃疡  '), '回肠末端溃疡');
      final long = 'A' * (kDiseaseEventSummaryLength + 5);
      expect(diseaseEventSummary(long), '${'A' * kDiseaseEventSummaryLength}…');
      expect(kDiseaseEventAdvice, contains('只记录事件本身'));
      expect(kDiseaseEventAdvice, isNot(contains('建议')));
    });
  });

  group('疾病事件仓储与时间轴', () {
    test('写入、按日期倒序、类型筛选、未知类型返回空', () async {
      final db = await openTestDb('ibders_disease_repo');
      addTearDown(() => db.close());
      await LocalDb.instance.ensureDiseaseEventTable(db);
      final repo = DiseaseEventRepository(database: db);

      await repo.insert(
        date: '2026-03-01',
        type: 'diagnosis',
        description: '确诊，肠镜见回肠末端溃疡',
      );
      await repo.insert(
        date: '2026-05-06',
        type: 'relapse',
        description: '腹痛加重后复发',
        note: '门诊复查',
      );
      await repo.insert(date: '2026-04-01', type: 'complication');

      final all = await repo.listAll();
      expect(all.map((r) => r['event_date']), [
        '2026-05-06',
        '2026-04-01',
        '2026-03-01',
      ]);
      expect(all.first['event_type'], 'relapse');
      expect(all.first['note'], '门诊复查');
      // 空描述落 NULL，不写空串（界面显示「未填写描述」）。
      expect(all[1]['description'], isNull);

      final relapses = await repo.listAll(type: 'relapse');
      expect(relapses, hasLength(1));
      expect(await repo.listAll(type: 'unknown'), isEmpty);
    });

    test('日期为空被拒绝写入', () async {
      final db = await openTestDb('ibders_disease_repo_guard');
      addTearDown(() => db.close());
      await LocalDb.instance.ensureDiseaseEventTable(db);
      final repo = DiseaseEventRepository(database: db);
      expect(() => repo.insert(date: '   '), throwsArgumentError);
      expect(await repo.listAll(), isEmpty);
    });

    test('建表幂等，且 syncIncremental 生成权重 85 的时间轴事件', () async {
      final db = await openTestDb('ibders_disease_timeline');
      addTearDown(() => db.close());
      await LocalDb.instance.ensureDiseaseEventTable(db);
      await LocalDb.instance.ensureDiseaseEventTable(db);
      final info = await db.rawQuery('PRAGMA table_info(disease_events)');
      expect(info.map((r) => r['name']), [
        'id',
        'event_date',
        'event_type',
        'description',
        'note',
        'created_at',
      ]);

      final repo = DiseaseEventRepository(database: db);
      final id = await repo.insert(
        date: '2026-06-01',
        type: 'relapse',
        description: '症状反复一周',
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
      // 同日：疾病事件(85) 排在注射(80) 之前。
      expect(rows.map((e) => e['ref_id']), ['disease:$id', 'inj:INJ1']);
      expect(rows.first['type'], 'disease');
      expect(rows.first['sort_weight'], 85);
      expect(rows.first['title'], '疾病事件 · 复发');
      expect(rows.first['subtitle'], '症状反复一周');
      expect(await timeline.syncIncremental(), 0);
    });
  });
}
