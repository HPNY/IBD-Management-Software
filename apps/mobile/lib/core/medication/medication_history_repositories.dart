import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../db/local_db.dart';
import '../timeline/timeline_event.dart';
import '../timeline/timeline_repository.dart';
import 'medication_change.dart';
import 'monitoring_frequency.dart';

/// V13-22：用药变更史仓储（七类变更事件）。
///
/// 与 [MedicationRepository] 分开：那边是「当前用药」（只保留最新方案），
/// 这边是「方案变化事件流」（PRD §2.2.5）。
class MedicationChangeRepository {
  MedicationChangeRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  static const table = 'medication_changes';

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 写入一条变更；类型必须是七类之一，未知编码直接抛错（不静默归类）。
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
    final type = medicationChangeTypeFromCode(changeType);
    if (type == null) {
      throw ArgumentError.value(changeType, 'changeType', '未知变更类型');
    }
    // V13-30：停药必须写原因（PRD §2.2.5 规则 1），仓储层也拦一次，
    // 避免界面校验被绕过（导入、脚本、后续新入口）。
    final reasonIssue = medicationChangeReasonIssue(type, reason);
    if (reasonIssue != null) {
      throw ArgumentError.value(reason, 'reason', reasonIssue);
    }
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'change_date': date,
      'drug': drug,
      'change_type': type.code,
      'before_text': _text(before),
      'after_text': _text(after),
      'reason': _text(reason),
      'source': _text(source),
      'medication_id': _text(medicationId),
      'legacy_code': _text(legacyMedicationChangeCodeOf(changeType)),
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    // V13-23：用药变更同时进统一时间轴（PRD §2.4.1 权重最高）。
    await appendTimelineEvent(
      db,
      type: TimelineEventType.medicationChange,
      at: date,
      refId: 'med_change:$id',
      title: '用药变更 · $drug',
      subtitle: type.label,
      payload: {
        'drug': drug,
        'change_type': type.code,
        'before': before,
        'after': after
      },
    );
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll(
      {String? type, String? drug}) async {
    final db = await _db;
    final where = <String>[];
    final args = <Object>[];
    if (type != null && type.trim().isNotEmpty) {
      final parsed = medicationChangeTypeFromCode(type);
      if (parsed == null) return const [];
      where.add('change_type = ?');
      args.add(parsed.code);
    }
    if (drug != null && drug.trim().isNotEmpty) {
      where.add('drug = ?');
      args.add(drug.trim());
    }
    return db.query(
      table,
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'change_date DESC, created_at DESC',
    );
  }

  /// 时间轴（按日期倒序，类型无法识别的行被丢弃）。
  Future<List<MedicationChangeEntry>> timeline({String? drug}) async =>
      medicationChangeTimeline(await listAll(drug: drug));
}

/// V13-22：用药监测清单仓储（频率枚举 + 逾期判定）。
class MonitoringItemRepository {
  MonitoringItemRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  static const table = 'monitoring_items';

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 新增监测项；频率未知时抛错（不静默落 as_directed，避免掩盖录入错误）。
  ///
  /// V13-29：`frequency` 传 null（或空串）表示「不设频率（仅记录）」，
  /// 落库为空串，与 `as_directed` 区分开，同样不判逾期。
  Future<String> insert({
    required String drug,
    required String item,
    String? frequency = 'as_directed',
    String? lastDate,
    String? lastResult,
    String? note,
  }) async {
    final raw = (frequency ?? '').trim();
    final parsed = monitoringFrequencyFromCode(raw);
    if (parsed == null && raw.isNotEmpty) {
      throw ArgumentError.value(frequency, 'frequency', '未知监测频率');
    }
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'drug': drug,
      'item': item,
      'planned_frequency': parsed?.code ?? '',
      'last_date': _text(lastDate),
      'last_result': _text(lastResult),
      'reviewed': 0,
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  /// 记录一次复查结果（同时刷新最近日期与结果）。
  Future<void> markReviewed(
    String id, {
    required String date,
    String? result,
    String? note,
  }) async {
    final db = await _db;
    await db.update(
      table,
      {
        'last_date': _text(date),
        'last_result': _text(result),
        'reviewed': 1,
        if (note != null) 'note': _text(note),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, dynamic>>> listAll({String? drug}) async {
    final db = await _db;
    return db.query(
      table,
      where: (drug ?? '').trim().isEmpty ? null : 'drug = ?',
      whereArgs: (drug ?? '').trim().isEmpty ? null : [drug!.trim()],
      orderBy: 'drug ASC, item ASC',
    );
  }

  /// 逾期清单（只提示，不改排期）；`as_directed` 永不入选。
  Future<List<MonitoringStatus>> overdue({DateTime? now}) async {
    final rows = await listAll();
    return [
      for (final row in rows)
        monitoringStatus(
          lastDate: row['last_date'] as String?,
          frequencyCode: row['planned_frequency'] as String?,
          now: now,
        ),
    ].where((s) => s.overdue).toList();
  }
}

String? _text(String? raw) {
  final text = (raw ?? '').trim();
  return text.isEmpty ? null : text;
}
