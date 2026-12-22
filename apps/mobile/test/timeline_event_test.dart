import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/timeline/timeline_event.dart';

Map<String, dynamic> row(TimelineEventType type, String at, String refId,
    {int? weight, String? createdAt}) {
  return timelineEventRow(
    type: type,
    at: at,
    refId: refId,
    title: '${type.label} $refId',
    payload: {'ref': refId},
    id: 'id_$refId',
    createdAt: createdAt ?? '2026-01-01T00:00:00.000',
  )..['sort_weight'] = weight ?? type.sortWeight;
}

void main() {
  group('十一类事件与排序权重', () {
    test('十一类编码、标签、权重与 PRD §2.4.1 顺序一致', () {
      expect(kTimelineEventTypes.length, 11);
      expect(kTimelineEventTypes.map((e) => e.code).toSet().length, 11);
      final weights = kTimelineEventTypes.map((e) => e.sortWeight).toList();
      expect(weights, [90, 85, 80, 75, 70, 60, 50, 40, 30, 20, 10]);
      // R14-03：不良反应（药物相关）权重 75，介于注射 80 与就诊 70 之间。
      expect(TimelineEventType.adverse.sortWeight, 75);
      expect(TimelineEventType.adverse.label, '不良反应');
      expect(TimelineEventType.injection.sortWeight,
          greaterThan(TimelineEventType.adverse.sortWeight));
      expect(TimelineEventType.adverse.sortWeight,
          greaterThan(TimelineEventType.encounter.sortWeight));
      expect(timelineEventTypeFromCode('adverse'), TimelineEventType.adverse);
      expect(timelineEventTypeFromCode('adverse_event'),
          TimelineEventType.adverse);
      expect(kTimelineEventTypes.first, TimelineEventType.medicationChange);
      expect(kTimelineEventTypes.last, TimelineEventType.psych);
      // R14-02：疾病事件（确诊/复发/并发症）权重 85，仅次于用药变更。
      expect(TimelineEventType.disease.sortWeight, 85);
      expect(TimelineEventType.disease.label, '疾病事件');
      expect(TimelineEventType.medicationChange.sortWeight,
          greaterThan(TimelineEventType.disease.sortWeight));
      expect(TimelineEventType.disease.sortWeight,
          greaterThan(TimelineEventType.injection.sortWeight));
      expect(timelineEventTypeFromCode('disease'), TimelineEventType.disease);
      expect(timelineEventTypeFromCode('relapse'), TimelineEventType.disease);
      expect(timelineEventTypeFromCode('diagnosis'), TimelineEventType.disease);
      expect(TimelineEventType.injection.sortWeight,
          greaterThan(TimelineEventType.encounter.sortWeight));
      expect(TimelineEventType.encounter.sortWeight,
          greaterThan(TimelineEventType.exam.sortWeight));
      expect(TimelineEventType.exam.sortWeight,
          greaterThan(TimelineEventType.lab.sortWeight));
      expect(TimelineEventType.lab.sortWeight,
          greaterThan(TimelineEventType.symptom.sortWeight));
      expect(TimelineEventType.symptom.sortWeight,
          greaterThan(TimelineEventType.immunization.sortWeight));
      expect(TimelineEventType.immunization.sortWeight,
          greaterThan(TimelineEventType.nutrition.sortWeight));
      expect(TimelineEventType.nutrition.sortWeight,
          greaterThan(TimelineEventType.psych.sortWeight));
    });

    test('同日同权重按创建时间正序（先记的在前）', () {
      final a = row(TimelineEventType.lab, '2026-03-01', 'a',
          createdAt: '2026-03-01T09:00:00.000');
      final b = row(TimelineEventType.lab, '2026-03-01', 'b',
          createdAt: '2026-03-01T08:00:00.000');
      final sorted = [a, b]..sort(compareTimelineEvents);
      expect(sorted.map((e) => e['ref_id']).toList(), ['b', 'a']);
    });

    test('同日不同权重按权重倒序，跨日按日期倒序', () {
      final early =
          row(TimelineEventType.medicationChange, '2026-03-01', 'early');
      final lateLab = row(TimelineEventType.lab, '2026-03-02', 'lateLab');
      final sameDayInj =
          row(TimelineEventType.injection, '2026-03-01', 'sameDayInj');
      final sorted = [lateLab, early, sameDayInj]..sort(compareTimelineEvents);
      expect(sorted.map((e) => e['ref_id']).toList(),
          ['lateLab', 'early', 'sameDayInj']);
    });
  });

  group('编码解析', () {
    test('九类编码原样解析，大小写/连字符/下划线/空格都归一', () {
      for (final t in kTimelineEventTypes) {
        expect(timelineEventTypeFromCode(t.code), t);
      }
      expect(timelineEventTypeFromCode('Medication-Change'),
          TimelineEventType.medicationChange);
      expect(
          timelineEventTypeFromCode('INJECTION'), TimelineEventType.injection);
      expect(timelineEventTypeFromCode(' medication_change '),
          TimelineEventType.medicationChange);
    });

    test('旧 8 类编码映射到新九类（旧时间轴数据不丢）', () {
      expect(timelineEventTypeFromCode('lab'), TimelineEventType.lab);
      expect(
          timelineEventTypeFromCode('med'), TimelineEventType.medicationChange);
      expect(timelineEventTypeFromCode('med_end'),
          TimelineEventType.medicationChange);
      expect(timelineEventTypeFromCode('medication'),
          TimelineEventType.medicationChange);
      expect(
          timelineEventTypeFromCode('inj_done'), TimelineEventType.injection);
      expect(
          timelineEventTypeFromCode('inj_plan'), TimelineEventType.injection);
      expect(timelineEventTypeFromCode('exam'), TimelineEventType.exam);
      expect(timelineEventTypeFromCode('surgery'), TimelineEventType.exam);
      expect(timelineEventTypeFromCode('qol'), TimelineEventType.psych);
      expect(timelineEventTypeFromCode('diary'), TimelineEventType.symptom);
      expect(
          timelineEventTypeFromCode('vaccine'), TimelineEventType.immunization);
      expect(timelineEventTypeFromCode('weight'), TimelineEventType.nutrition);
      expect(timelineEventTypeFromCode('visit'), TimelineEventType.encounter);
    });

    test('未知/空编码返回 null，标签回退原值', () {
      expect(timelineEventTypeFromCode('unknown_type'), isNull);
      expect(timelineEventTypeFromCode(''), isNull);
      expect(timelineEventTypeFromCode(null), isNull);
      expect(timelineTypeLabel('unknown_type'), 'unknown_type');
      expect(timelineTypeLabel(''), '未分类');
      expect(timelineTypeLabel('lab'), '检验');
    });
  });

  group('R14-01 分组与详情字段', () {
    test('分组键：月 YYYY-MM、年 YYYY，无效日期为空串', () {
      expect(timelineGroupKey(at: '2026-12-20', zoom: TimelineZoom.month),
          '2026-12');
      expect(
          timelineGroupKey(at: '2026-12-20T10:00:00', zoom: TimelineZoom.month),
          '2026-12');
      expect(
          timelineGroupKey(at: '2026-12-20', zoom: TimelineZoom.year), '2026');
      expect(timelineGroupKey(at: '', zoom: TimelineZoom.month), '');
      expect(timelineGroupKey(at: '2026', zoom: TimelineZoom.month), '');
      expect(timelineGroupLabel('2026', TimelineZoom.year), '2026 年');
      expect(timelineGroupLabel('2026-01', TimelineZoom.month), '2026-01');
    });

    test('按月/按年分组：组按时间倒序，行数不丢不重', () {
      final rows = [
        row(TimelineEventType.lab, '2026-02-01', 'a'),
        row(TimelineEventType.injection, '2025-03-05', 'b'),
        row(TimelineEventType.lab, '2026-02-09', 'c'),
        row(TimelineEventType.psych, '2025-03-01', 'd'),
      ];
      final months = groupTimelineEvents(rows, TimelineZoom.month);
      expect(months.map((g) => g.key).toList(), ['2026-02', '2025-03']);
      expect(months.map((g) => g.rows.length).toList(), [2, 2]);
      expect(months.expand((g) => g.rows).map((r) => r['ref_id']).toList(),
          ['a', 'c', 'b', 'd']);
      final years = groupTimelineEvents(rows, TimelineZoom.year);
      expect(years.map((g) => g.label).toList(), ['2026 年', '2025 年']);
      expect(years.map((g) => g.rows.length).toList(), [2, 2]);
    });

    test('payload 字段：常见键中文化，未知键原样，空值跳过', () {
      final entries = timelinePayloadEntries({
        'hospital': '本院',
        'planned_date': '2026-11-01',
        'note': '  ',
        'custom_key': '自定义',
        'items': ['A', 'B'],
      });
      expect(entries.map((e) => e.label).toList(),
          ['医院', '计划日期', 'custom_key', '项目']);
      expect(entries.map((e) => e.value).toList(),
          ['本院', '2026-11-01', '自定义', 'A、B']);
      expect(timelinePayloadEntries('not-json'), isEmpty);
      expect(timelinePayloadLabel('unknown'), 'unknown');
    });
  });
  group('窗口切分', () {
    test('默认 12 个月窗口：更早的进历史且不被丢弃', () {
      final win = splitTimelineWindow(
        [
          row(TimelineEventType.lab, '2026-12-20', 'recent1'),
          row(TimelineEventType.lab, '2025-12-20', 'boundary'),
          row(TimelineEventType.lab, '2025-12-19', 'old1'),
        ],
        now: DateTime(2026, 12, 20),
      );
      expect(win.cutoff, '2025-12-20');
      expect(
          win.recent.map((e) => e['ref_id']).toList(), ['recent1', 'boundary']);
      expect(win.older.map((e) => e['ref_id']).toList(), ['old1']);
      expect(win.isEmpty, isFalse);
    });

    test('空集合窗口 isEmpty', () {
      final win = splitTimelineWindow(const [], now: DateTime(2026, 1, 1));
      expect(win.isEmpty, isTrue);
      expect(win.recent, isEmpty);
      expect(win.older, isEmpty);
    });

    test('months 参数可改窗口（24 个月）', () {
      final win = splitTimelineWindow(
        [row(TimelineEventType.lab, '2025-01-01', 'a')],
        months: 24,
        now: DateTime(2026, 12, 20),
      );
      expect(win.cutoff, '2024-12-20');
      expect(win.recent.length, 1);
    });
  });

  group('事件行与 payload', () {
    test('payload 往返：Map → JSON → Map', () {
      final r = row(TimelineEventType.lab, '2026-02-02', 'x');
      expect(decodeTimelinePayload(r['payload']), {'ref': 'x'});
      expect(decodeTimelinePayload('bad json'), isEmpty);
      expect(decodeTimelinePayload(null), isEmpty);
      expect(decodeTimelinePayload(''), isEmpty);
    });

    test('fromRow 还原字段；未知类型/空日期丢弃', () {
      final r = row(TimelineEventType.injection, '2026-02-02T10:00:00', 'inj1');
      final e = TimelineEvent.fromRow(r);
      expect(e, isNotNull);
      expect(e!.type, TimelineEventType.injection);
      expect(e.at, '2026-02-02');
      expect(e.sortWeight, 80);
      expect(e.payload['ref'], 'inj1');
      final bad = Map<String, dynamic>.from(r)..['type'] = 'nope';
      expect(TimelineEvent.fromRow(bad), isNull);
      final noDate = Map<String, dynamic>.from(r)..['at'] = '';
      expect(TimelineEvent.fromRow(noDate), isNull);
    });

    test('at 只取日期部分，ISO 时间戳也能入库', () {
      expect(normalizeTimelineAt('2026-02-02T10:00:00.000'), '2026-02-02');
      expect(normalizeTimelineAt('2026-02-02'), '2026-02-02');
      expect(normalizeTimelineAt(''), '');
      expect(normalizeTimelineAt(null), '');
    });

    test('事件 id 唯一（同一微秒也不重复）', () {
      final ids = {for (var i = 0; i < 200; i++) newTimelineEventId()};
      expect(ids.length, 200);
    });
  });
}
