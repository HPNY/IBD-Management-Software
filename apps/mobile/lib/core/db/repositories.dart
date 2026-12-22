import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../checkin/checkin_patch.dart';
import '../lab/lab_date_cleanup.dart';
import '../lab/lab_panels.dart';
import '../lab/lab_record_key.dart';
import '../lab/lab_value.dart';
import '../lab/lab_wide.dart';
import '../exam/exam_type.dart';
import '../injection/injection_schedule.dart';
import '../records/record_repositories.dart';
import '../timeline/timeline_event.dart';
import '../timeline/timeline_repository.dart';
import 'local_db.dart';

/// V13-10：从录入/备份/解析条目还原值语义。
///
/// 优先级：显式原文（`valueText`/`value_text`）→ 数值列（`value`）。
/// 原文存在时按原文解析（`>1800` → 运算符 + 空值），数值只作历史行兜底。
LabValue _itemLabValue(Map<String, dynamic> it) => LabValue.fromStorage(
      value: it['value'],
      text: it['valueText'] ?? it['value_text'],
      operator: it['valueOperator'] ?? it['value_operator'],
      qualitative: it['valueQualitative'] ?? it['value_qualitative'],
    );

/// V13-11：把 1 / '1' / 'true' / true 统一成布尔（备份往返与 SQLite 整数）。
bool _asStoredBool(Object? v) => v == true || v == 1 || v == '1' || v == 'true';

/// P1-3：把 SQLite 的 REAL/TEXT 统一成 double。
/// ref_min / ref_max 在旧备份里可能是文本，直接 as double 会抛。
double? _asStoredDouble(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.trim());
}

class LabRepository {
  /// 测试可注入 Database，生产走 LocalDb。
  LabRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  Future<String> insert({
    required String date,
    String? hospital,
    String source = 'manual',
    required List<Map<String, dynamic>> items,
  }) async {
    final db = await _db;
    final labId = const Uuid().v4();
    await db.transaction((txn) async {
      await txn.insert('labs', {
        'id': labId,
        'date': date,
        'hospital': hospital,
        'source': source,
        'created_at': DateTime.now().toIso8601String(),
      });
      for (final it in items) {
        // V13-10：值语义统一在这里落库——带运算符/定性的值 value 为空，
        // 原文、运算符、定性标记分列保存，不做数值比较。
        final lv = _itemLabValue(it);
        await txn.insert('lab_items', {
          'id': const Uuid().v4(),
          'lab_id': labId,
          // 兼容 camelCase（录入）与 snake_case（备份回写）
          'name_norm': it['nameNorm'] ?? it['name_norm'] ?? it['name'] ?? '',
          'name_raw': it['nameRaw'] ??
              it['name_raw'] ??
              it['name_norm'] ??
              it['name'] ??
              '',
          'value': lv.canCompare ? lv.value : null,
          'unit': it['unit'],
          'ref_min': it['refMin'] ?? it['ref_min'],
          'ref_max': it['refMax'] ?? it['ref_max'],
          // 异常判定只对纯数值生效（V13-10）；调用方已算好的 flag 仅在其
          // 可比较时采用，带运算符/定性的行一律不写 flag。
          'flag': lv.canCompare ? it['flag'] : null,
          // V13-09：参考范围来源（缺省 mapping，兼容旧备份无该字段）。
          'ref_source': it['refSource'] ?? it['ref_source'] ?? 'mapping',
          'ref_text': it['refText'] ?? it['ref_text'],
          // V13-10：原文与值语义
          'value_text': lv.raw.trim().isEmpty ? null : lv.raw.trim(),
          'value_operator': lv.operator.symbol,
          'value_qualitative': lv.qualitative ? 1 : 0,
          // V13-11：解析追溯。手填/旧数据无值 → NULL（界面显示「未记录」，
          // 不伪造 0 或 100%）。
          'confidence': it['confidence'] ?? it['confidence_value'],
          'aliases_hit': it['aliasesHit'] ?? it['aliases_hit'],
          'source_pdf': it['sourcePdf'] ?? it['source_pdf'],
          'corrected':
              _asStoredBool(it['corrected'] ?? it['correctedFlag']) ? 1 : 0,
        });
      }
      // V13-08：同事务双写宽表（每份报告一行，列 = 核心 ∪ 历史可选，只增不删）。
      // 长表写失败则整事务回滚，宽表不会留下半行。
      await LabWideWriter.writeRow(
        txn,
        labId: labId,
        date: date,
        items: items,
      );
      // V13-23：同事务增量追加时间轴事件；唯一索引 (type, ref_id) 保证不重复。
      await appendTimelineEvent(
        txn,
        type: TimelineEventType.lab,
        at: date,
        refId: 'lab:$labId',
        title: '检验 · ${hospital ?? ''}',
        subtitle: '来源 $source',
        payload: {'hospital': hospital, 'source': source},
      );
    });
    return labId;
  }

  /// V13-24：补记日期来源（`labs.date_source`，PRD §2.1.1 四层优先级）。
  ///
  /// 与 insert 分开写而不是塞进 insert 参数：录入页只有在写入后才知道这次是
  /// 「新建」还是「命中去重」，分开写不必让 insert / insertWithDedupe 的签名
  /// 膨胀，也不影响既有调用点与测试替身。来源只影响追溯展示，失败可忽略。
  Future<void> setDateSource(String labId, String source) async {
    final code = source.trim();
    if (code.isEmpty) return;
    final db = await _db;
    await db.update(
      'labs',
      {'date_source': code},
      where: 'id = ?',
      whereArgs: [labId],
    );
  }

  /// V13-17：记录级去重后写入（检验＝日期 + 项目，PRD §2.1.6.3）。
  ///
  /// 命中已有记录时**不新增行、也不覆盖旧行**，返回
  /// [RecordInsertResult.duplicate] 让界面提示；去重查询本身失败（例如注入的
  /// 测试库没有 labs 表）时退回普通写入，避免去重把用户录入挡在门外。
  Future<RecordInsertResult> insertWithDedupe({
    required String date,
    String? hospital,
    String source = 'manual',
    required List<Map<String, dynamic>> items,
  }) async {
    final key = buildLabRecordKey(
      date: date,
      names: labRecordNamesOfItems(items),
    );
    final db = _dbOverride ?? LocalDb.instance.openedDatabase;
    if (db != null) {
      try {
        final hit = await _findLabByKey(db, date, key);
        if (hit != null) {
          return RecordInsertResult.duplicate(
            id: hit.id,
            itemCount: hit.itemCount,
            hint: hit.hint,
          );
        }
      } catch (_) {
        // 去重查询失败不阻断保存。
      }
    }
    final id = await insert(
      date: date,
      hospital: hospital,
      source: source,
      items: items,
    );
    return RecordInsertResult.created(id);
  }

  /// 在指定日期下逐份比对项目集合，返回第一份项目集合相同的记录。
  Future<_LabDedupeHit?> _findLabByKey(
    Database db,
    String date,
    String key,
  ) async {
    final labs = await db.query(
      'labs',
      columns: ['id', 'hospital'],
      where: 'date = ?',
      whereArgs: [date],
      orderBy: 'created_at DESC',
    );
    for (final lab in labs) {
      final id = lab['id'] as String;
      final rows = await db.query(
        'lab_items',
        columns: ['name_norm'],
        where: 'lab_id = ?',
        whereArgs: [id],
      );
      final names = [
        for (final r in rows) (r['name_norm'] ?? '').toString(),
      ];
      if (buildLabRecordKey(date: date, names: names) != key) continue;
      final hospital = (lab['hospital'] ?? '').toString().trim();
      return _LabDedupeHit(
        id: id,
        itemCount: rows.length,
        hint: hospital.isEmpty ? '本机记录' : hospital,
      );
    }
    return null;
  }

  /// 读一份报告的宽表行（V13-08）；不存在返回空 Map。
  Future<Map<String, dynamic>> wideRow(String labId) async {
    final db = await _db;
    return LabWideWriter.readRow(db, labId);
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    final labs = await db.query('labs', orderBy: 'date DESC');
    final items = await db.query('lab_items');
    return labs.map((lab) {
      final id = lab['id'] as String;
      return {
        ...lab,
        'items': items.where((i) => i['lab_id'] == id).toList(),
      };
    }).toList();
  }

  /// P0-4：编辑检验记录的日期/医院（错录可就地修正）。
  Future<void> updateMeta(
    String labId, {
    required String date,
    String? hospital,
  }) async {
    final db = await _db;
    await db.update(
      'labs',
      {'date': date, 'hospital': hospital},
      where: 'id = ?',
      whereArgs: [labId],
    );
  }

  /// P1-3：只改单条 lab_item 的「值 + 单位」，不改名、不增删行。
  ///
  /// - 值走 [LabValue.parse] 同源解析（`>1800` / `阴性` 与录入页语义一致）；
  /// - flag 由 [labNumericFlag] 按该行 ref_min/ref_max 重算，带运算符或
  ///   定性的行一律写 NULL（不做数值比较）；
  /// - [unit] 为 null 表示「不改单位」；非 null 一律写入，空串表示清空；
  /// - **同一事务内**重写 lab_wide（writeRow 是 delete+insert 整行替换，
  ///   幂等），否则趋势图/年报仍按旧值聚合。
  ///
  /// 行不存在（例如记录刚被删除）时静默返回，避免界面因陈旧 id 崩溃。
  Future<void> updateItemValue(
    String itemId, {
    required String valueText,
    String? unit,
  }) async {
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'lab_items',
        where: 'id = ?',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final row = rows.first;
      final labId = '${row['lab_id']}';
      final lv = LabValue.parse(valueText);
      final flag = lv.canCompare
          ? labNumericFlag(
              lv.value,
              refMin: _asStoredDouble(row['ref_min']),
              refMax: _asStoredDouble(row['ref_max']),
            )
          : null;
      await txn.update(
        'lab_items',
        {
          'value': lv.canCompare ? lv.value : null,
          'value_text': lv.raw.trim().isEmpty ? null : lv.raw.trim(),
          'value_operator': lv.operator.symbol,
          'value_qualitative': lv.qualitative ? 1 : 0,
          // unit == null 表示界面没动单位；空串表示用户明确清空。
          'unit': unit == null
              ? row['unit']
              : (unit.trim().isEmpty ? null : unit.trim()),
          'flag': flag,
          // P1-3：人工改过的值必须留痕（解析准确率统计不读该列）。
          'corrected': 1,
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
      final labRows = await txn.query(
        'labs',
        columns: ['date'],
        where: 'id = ?',
        whereArgs: [labId],
        limit: 1,
      );
      if (labRows.isEmpty) return;
      final items = await txn.query(
        'lab_items',
        where: 'lab_id = ?',
        whereArgs: [labId],
      );
      await LabWideWriter.writeRow(
        txn,
        labId: labId,
        date: '${labRows.first['date']}',
        items: [for (final it in items) Map<String, dynamic>.from(it)],
      );
    });
  }

  /// U14：已入库检验日期的一次性清洗（可重复执行，幂等）。
  ///
  /// - 默认 `apply: false` 为 dry-run：只读事务内统计并返回计划，不改任何行；
  /// - `apply: true` 时在**同一事务**里：
  ///   1. 把可解析但非规范的 `labs.date` 改写为 [normalizeLabDate] 的规范值；
  ///   2. 同步该记录的 `lab_wide.date` 与 `timeline_events.at`
  ///      （仅 `type = 'lab'` 且 `ref_id = 'lab:<labId>'` 的那一条事件）；
  /// - 无法解析的日期（空串、乱串、不存在的日期）绝不猜测、不改写，只列入报告；
  /// - 已经规范的记录不改写；`lab_items`、医院、来源、`date_source` 等均不动；
  /// - 写入失败时整个事务回滚，不会留下三表不一致的半成品。
  ///
  /// 返回的 [LabDateCleanupReport] 含清洗前后计数、逐条待归一/无法解析清单，
  /// 可直接 `toReportText()` 输出给用户审阅。
  Future<LabDateCleanupReport> cleanupInvalidLabDates({
    bool apply = false,
  }) async {
    final db = await _db;
    return db.transaction((txn) async {
      Future<List<Map<String, dynamic>>> readLabs() => txn.query(
            'labs',
            columns: ['id', 'date'],
            orderBy: 'id ASC',
          );
      final beforeRows = await readLabs();
      final plan = planLabDateCleanup(beforeRows);
      var updatedLabs = 0;
      var labWideRowsUpdated = 0;
      var timelineRowsUpdated = 0;
      if (apply) {
        for (final entry in plan.changes) {
          final normalized = entry.normalizedDate!;
          updatedLabs += await txn.update(
            'labs',
            {'date': normalized},
            where: 'id = ?',
            whereArgs: [entry.labId],
          );
          // 只统计真正被改写的派生行；缺失的派生行（旧库/异常中断）不阻断清洗。
          labWideRowsUpdated += await txn.update(
            'lab_wide',
            {'date': normalized},
            where: 'lab_id = ? AND date <> ?',
            whereArgs: [entry.labId, normalized],
          );
          timelineRowsUpdated += await txn.update(
            'timeline_events',
            {'at': normalized},
            where: 'type = ? AND ref_id = ? AND at <> ?',
            whereArgs: [
              TimelineEventType.lab.code,
              'lab:${entry.labId}',
              normalized,
            ],
          );
        }
      }
      final afterPlan = apply ? planLabDateCleanup(await readLabs()) : plan;
      return LabDateCleanupReport(
        applied: apply,
        total: plan.total,
        canonicalBefore: plan.canonicalCount,
        normalizableBefore: plan.normalizeCount,
        unparseableBefore: plan.unparseableCount,
        updatedLabs: updatedLabs,
        labWideRowsUpdated: labWideRowsUpdated,
        timelineRowsUpdated: timelineRowsUpdated,
        canonicalAfter: afterPlan.canonicalCount,
        normalizableAfter: afterPlan.normalizeCount,
        unparseableAfter: afterPlan.unparseableCount,
        normalizedEntries: plan.changes,
        unparseableEntries: plan.unparseable,
      );
    });
  }

  /// P0-4：删除整份检验记录（lab_items 由外键级联删除）。
  Future<void> delete(String labId) async {
    final db = await _db;
    await db.delete('labs', where: 'id = ?', whereArgs: [labId]);
  }

  /// P0-4：同日同院、指标与数值完全相同的记录视为重复，返回可合并的组。
  Future<List<List<Map<String, dynamic>>>> duplicateGroups() async {
    final all = await listAll();
    final byKey = <String, List<Map<String, dynamic>>>{};
    for (final lab in all) {
      final items = (lab['items'] as List).cast<Map<String, dynamic>>();
      // V13-10：值语义参与签名，原文不同的行不算重复。
      final sig = items
          .map((i) =>
              '${i['name_norm']}:${i['value']}:${i['value_text'] ?? ''}:${i['unit'] ?? ''}')
          .toList()
        ..sort();
      final key = '${lab['date']}|${lab['hospital'] ?? ''}|${sig.join(',')}';
      byKey.putIfAbsent(key, () => []).add(lab);
    }
    return byKey.values.where((g) => g.length > 1).toList();
  }
}

/// 表不存在时返回 0（旧库还没建到那一版），存在时才统计。
///
/// 用于删除前的引用检查：直接 `SELECT COUNT(*)` 打到不存在的表会抛异常，
/// 而「表不存在」和「没有引用」是两件事，必须分开。
Future<int> _countIfTableExists(
  Database db,
  String table,
  String where,
  List<Object?> args,
) async {
  final exists = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
    [table],
  );
  if (exists.isEmpty) return 0;
  final rows = await db.rawQuery(
    'SELECT COUNT(*) AS c FROM $table WHERE $where',
    args,
  );
  return (rows.first['c'] as num?)?.toInt() ?? 0;
}

class MedicationRepository {
  MedicationRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  static const String table = 'medications';

  /// 时间轴上每种药最多两条投影：开始（`med_start:`）与停药（`med_end:`）。
  static const List<String> timelinePrefixes = ['med_start', 'med_end'];

  /// 注入库优先；未注入时用全局实例。
  ///
  /// 注意：不能写成 `_injected ?? LocalDb.instance.database`——右侧是 Future，
  /// 类型会被推成 Object。
  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// P2-B 守卫：返回阻止硬删的下游引用原因；空列表表示可以安全删除。
  ///
  /// 三类引用都会让「删药」变成数据丢失：
  /// - `medication_checkins`：打卡历史是「当时有没有按时吃药」的唯一证据；
  /// - `medication_changes`：变更史用于回溯方案是怎么调的；
  /// - `adverse_events`：外键是 `ON DELETE CASCADE` 且 `PRAGMA foreign_keys = ON`，
  ///   硬删药物会**静默级联删掉不良反应史**——这是本条最危险的后果。
  Future<List<String>> deleteBlockers(String id) async {
    final db = await _db;
    final blockers = <String>[];
    final checkins = await _countIfTableExists(
      db,
      'medication_checkins',
      'medication_id = ?',
      [id],
    );
    if (checkins > 0) {
      blockers.add('已有 $checkins 条服药打卡记录，删掉就查不到当时有没有按时吃药。');
    }
    final changes = await _countIfTableExists(
      db,
      'medication_changes',
      'medication_id = ?',
      [id],
    );
    if (changes > 0) {
      blockers.add('已有 $changes 条用药变更史，删掉就无法回溯方案是怎么调的。');
    }
    final adverse = await _countIfTableExists(
      db,
      'adverse_events',
      'medication_id = ?',
      [id],
    );
    if (adverse > 0) {
      blockers.add(
        '已有 $adverse 条不良反应记录，它们挂在药物上（外键级联删除），'
        '删药会连不良反应史一起静默删掉。',
      );
    }
    return blockers;
  }

  /// P2-B：删除一条用药，返回被删行快照供撤销；行不存在返回 null。
  ///
  /// 调用方必须先问 [deleteBlockers]：本方法**不做**守卫，只做删除 + 清投影。
  /// 时间轴投影有开始/停药两条，都要清，否则时间轴会留下幽灵事件。
  Future<Map<String, dynamic>?> deleteById(String id) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    for (final prefix in timelinePrefixes) {
      await deleteTimelineProjection(db, prefix, id);
    }
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
    return rows.first;
  }

  /// 撤销用：原样写回被删行（含 id / status / end_date）。
  Future<void> restoreRow(Map<String, dynamic> row) async {
    final db = await _db;
    await db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, dynamic>>> listCurrent() async {
    final db = await _db;
    return db.query(
      'medications',
      where: "status IN ('active','paused')",
      orderBy: 'start_date DESC',
    );
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('medications', orderBy: 'start_date DESC');
  }

  Future<String> insert(Map<String, dynamic> row) async {
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert('medications', {
      'id': id,
      'drug_name': row['drugName'],
      'brand_name': row['brandName'],
      'category': row['category'],
      'dosage': row['dosage'],
      'frequency': row['frequency'],
      'route': row['route'],
      'start_date': row['startDate'],
      'end_date': row['endDate'],
      'status': row['status'] ?? 'active',
      'reason': row['reason'],
    });
    return id;
  }

  Future<void> stop(String id, {String? reason, String? endDate}) async {
    final db = await _db;
    await db.update(
      'medications',
      {
        'status': 'stopped',
        'end_date':
            endDate ?? DateTime.now().toIso8601String().substring(0, 10),
        'reason': reason,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<String> addAdverseEvent({
    required String medicationId,
    required String title,
    String severity = 'mild',
    String? occurredAt,
    String? notes,
  }) async {
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert('adverse_events', {
      'id': id,
      'medication_id': medicationId,
      'title': title,
      'severity': severity,
      'occurred_at':
          occurredAt ?? DateTime.now().toIso8601String().substring(0, 10),
      'notes': notes,
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> adverseEvents(String medicationId) async {
    final db = await _db;
    return db.query(
      'adverse_events',
      where: 'medication_id = ?',
      whereArgs: [medicationId],
      orderBy: 'occurred_at DESC',
    );
  }
}

class InjectionRepository {
  InjectionRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('injections', orderBy: 'planned_date ASC');
  }

  Future<List<Map<String, dynamic>>> listPending({int withinDays = 60}) async {
    final all = await listAll();
    final now = DateTime.now();
    return all.where((r) {
      if (r['actual_date'] != null) return false;
      final planned = DateTime.tryParse('${r['planned_date']}');
      if (planned == null) return false;
      return planned.isBefore(now.add(Duration(days: withinDays)));
    }).toList();
  }

  Future<void> insertMany(List<Map<String, dynamic>> rows) async {
    final db = await _db;
    final batch = db.batch();
    for (final row in rows) {
      batch.insert('injections', {
        'id': row['id'] ?? const Uuid().v4(),
        'drug': row['drug'],
        'planned_date': row['plannedDate'],
        'actual_date': row['actualDate'],
        'phase': row['phase'],
        'dose': row['dose'],
        'route': row['route'],
        'week_number': row['weekNumber'],
        'notes': row['notes'],
        // V13-20：预约/排期规则随记录一起落库（不传则留空 = 派生）。
        'next_appointment': row['nextAppointment'],
        'schedule_rule': row['scheduleRule'] ?? '',
        'deviation_days': row['deviationDays'],
        'deviation_reason': row['deviationReason'],
        'deviation_note': row['deviationNote'],
      });
      // V13-23：注射记录同批进统一时间轴；已完成的用实际日期。
      final injectionId = '${row['id'] ?? ''}';
      final at = '${row['actualDate'] ?? row['plannedDate'] ?? ''}';
      if (injectionId.isNotEmpty && at.isNotEmpty) {
        final done = '${row['actualDate'] ?? ''}'.trim().isNotEmpty;
        batch.insert(
          TimelineEventRepository.table,
          timelineEventRow(
            type: TimelineEventType.injection,
            at: at,
            refId: 'injection:$injectionId',
            title: done
                ? '注射 · ${row['drug'] ?? ''}'
                : '计划注射 · ${row['drug'] ?? ''}',
            subtitle: '${row['dose'] ?? ''} ${row['route'] ?? ''}'.trim(),
            payload: {
              'drug': row['drug'],
              'phase': row['phase'],
              'planned_date': row['plannedDate'],
              'actual_date': row['actualDate'],
            },
            id: 'tl_inj_$injectionId',
          ),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
    await batch.commit(noResult: true);
  }

  Future<void> clearPendingForDrug(String drug) async {
    final db = await _db;
    await db.delete(
      'injections',
      where: 'drug = ? AND actual_date IS NULL',
      whereArgs: [drug],
    );
  }

  /// V13-20：设置下次预约（医嘱/预约优先）。
  ///
  /// 只改这一行的 next_appointment 与 schedule_rule，不动 planned_date ——
  /// 产品不改写医嘱，预约只是「下次注射」的权威来源。
  Future<void> setNextAppointment(
    String id, {
    String? nextAppointment,
    String scheduleRule = kScheduleRuleDoctorPriority,
  }) async {
    final db = await _db;
    final trimmed = (nextAppointment ?? '').trim();
    await db.update(
      'injections',
      {
        'next_appointment': trimmed.isEmpty ? null : trimmed,
        'schedule_rule': trimmed.isEmpty ? '' : scheduleRule,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 完成注射：写实际日期，并按计划/预约计算偏差天数（只读展示用）。
  ///
  /// 偏差不阻断、不改医嘱；理由/备注在 V13-44 的补录入口填写。
  Future<void> complete(
    String id, {
    String? actualDate,
    String? deviationReason,
    String? deviationNote,
  }) async {
    final db = await _db;
    final actual =
        actualDate ?? DateTime.now().toIso8601String().substring(0, 10);
    final rows = await db.query(
      'injections',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    // V13-44：偏差原因只接受 7 值枚举；未知码直接拒绝，不猜也不落库。
    final reasonIssue = deviationReasonIssue(deviationReason);
    if (reasonIssue != null) throw ArgumentError(reasonIssue);
    final reason = (deviationReason ?? '').trim();
    final note = (deviationNote ?? '').trim();
    int? deviation;
    if (rows.isNotEmpty) {
      deviation = deviationDaysBetween(
        plannedDate: '${rows.first['planned_date'] ?? ''}',
        appointmentDate: '${rows.first['next_appointment'] ?? ''}',
        actualDate: actual,
      );
    }
    await db.update(
      'injections',
      {
        'actual_date': actual,
        'deviation_days': deviation,
        'deviation_reason': reason.isEmpty ? null : reason,
        'deviation_note': note.isEmpty ? null : note,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

class SymptomRepository {
  /// 测试可注入 Database，生产走 LocalDb。
  SymptomRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  /// none/trace/obvious → 排便表 blood 标志（0/1/2）。
  static int? bloodToBathroomFlag(String? bloodyStool) {
    switch (bloodyStool) {
      case 'none':
        return 0;
      case 'trace':
        return 1;
      case 'obvious':
        return 2;
      default:
        return null;
    }
  }

  /// 保存打卡。P0-3：**不再自动生成排便细表记录**——
  /// 打卡与细表是两套录入，自动同步会造成双份记录、两套便血档位。
  /// 历史 `source=checkin` 行在同一日期保存时清理，数据仍保留在本表。
  Future<void> upsert({
    required String date,
    int? painLevel,
    int? diarrheaCount,
    int? stoolType,
    String? bloodyStool,
    int? bloating,
    int? fatigue,
    bool? nausea,
    String? overallFeeling,
    bool? urgency,
    bool? mucus,
    int? bowelCount,
    // G2：日记补全
    bool? oralUlcer,
    bool? jointPain,
    String? jointPainSite,
    String? customItemsJson,
    // G4：睡眠/压力
    double? sleepHours,
    int? sleepQuality,
    bool? sleepInsomnia,
    int? nightWakes,
    int? stressLevel,
    String? stressSource,
    // V13-19：体重 / 体温 / 急性加重 / 夜间症状（PRD §2.7.1 新增 4 项）。
    // 未填写一律传 null → 存 NULL，不能把 0 当成真实测量。
    double? weightKg,
    double? feverC,
    bool? flareFlag,
    bool? nocturnalSymptom,
  }) async {
    final db = await _db;
    await db.transaction((txn) async {
      // data_flags 随 replace 语义保留：未提供新腹胀值时沿用旧标记，
      // 提供真实腹胀值（T1 修复后的新数据）则解除 bloating 修复标记。
      final existingRows = await txn.query(
        'symptom_diaries',
        where: 'date = ?',
        whereArgs: [date],
        limit: 1,
      );
      var dataFlags = existingRows.isEmpty
          ? 0
          : ((existingRows.first['data_flags'] as num?) ?? 0).toInt();
      if (bloating != null) {
        dataFlags &= ~kDataFlagBloatingReset;
      }

      // U12：25 个可写列的列名与布尔转 1/0 口径只在 checkin_patch.dart 维护
      // （kCheckinColumns + CheckinDraft.toFullRow），这里不再手写第二份列 map。
      // id/date/data_flags 不属于可写列，由仓库自行维护。
      final values = CheckinDraft(
        painLevel: painLevel,
        diarrheaCount: diarrheaCount,
        stoolType: stoolType,
        bloodyStool: bloodyStool,
        bloating: bloating,
        fatigue: fatigue,
        nausea: nausea,
        overallFeeling: overallFeeling,
        urgency: urgency,
        mucus: mucus,
        bowelCount: bowelCount,
        oralUlcer: oralUlcer,
        jointPain: jointPain,
        jointPainSite: jointPainSite,
        customItemsJson: customItemsJson,
        sleepHours: sleepHours,
        sleepQuality: sleepQuality,
        sleepInsomnia: sleepInsomnia,
        nightWakes: nightWakes,
        stressLevel: stressLevel,
        stressSource: stressSource,
        weightKg: weightKg,
        feverC: feverC,
        flareFlag: flareFlag,
        nocturnalSymptom: nocturnalSymptom,
      ).toFullRow();

      await txn.insert(
        'symptom_diaries',
        <String, Object?>{
          'id': const Uuid().v4(),
          'date': date,
          'data_flags': dataFlags,
          ...values,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      // P0-3：清理历史自动同步行（仅当日），不再写入新行。
      await txn.delete(
        'bathroom_records',
        where: "date = ? AND source = 'checkin'",
        whereArgs: [date],
      );
    });
  }

  /// V13-28：补录某天时**只改**体重/体温/急性加重/夜间症状四项，其余列原样保留。
  ///
  /// 不能复用 [upsert]：那是整行 replace，未传的列会被写成 NULL，
  /// 补录会把该日已有的腹痛、排便、睡眠记录一并清掉。
  /// 未触碰的字段传 `xxxTouched: false`，表示「不改动」而不是「清空」。
  Future<void> upsertWellness({
    required String date,
    double? weightKg,
    bool weightTouched = false,
    double? feverC,
    bool feverTouched = false,
    bool? flareFlag,
    bool flareTouched = false,
    bool? nocturnalSymptom,
    bool nocturnalTouched = false,
  }) async {
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'symptom_diaries',
        where: 'date = ?',
        whereArgs: [date],
        limit: 1,
      );
      // 已有日记：以原行为基底，只覆盖这四项；没有则新建一条只含这四项。
      final row = rows.isEmpty
          ? <String, Object?>{'id': const Uuid().v4(), 'date': date}
          : Map<String, Object?>.from(rows.first);
      if (weightTouched) row['weight_kg'] = weightKg;
      if (feverTouched) row['fever_c'] = feverC;
      if (flareTouched) {
        row['flare_flag'] = flareFlag == null ? null : (flareFlag ? 1 : 0);
      }
      if (nocturnalTouched) {
        row['nocturnal_symptom'] =
            nocturnalSymptom == null ? null : (nocturnalSymptom ? 1 : 0);
      }
      await txn.insert(
        'symptom_diaries',
        row,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  /// P1-2：补录写入。只覆盖 [patch] 里出现的列，其余列原样保留。
  ///
  /// 与 [upsertWellness] 同款语义，但字段范围由调用方决定（25 列任意组合）。
  /// 三条硬约束：
  /// 1) **绝不**走 [upsert] 的整行 replace——那会把没传的列写成 NULL；
  /// 2) **绝不**清理 `bathroom_records`（那是打卡保存的职责）；
  /// 3) `bloating` 的 `data_flags` 处理必须与 [upsert] 一致，否则补录
  ///    腹胀值后「腹胀已重置」的提示会错乱。
  /// 字段名由 `core/checkin/checkin_patch.dart` 的 `CheckinDraft` 生成。
  Future<void> upsertPatch({
    required String date,
    required Map<String, Object?> patch,
  }) async {
    final db = await _db;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'symptom_diaries',
        where: 'date = ?',
        whereArgs: [date],
        limit: 1,
      );
      // 已有日记：以原行为基底只覆盖 patch；没有则新建一条。
      final row = rows.isEmpty
          ? <String, Object?>{'id': const Uuid().v4(), 'date': date}
          : Map<String, Object?>.from(rows.first);
      row.addAll(patch);
      if (patch.containsKey('bloating') && patch['bloating'] != null) {
        final flags = ((row['data_flags'] as num?) ?? 0).toInt();
        row['data_flags'] = flags & ~kDataFlagBloatingReset;
      }
      await txn.insert(
        'symptom_diaries',
        row,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<Map<String, dynamic>?> getByDate(String date) async {
    final db = await _db;
    final rows = await db.query(
      'symptom_diaries',
      where: 'date = ?',
      whereArgs: [date],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('symptom_diaries', orderBy: 'date DESC');
  }
}

class BathroomRepository {
  BathroomRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  static const String table = 'bathroom_records';

  /// P2-B：删除一条排便细表记录，返回被删行快照供撤销；行不存在返回 null。
  ///
  /// 排便细表**不进**时间轴投影（`TimelineRepository._sourceRows` 只投影
  /// `symptom_diaries` 的 `diary:` 事件），所以这里不需要清投影。
  Future<Map<String, dynamic>?> deleteById(String id) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
    return rows.first;
  }

  /// 撤销用：原样写回被删行（含 id / source / daily_count / diarrhea_count）。
  Future<void> restoreRow(Map<String, dynamic> row) async {
    final db = await _db;
    await db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> insert({
    required String date,
    String? time,
    int? stoolType,
    bool? urgency,
    bool? blood,
    bool? mucus,
    String? notes,
    int? dailyCount,
  }) async {
    final db = await _db;
    await db.insert('bathroom_records', {
      'id': const Uuid().v4(),
      'date': date,
      'time': time,
      'stool_type': stoolType,
      'urgency': urgency == null ? null : (urgency ? 1 : 0),
      'blood': blood == null ? null : (blood ? 1 : 0),
      'mucus': mucus == null ? null : (mucus ? 1 : 0),
      'notes': notes,
      'source': 'manual',
      'daily_count': dailyCount,
    });
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('bathroom_records', orderBy: 'date DESC, time DESC');
  }

  Future<List<Map<String, dynamic>>> listByDate(String date) async {
    final db = await _db;
    return db.query(
      'bathroom_records',
      where: 'date = ?',
      whereArgs: [date],
      orderBy: 'time DESC',
    );
  }
}

class _LabDedupeHit {
  const _LabDedupeHit({
    required this.id,
    required this.itemCount,
    required this.hint,
  });

  final String id;
  final int itemCount;
  final String hint;
}

class ExamRepository {
  /// 测试可注入 Database，生产走 LocalDb。
  ExamRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// V13-17：记录级去重后写入（检查＝日期 + 六值类型，PRD §2.1.6.3）。
  ///
  /// 命中已有记录时不新增行、不覆盖旧行；判定失败时退回普通写入。
  Future<RecordInsertResult> insertWithDedupe({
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
    // V13-18：报告索引（对象键/相对路径），原件可删、索引保留。
    String? reportPath,
    // V13-27：备注（同一报告单多项目合并时列全部项目名）。
    String? note,
  }) async {
    final code = typeCode ?? examTypeCodeFromText(type);
    final key = buildExamRecordKey(date: date, type: code);
    final db = _dbOverride ?? LocalDb.instance.openedDatabase;
    if (db != null) {
      try {
        final rows = await db.query(
          'exams',
          columns: ['id', 'type', 'type_code'],
          where: 'date = ?',
          whereArgs: [date],
          orderBy: 'created_at DESC',
        );
        for (final row in rows) {
          final rowKey = buildExamRecordKey(
            date: date,
            type: examTypeCodeOfRow(row),
          );
          if (rowKey != key) continue;
          final label = (row['type'] ?? '').toString().trim();
          return RecordInsertResult.duplicate(
            id: row['id'] as String,
            hint: label.isEmpty ? '本机记录' : label,
          );
        }
      } catch (_) {
        // 去重查询失败不阻断保存。
      }
    }
    final id = await insert(
      date: date,
      type: type,
      bodyPart: bodyPart,
      findings: findings,
      diagnosis: diagnosis,
      score: score,
      scoreType: scoreType,
      scoreValue: scoreValue,
      scoreRaw: scoreRaw,
      scoreTableVersion: scoreTableVersion,
      comparison: comparison,
      typeCode: typeCode,
      reportPath: reportPath,
      note: note,
    );
    return RecordInsertResult.created(id);
  }

  Future<String> insert({
    required String date,
    required String type,
    String? bodyPart,
    String? findings,
    String? diagnosis,
    String? score,
    // V13-12：评分三拆。score 仍保留兼容（旧版本读取），新数据以三列为主。
    String? scoreType,
    double? scoreValue,
    String? scoreRaw,
    String? scoreTableVersion,
    String? comparison,
    // V13-14：六值类型编码。未显式传入时由 type 原文映射，旧调用方无需改动。
    String? typeCode,
    // V13-18：报告索引。空串按「未填写」存 NULL，避免出现假的空路径。
    String? reportPath,
    // V13-27：备注（多项目合并时列全部项目名）。空串存 NULL。
    String? note,
  }) async {
    final db = await _db;
    final id = const Uuid().v4();
    // R14-04：诊断结论 / 与前次对比留空存 NULL，不写空串（与报告索引、备注同口径）。
    final diagnosisText = (diagnosis ?? '').trim();
    final comparisonText = (comparison ?? '').trim();
    await db.insert('exams', {
      'id': id,
      'date': date,
      'type': type,
      // type 存报告原名称（原值留档），type_code 存六值编码用于统计分组。
      'type_code': typeCode ?? examTypeCodeFromText(type),
      'body_part': bodyPart,
      'findings': findings,
      'diagnosis': diagnosisText.isEmpty ? null : diagnosisText,
      'score': score,
      'score_type': scoreType ?? '',
      'score_value': scoreValue,
      'score_raw': scoreRaw,
      'score_table_version': scoreTableVersion,
      'report_path':
          (reportPath ?? '').trim().isEmpty ? null : reportPath!.trim(),
      'comparison': comparisonText.isEmpty ? null : comparisonText,
      'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
    // V13-23：检查记录同时进统一时间轴（增量、不重复）。
    await appendTimelineEvent(
      db,
      type: TimelineEventType.exam,
      at: date,
      refId: 'exam:$id',
      title: '检查 · $type',
      subtitle: bodyPart ?? '',
      // R14-04：诊断结论/与前次对比进 payload，时间轴详情可查（结论/对比 两个标签）。
      payload: {
        'type': type,
        'body_part': bodyPart,
        if (diagnosisText.isNotEmpty) 'conclusion': diagnosisText,
        if (comparisonText.isNotEmpty) 'compare': comparisonText,
      },
    );
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('exams', orderBy: 'date DESC');
  }

  /// V13-18：待推送检查（尚未拿到 server_id）。断网时先落本机，联网后重推。
  Future<List<Map<String, dynamic>>> pendingSync({int limit = 50}) async {
    final db = await _db;
    return db.query(
      'exams',
      where: 'server_id IS NULL OR server_id = \'\'',
      orderBy: 'date ASC, created_at ASC',
      limit: limit,
    );
  }

  Future<int> countPendingSync() async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM exams WHERE server_id IS NULL OR server_id = \'\'',
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// 推送成功后回写服务端 id 与时间；重复推送因此不会再次发生。
  Future<void> markSynced(String localId, String serverId, {String? at}) async {
    final db = await _db;
    await db.update(
      'exams',
      {
        'server_id': serverId,
        'synced_at': at ?? DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [localId],
    );
  }
}

/// R14-05：文本字段统一口径——trim 后为空写 NULL，避免库里出现空串脏数据。
String? _blankToNull(String? value) {
  final text = (value ?? '').trim();
  return text.isEmpty ? null : text;
}

class SurgeryRepository {
  /// 测试可注入 Database，生产走 LocalDb。
  SurgeryRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  Future<Database> get _db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  Future<String> insert({
    required String date,
    String? type,
    String? bodyPart,
    String? findings,
    String? procedure,
    double? resectedLengthCm,
    String? anastomosis,
    String? surgeon,
    String? notes,
  }) async {
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert('surgeries', {
      'id': id,
      'date': date,
      'type': _blankToNull(type),
      'body_part': _blankToNull(bodyPart),
      'findings': _blankToNull(findings),
      'procedure': _blankToNull(procedure),
      'resected_length_cm': resectedLengthCm,
      'anastomosis': _blankToNull(anastomosis),
      'surgeon': _blankToNull(surgeon),
      'notes': _blankToNull(notes),
    });
    return id;
  }

  /// R14-05：修改已有手术记录。只更新传进来的字段；文本留空同样写 NULL。
  Future<void> update({
    required String id,
    String? date,
    String? type,
    String? bodyPart,
    String? findings,
    String? procedure,
    double? resectedLengthCm,
    String? anastomosis,
    String? surgeon,
    String? notes,
  }) async {
    final db = await _db;
    final values = <String, Object?>{
      if (date != null) 'date': date.trim(),
      if (type != null) 'type': _blankToNull(type),
      if (bodyPart != null) 'body_part': _blankToNull(bodyPart),
      if (findings != null) 'findings': _blankToNull(findings),
      if (procedure != null) 'procedure': _blankToNull(procedure),
      if (resectedLengthCm != null) 'resected_length_cm': resectedLengthCm,
      if (anastomosis != null) 'anastomosis': _blankToNull(anastomosis),
      if (surgeon != null) 'surgeon': _blankToNull(surgeon),
      if (notes != null) 'notes': _blankToNull(notes),
    };
    if (values.isEmpty) return;
    await db.update('surgeries', values, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('surgeries', orderBy: 'date DESC');
  }
}

/// 本地检验指标序列（趋势图）
class LabSeriesRepository {
  LabSeriesRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  /// 按规范名提取时间序列，如 CRP / 钙卫蛋白。
  ///
  /// H17：必须精确匹配 `name_norm`。此前用 `LIKE '%白蛋白%'` 会把
  /// 「前白蛋白」混进白蛋白趋势（量级差 5–10 倍），医生摘要与活动度卡同受影响。
  Future<List<Map<String, dynamic>>> seriesByName(String nameNorm) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '''
      SELECT labs.date AS date, lab_items.value AS value,
             lab_items.unit AS unit,
             lab_items.value_text AS value_text,
             lab_items.value_operator AS value_operator,
             lab_items.value_qualitative AS value_qualitative,
             lab_items.name_raw AS name_raw,
             lab_items.confidence AS confidence,
             lab_items.aliases_hit AS aliases_hit,
             lab_items.source_pdf AS source_pdf,
             lab_items.corrected AS corrected
      FROM lab_items
      INNER JOIN labs ON labs.id = lab_items.lab_id
      WHERE lab_items.name_norm = ?
      ORDER BY labs.date ASC
      ''',
      [nameNorm],
    );
    return rows;
  }

  /// 全部检验明细（带日期、参考范围与异常标记），供预警规则表统一读取。
  Future<List<Map<String, dynamic>>> allRowsWithMeta() async {
    final db = await _db;
    return db.rawQuery(
      '''
      SELECT labs.date AS date, lab_items.name_norm AS name_norm,
             lab_items.value AS value, lab_items.unit AS unit,
             lab_items.value_text AS value_text,
             lab_items.value_operator AS value_operator,
             lab_items.value_qualitative AS value_qualitative,
             lab_items.ref_min AS ref_min, lab_items.ref_max AS ref_max,
             lab_items.flag AS flag
      FROM lab_items
      INNER JOIN labs ON labs.id = lab_items.lab_id
      ORDER BY labs.date ASC
      ''',
    );
  }

  /// 只返回可数值比较的行（V13-10）。
  ///
  /// 带运算符（`>1800`）或定性（`阴性`）的结果只保留原文，不进入趋势曲线、
  /// 排序与数值预警；调用方需要展示原文时用 [seriesByName]。
  Future<List<Map<String, dynamic>>> comparableSeriesByName(
    String nameNorm,
  ) async {
    final rows = await seriesByName(nameNorm);
    return rows.where(labRowComparable).toList();
  }

  /// 汇总：最近一次各核心指标
  Future<Map<String, Map<String, dynamic>>> latestCore() async {
    final out = <String, Map<String, dynamic>>{};
    for (final n in kCoreLabNames) {
      final s = await seriesByName(n);
      if (s.isNotEmpty) out[n] = s.last;
    }
    return out;
  }
}

/// 病程时间线：聚合本机事件
class TimelineRepository {
  Future<Database> get _db => LocalDb.instance.database;

  Future<List<Map<String, dynamic>>> events({int limit = 200}) async {
    final db = await _db;
    final out = <Map<String, dynamic>>[];

    final labs = await db.rawQuery(
      'SELECT date, hospital, source FROM labs ORDER BY date DESC LIMIT ?',
      [limit],
    );
    for (final r in labs) {
      out.add({
        'date': r['date'],
        'type': 'lab',
        'title': '检验 · ${r['hospital'] ?? ''}',
        'subtitle': '来源 ${r['source']}',
      });
    }

    final meds = await db.query('medications', orderBy: 'start_date DESC');
    for (final r in meds) {
      out.add({
        'date': r['start_date'],
        'type': 'med',
        'title': '用药 · ${r['drug_name']}',
        'subtitle': '${r['dosage']} ${r['frequency']}',
      });
      if (r['end_date'] != null) {
        out.add({
          'date': r['end_date'],
          'type': 'med_end',
          'title': '停药 · ${r['drug_name']}',
          'subtitle': '${r['reason'] ?? ''}',
        });
      }
    }

    final inj = await db.query('injections');
    for (final r in inj) {
      final d = r['actual_date'] ?? r['planned_date'];
      out.add({
        'date': d,
        'type': r['actual_date'] != null ? 'inj_done' : 'inj_plan',
        'title': '注射 · ${r['drug']}',
        'subtitle': '${r['dose']} W${r['week_number']}',
      });
    }

    final ex = await db.query('exams', orderBy: 'date DESC');
    for (final r in ex) {
      out.add({
        'date': r['date'],
        'type': 'exam',
        'title': '检查 · ${r['type']}',
        'subtitle': '${r['body_part'] ?? ''} ${r['score'] ?? ''}',
      });
    }

    final sg = await db.query('surgeries', orderBy: 'date DESC');
    for (final r in sg) {
      out.add({
        'date': r['date'],
        'type': 'surgery',
        'title': '手术 · ${r['type'] ?? ''}',
        'subtitle': '${r['body_part'] ?? ''} ${r['procedure'] ?? ''}',
      });
    }

    final qol = await db.query('quality_surveys', orderBy: 'date DESC');
    for (final r in qol) {
      out.add({
        'date': r['date'],
        'type': 'qol',
        'title': '量表 · ${r['kind']}',
        'subtitle': '${r['total']} 分',
      });
    }

    out.sort((a, b) => ('${b['date']}').compareTo('${a['date']}'));
    return out.take(limit).toList();
  }
}

/// G6：食物标签日志（本地 v7 food_logs）。
class FoodRepository {
  FoodRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  Future<String> insert({
    required String date,
    required String foods,
    String? meal,
    double? calories,
    double? proteinG,
  }) async {
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert('food_logs', {
      'id': id,
      'date': date,
      'meal': meal,
      'foods': foods,
      'calories': calories,
      'protein_g': proteinG,
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('food_logs', orderBy: 'date DESC, created_at DESC');
  }

  Future<void> delete(String id) async {
    final db = await _db;
    await db.delete('food_logs', where: 'id = ?', whereArgs: [id]);
  }
}

/// D2：药物评价（本地表 drug_reviews，可匿名上传）。
class DrugReviewRepository {
  DrugReviewRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  Future<String> insert({
    required String drugName,
    required int efficacy,
    required int seSideEffect,
    String? ibdType,
    String? sideEffectTypes,
    bool? stillUsing,
    String? comment,
  }) async {
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert('drug_reviews', {
      'id': id,
      'drug_name': drugName,
      'ibd_type': ibdType,
      'efficacy': efficacy,
      'se_side_effect': seSideEffect,
      'side_effect_types': sideEffectTypes,
      'still_using': stillUsing == null ? null : (stillUsing ? 1 : 0),
      'comment': comment,
      'uploaded': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await _db;
    return db.query('drug_reviews', orderBy: 'created_at DESC');
  }

  Future<void> delete(String id) async {
    final db = await _db;
    await db.delete('drug_reviews', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> markUploaded(String id) async {
    final db = await _db;
    await db.update(
      'drug_reviews',
      {'uploaded': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

/// 生活质量/心理量表（本地，v3）
class QualitySurveyRepository {
  QualitySurveyRepository({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;
  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;

  static const String table = 'quality_surveys';

  /// 时间轴投影前缀：`TimelineRepository._sourceRows` 里的 `qol:<id>`。
  static const String timelinePrefix = 'qol';

  /// P2-B：删除一条量表记录，返回被删行快照供撤销；行不存在返回 null。
  ///
  /// 会同步清掉时间轴上的 `qol:<id>` 事件，否则量表删了时间轴还留着。
  Future<Map<String, dynamic>?> deleteById(String id) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    await deleteTimelineProjection(db, timelinePrefix, id);
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
    return rows.first;
  }

  /// 撤销用：原样写回被删行（含 id / created_at / detail_json）。
  Future<void> restoreRow(Map<String, dynamic> row) async {
    final db = await _db;
    await db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String> save({
    required String date,
    required String kind,
    required int total,
    Map<String, dynamic>? detail,
  }) async {
    final db = await _db;
    final id = const Uuid().v4();
    await db.insert('quality_surveys', {
      'id': id,
      'date': date,
      'kind': kind,
      'total': total,
      'detail_json': detail == null ? null : jsonEncode(detail),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll({String? kind}) async {
    final db = await _db;
    return db.query(
      'quality_surveys',
      where: kind == null ? null : 'kind = ?',
      whereArgs: kind == null ? null : [kind],
      orderBy: 'date DESC, created_at DESC',
    );
  }
}

/// 服药打卡：按药 + 日期 + 时间点（早/午/晚）
class MedicationCheckinRepository {
  Future<Database> get _db => LocalDb.instance.database;

  Future<void> markTaken({
    required String medicationId,
    required String date,
    required String slot,
  }) async {
    final db = await _db;
    await db.insert(
      'medication_checkins',
      {
        'id': const Uuid().v4(),
        'medication_id': medicationId,
        'date': date,
        'slot': slot,
        'taken_at': DateTime.now().toIso8601String(),
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> unmark({
    required String medicationId,
    required String date,
    required String slot,
  }) async {
    final db = await _db;
    await db.delete(
      'medication_checkins',
      where: 'medication_id = ? AND date = ? AND slot = ?',
      whereArgs: [medicationId, date, slot],
    );
  }

  /// 某日所有打卡（slot 集合）
  Future<Set<String>> slotsForDate(String medicationId, String date) async {
    final db = await _db;
    final rows = await db.query(
      'medication_checkins',
      where: 'medication_id = ? AND date = ?',
      whereArgs: [medicationId, date],
    );
    return rows.map((r) => '${r['slot']}').toSet();
  }

  /// 日历着色：该月每日打卡次数
  Future<Map<String, int>> takenCountByDate({int days = 60}) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT date, COUNT(*) AS c FROM medication_checkins
      GROUP BY date ORDER BY date DESC LIMIT ?
    ''', [days]);
    final out = <String, int>{};
    for (final r in rows) {
      out['${r['date']}'] = (r['c'] as num).toInt();
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> listForDate(String date) async {
    final db = await _db;
    return db.query(
      'medication_checkins',
      where: 'date = ?',
      whereArgs: [date],
    );
  }
}
