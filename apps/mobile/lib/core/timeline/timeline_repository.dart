import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../db/local_db.dart';
import '../injection/injection_schedule.dart';
import '../records/adverse_facts.dart';
import '../records/disease_facts.dart';
import 'timeline_event.dart';

/// 增量追加一条事件：唯一索引 `(type, ref_id)` 冲突时忽略（同一事件不重复）。
///
/// 返回是否真的插入；仓储层可在写记录后顺手调用，无需先查再写。
Future<bool> appendTimelineEvent(
  DatabaseExecutor db, {
  required TimelineEventType type,
  required String at,
  required String refId,
  String title = '',
  String subtitle = '',
  Map<String, dynamic>? payload,
  String? createdAt,
}) async {
  final row = timelineEventRow(
    type: type,
    at: at,
    refId: refId,
    title: title,
    subtitle: subtitle,
    payload: payload,
    createdAt: createdAt,
  );
  final id = await db.insert(
    TimelineEventRepository.table,
    row,
    conflictAlgorithm: ConflictAlgorithm.ignore,
  );
  return id != 0;
}

/// 时间轴统一排序：日期倒序 → 权重倒序 → 创建时间正序 → id 正序。
///
/// `id` 是 V13-38 为分页加的兜底键：同日同权重同创建时间时顺序仍稳定，
/// 翻页不会重复或漏行。
const String kTimelineOrderBy =
    'at DESC, sort_weight DESC, created_at ASC, id ASC';

/// 一页历史事件（V13-38 滚动分页）。
class TimelineOlderPage {
  const TimelineOlderPage({required this.rows, required this.hasMore});

  final List<Map<String, dynamic>> rows;

  /// 后面还有历史事件（本页恰好取满 limit 时才可能为 true）。
  final bool hasMore;
}

/// V13-23：统一时间轴查询层。
///
/// - 增量： [syncIncremental] 只补缺失的 `(type, ref_id)`，不整条重建；
/// - 整节重建： [rebuild] 先清空再全量聚合（手动请求时使用）；
/// - 展示窗口： [window] 返回近 12 个月与「历史事件（>12 个月）」两组，旧事件不删除；
/// - 历史分页： [olderPage] 用「日期/权重/创建时间/id」游标翻页（V13-38），
///   翻页期间有新事件写入也不会重复或漏掉已加载的历史事件。
class TimelineEventRepository {
  TimelineEventRepository({Database? database}) : _dbOverride = database;

  static const String table = 'timeline_events';

  final Database? _dbOverride;

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  Future<int> count({TimelineEventType? type}) async {
    final db = await _db;
    final rows = await db.rawQuery(
      type == null
          ? 'SELECT COUNT(*) AS n FROM $table'
          : 'SELECT COUNT(*) AS n FROM $table WHERE type = ?',
      type == null ? const [] : [type.code],
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  /// 近 [months] 个月 + 历史分组；同日按权重、再按创建时间排序。
  Future<TimelineWindow> window({
    int months = kTimelineDefaultMonths,
    TimelineEventType? type,
    int? limit,
    DateTime? now,
  }) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: type == null ? null : 'type = ?',
      whereArgs: type == null ? null : [type.code],
      orderBy: kTimelineOrderBy,
    );
    final win = splitTimelineWindow(rows, months: months, now: now);
    if (limit == null) return win;
    return TimelineWindow(
      recent: win.recent.take(limit).toList(),
      older: win.older,
      cutoff: win.cutoff,
    );
  }

  /// 全量（调试/导出用），按时间轴顺序。
  /// V13-38：历史事件分页。
  ///
  /// 首页传 `cursor: null`（只取 `at < cutoff` 的历史区间）；续页传上一页最后一行
  /// 的游标。排序键与 [window] 完全一致，额外用 `id` 兜底，保证同一页内顺序稳定。
  Future<TimelineOlderPage> olderPage({
    required int limit,
    int months = kTimelineDefaultMonths,
    TimelineEventType? type,
    TimelineCursor? cursor,
    DateTime? now,
  }) async {
    final db = await _db;
    final where = <String>[];
    final args = <Object?>[];
    if (cursor == null) {
      where.add('at < ?');
      args.add(timelineWindowCutoff(months: months, now: now));
    } else {
      // 游标之后（严格小于游标位置）的行，键与排序完全同序。
      where.add(
        '(at < ? OR (at = ? AND (sort_weight < ? OR (sort_weight = ? AND '
        '(created_at > ? OR (created_at = ? AND id > ?))))))',
      );
      args.addAll([
        cursor.at,
        cursor.at,
        cursor.sortWeight,
        cursor.sortWeight,
        cursor.createdAt,
        cursor.createdAt,
        cursor.id,
      ]);
    }
    if (type != null) {
      where.add('type = ?');
      args.add(type.code);
    }
    final rows = await db.query(
      table,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: kTimelineOrderBy,
      limit: limit + 1,
    );
    final hasMore = rows.length > limit;
    return TimelineOlderPage(
      rows: hasMore ? rows.sublist(0, limit) : rows,
      hasMore: hasMore,
    );
  }

  /// 全量（调试/导出用），按时间轴顺序。
  Future<List<Map<String, dynamic>>> all() async {
    final db = await _db;
    return db.query(table, orderBy: kTimelineOrderBy);
  }

  Future<void> clear() async {
    final db = await _db;
    await db.delete(table);
  }

  /// 增量同步：只插入源表里还没有对应事件的记录，返回本次新增条数。
  Future<int> syncIncremental() async {
    final db = await _db;
    var added = 0;
    for (final row in await _sourceRows(db)) {
      final id = await db.insert(
        table,
        row,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      if (id != 0) added += 1;
    }
    return added;
  }

  /// 整节重建（手动请求）：清空后按当前源表全量重算。
  Future<int> rebuild() async {
    final db = await _db;
    await db.delete(table);
    return syncIncremental();
  }

  /// 聚合所有源表为事件行；单表缺失或字段不兼容时跳过该表（不阻断时间轴）。
  Future<List<Map<String, dynamic>>> _sourceRows(DatabaseExecutor db) async {
    final out = <Map<String, dynamic>>[];
    Future<void> guard(Future<void> Function() body) async {
      try {
        await body();
      } catch (_) {
        // 表不存在/旧库缺列时跳过。
      }
    }

    await guard(() async {
      for (final r in await db.query('labs')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.lab,
            at: '${r['date'] ?? ''}',
            refId: 'lab:${r['id']}',
            title: '检验 · ${r['hospital'] ?? ''}',
            subtitle: '来源 ${r['source'] ?? ''}',
            payload: {'hospital': r['hospital'], 'source': r['source']},
            id: 'tl_lab_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('medications')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.medicationChange,
            at: '${r['start_date'] ?? ''}',
            refId: 'med_start:${r['id']}',
            title: '用药开始 · ${r['drug_name'] ?? ''}',
            subtitle: '${r['dosage'] ?? ''} ${r['frequency'] ?? ''}',
            payload: {'dosage': r['dosage'], 'frequency': r['frequency']},
            id: 'tl_med_start_${r['id']}',
          ),
        );
        if (r['end_date'] != null && '${r['end_date']}'.trim().isNotEmpty) {
          out.add(
            timelineEventRow(
              type: TimelineEventType.medicationChange,
              at: '${r['end_date']}',
              refId: 'med_end:${r['id']}',
              title: '停药 · ${r['drug_name'] ?? ''}',
              subtitle: '${r['reason'] ?? ''}',
              payload: {'reason': r['reason']},
              id: 'tl_med_end_${r['id']}',
            ),
          );
        }
      }
    });

    await guard(() async {
      for (final r in await db.query('medication_changes')) {
        final type = timelineEventTypeFromCode('${r['change_type'] ?? ''}');
        if (type == null) continue;
        out.add(
          timelineEventRow(
            type: TimelineEventType.medicationChange,
            at: '${r['change_date'] ?? ''}',
            refId: 'med_change:${r['id']}',
            title: '用药变更 · ${r['drug'] ?? ''}',
            subtitle:
                '${timelineTypeLabel('${r['change_type']}')} ${r['reason'] ?? ''}',
            payload: {'change_type': r['change_type'], 'reason': r['reason']},
            id: 'tl_med_change_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('injections')) {
        final done =
            r['actual_date'] != null && '${r['actual_date']}'.trim().isNotEmpty;
        // V13-35：填了偏差原因/备注时在时间轴显示，偏差天数只读。
        final deviation = r['deviation_days'] is num
            ? deviationLabel((r['deviation_days'] as num).toInt())
            : null;
        final reason = deviationReasonLabel(
          r['deviation_reason'] == null ? null : '${r['deviation_reason']}',
        );
        final note = r['deviation_note'] == null
            ? null
            : '${r['deviation_note']}'.trim();
        // V13-44：偏差 + 原因合成一句「延后 5 天：预约或门诊冲突」。
        final extra = <String>[
          if (deviation != null && reason != null)
            '$deviation：$reason'
          else if (deviation != null)
            deviation,
          if (note != null && note.isNotEmpty) '备注：$note',
        ].join(' · ');
        final base = '${r['dose'] ?? ''} W${r['week_number'] ?? ''}';
        out.add(
          timelineEventRow(
            type: TimelineEventType.injection,
            at: '${done ? r['actual_date'] : r['planned_date']}',
            refId: 'inj:${r['id']}',
            title: '${done ? '注射完成' : '注射计划'} · ${r['drug'] ?? ''}',
            subtitle: extra.isEmpty ? base : '$base · $extra',
            payload: {
              'drug': r['drug'],
              'planned_date': r['planned_date'],
              'actual_date': r['actual_date'],
              'next_appointment': r['next_appointment'],
              'deviation_days': r['deviation_days'],
              'deviation_reason': r['deviation_reason'],
              'deviation_note': r['deviation_note'],
            },
            id: 'tl_inj_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('exams')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.exam,
            at: '${r['date'] ?? ''}',
            refId: 'exam:${r['id']}',
            title: '检查 · ${r['type'] ?? ''}',
            subtitle: '${r['body_part'] ?? ''}',
            payload: {
              'type': r['type'],
              'body_part': r['body_part'],
              // R14-04：报告上的诊断结论与前次对比（空值不写，详情面板跳过空值）。
              if ((r['diagnosis'] ?? '').toString().trim().isNotEmpty)
                'conclusion': r['diagnosis'],
              if ((r['comparison'] ?? '').toString().trim().isNotEmpty)
                'compare': r['comparison'],
            },
            id: 'tl_exam_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('surgeries')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.exam,
            at: '${r['date'] ?? ''}',
            refId: 'surgery:${r['id']}',
            title: '手术 · ${r['type'] ?? ''}',
            subtitle: '${r['body_part'] ?? ''} ${r['procedure'] ?? ''}',
            payload: {'type': r['type'], 'procedure': r['procedure']},
            id: 'tl_surgery_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('encounters')) {
        final code = '${r['encounter_type'] ?? ''}';
        final label = switch (code) {
          'inpatient' => '住院',
          'emergency' => '急诊',
          _ => '门诊',
        };
        out.add(
          timelineEventRow(
            type: TimelineEventType.encounter,
            at: '${r['visit_date'] ?? ''}',
            refId: 'encounter:${r['id']}',
            title: '就诊 · $label',
            subtitle: [r['facility'], r['department'], r['doctor']]
                .where((e) => '${e ?? ''}'.trim().isNotEmpty)
                .join(' '),
            payload: {'encounter_type': code, 'facility': r['facility']},
            id: 'tl_encounter_${r['id']}',
          ),
        );
      }
    });

    // R14-03：不良反应事件（adverse_events 表 v1 起就有，此前无 UI、未进时间轴）。
    await guard(() async {
      final rows = await db.query('adverse_events');
      if (rows.isEmpty) return;
      final meds = await db.query('medications', columns: ['id', 'drug_name']);
      final names = <String, String>{
        for (final m in meds) "${m['id']}": "${m['drug_name'] ?? ''}",
      };
      for (final r in rows) {
        final severity = '${r['severity'] ?? ''}';
        final medName = (names["${r['medication_id']}"] ?? '').trim();
        out.add(
          timelineEventRow(
            type: TimelineEventType.adverse,
            at: '${r['occurred_at'] ?? ''}',
            refId: 'adverse:${r['id']}',
            title: adverseEventTitle('${r['title'] ?? ''}'),
            subtitle: adverseEventSubtitle(
              severity: severity,
              medication: medName,
              notes: '${r['notes'] ?? ''}',
            ),
            payload: {
              'severity': severity,
              'medication': medName,
              'title': r['title'],
              'notes': r['notes'],
            },
            id: 'tl_adverse_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('disease_events')) {
        final code = '${r['event_type'] ?? ''}';
        out.add(
          timelineEventRow(
            type: TimelineEventType.disease,
            at: '${r['event_date'] ?? ''}',
            refId: 'disease:${r['id']}',
            title: diseaseEventTitle(code),
            subtitle: diseaseEventSummary('${r['description'] ?? ''}'),
            payload: {
              'event_type': code,
              'description': r['description'],
              'note': r['note'],
            },
            id: 'tl_disease_${r['id']}',
          ),
        );
      }
    });
    await guard(() async {
      for (final r in await db.query('immunizations')) {
        final isScreening = '${r['category'] ?? ''}' == 'screening';
        out.add(
          timelineEventRow(
            type: TimelineEventType.immunization,
            at: '${r['record_date'] ?? ''}',
            refId: 'immunization:${r['id']}',
            title: '${isScreening ? '感染筛查' : '疫苗'} · ${r['item'] ?? ''}',
            subtitle: '剂次 ${r['dose_no'] ?? ''} ${r['result'] ?? ''}',
            payload: {'category': r['category'], 'item': r['item']},
            id: 'tl_immunization_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('nutrition_records')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.nutrition,
            at: '${r['record_date'] ?? ''}',
            refId: 'nutrition:${r['id']}',
            title: '营养 · 体重',
            subtitle: '体重 ${r['weight_kg'] ?? ''} kg',
            payload: {'weight_kg': r['weight_kg'], 'bmi': r['bmi']},
            id: 'tl_nutrition_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('psych_checks')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.psych,
            at: '${r['check_date'] ?? ''}',
            refId: 'psych:${r['id']}',
            title: '心理评分',
            subtitle: 'PHQ-2 ${r['phq2'] ?? ''} · GAD-2 ${r['gad2'] ?? ''}',
            payload: {'phq2': r['phq2'], 'gad2': r['gad2']},
            id: 'tl_psych_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('quality_surveys')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.psych,
            at: '${r['date'] ?? ''}',
            refId: 'qol:${r['id']}',
            title: '量表 · ${r['kind'] ?? ''}',
            subtitle: '${r['total'] ?? ''} 分',
            payload: {'kind': r['kind'], 'total': r['total']},
            id: 'tl_qol_${r['id']}',
          ),
        );
      }
    });

    await guard(() async {
      for (final r in await db.query('symptom_diaries')) {
        out.add(
          timelineEventRow(
            type: TimelineEventType.symptom,
            at: '${r['date'] ?? ''}',
            refId: 'diary:${r['id']}',
            title: '症状打卡',
            subtitle:
                '腹痛 ${r['pain_level'] ?? ''} · 腹泻 ${r['diarrhea_count'] ?? ''} 次',
            payload: {
              'pain_level': r['pain_level'],
              'diarrhea_count': r['diarrhea_count'],
              'weight_kg': r['weight_kg'],
            },
            id: 'tl_diary_${r['id']}',
          ),
        );
      }
    });

    return out;
  }
}

/// payload → JSON 文本（空 Map 存 `{}`，保持列非空）。
String encodeTimelinePayload(Map<String, dynamic> payload) =>
    jsonEncode(payload.isEmpty ? const <String, dynamic>{} : payload);
