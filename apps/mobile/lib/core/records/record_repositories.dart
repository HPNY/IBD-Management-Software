import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/records/adverse_facts.dart';
import 'package:ibd_mobile/core/records/disease_facts.dart';
import 'package:ibd_mobile/core/records/psych_facts.dart';
import 'package:ibd_mobile/core/records/record_entities.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

/// V13-21：记录型实体的读写层（PRD §2.8–§2.10、§2.7.4）。
///
/// 全部只记录事实：不写诊断结论、不判断是否需要接种、不估算 BMI、
/// 不给心理诊断。表由 `LocalDb.ensureRecordTables` 建（库版本 v22）。

abstract class _RecordRepoBase {
  _RecordRepoBase({Database? database}) : _dbOverride = database;

  final Database? _dbOverride;

  Future<Database> get db async {
    final injected = _dbOverride;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 表名（与子类既有 `static const String table` 一致）。
  ///
  /// 默认空串：`test/` 下直接继承子类的 `_FakeXRepo` 不覆盖也能编译通过；
  /// `deleteById` 在空表名时直接返回 null，不会打到真实库。
  String get tableName => '';

  /// 时间轴投影前缀：`TimelineRepository._sourceRows` 里 `refId` 冒号前的部分。
  /// 删除源记录时必须同步删 `timeline_events` 里 `ref_id = '<prefix>:<id>'` 的行，
  /// 否则时间轴会留下指向已删记录的幽灵事件。
  String get timelineRefPrefix => '';

  /// 允许被编辑的列白名单（防越权改 `id` / `created_at` / 外键指向）。
  Set<String> get editableColumns => const <String>{};

  /// 删除并返回被删行的完整快照（供撤销原样写回）；行不存在时返回 null。
  ///
  /// 会同步清掉时间轴投影；投影表不存在（旧库）时跳过。
  Future<Map<String, dynamic>?> deleteById(String id) async {
    if (tableName.isEmpty) return null;
    final db = await this.db;
    final rows = await db.query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    await deleteTimelineProjection(db, timelineRefPrefix, id);
    await db.delete(tableName, where: 'id = ?', whereArgs: [id]);
    return rows.first;
  }

  /// 按白名单更新；`values` 里不在 `editableColumns` 的键被丢弃。
  Future<void> updateById(String id, Map<String, dynamic> values) async {
    final patch = <String, dynamic>{
      for (final e in values.entries)
        if (editableColumns.contains(e.key)) e.key: e.value,
    };
    if (patch.isEmpty) return;
    final db = await this.db;
    await db.update(tableName, patch, where: 'id = ?', whereArgs: [id]);
  }

  /// 撤销用：把删除前的快照原样写回（含 id / created_at）。
  ///
  /// 用 `ConflictAlgorithm.replace`，重复撤销不会抛主键冲突。
  Future<void> restoreRow(Map<String, dynamic> row) async {
    final db = await this.db;
    await db.insert(
      tableName,
      row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

/// 就诊 / 住院 / 急诊事件（Encounter）。
class EncounterRepository extends _RecordRepoBase {
  EncounterRepository({super.database});

  static const String table = 'encounters';
  @override
  String get tableName => table;

  @override
  String get timelineRefPrefix => 'encounter';

  @override
  Set<String> get editableColumns => const {
    'visit_date',
    'encounter_type',
    'facility',
    'department',
    'doctor',
    'chief_complaint',
    'management',
    'admitted_at',
    'discharged_at',
    'admission_no',
    'discharge_summary_path',
    'note',
  };

  /// 编辑：与 [insert] 同签名 + [id]，字段归一化完全复用。
  Future<void> update({
    required String id,
    required String date,
    String? type,
    String? facility,
    String? department,
    String? doctor,
    String? chiefComplaint,
    String? management,
    String? admittedAt,
    String? dischargedAt,
    String? admissionNo,
    String? dischargeSummaryPath,
    String? note,
  }) async {
    await updateById(id, {
      'visit_date': date.trim(),
      'encounter_type': encounterTypeOrDefault(type).code,
      'facility': _text(facility),
      'department': _text(department),
      'doctor': _text(doctor),
      'chief_complaint': _text(chiefComplaint),
      'management': _text(management),
      'admitted_at': _text(admittedAt),
      'discharged_at': _text(dischargedAt),
      'admission_no': _text(admissionNo),
      'discharge_summary_path': _text(dischargeSummaryPath),
      'note': _text(note),
    });
  }

  Future<String> insert({
    required String date,
    String? type,
    String? facility,
    String? department,
    String? doctor,
    String? chiefComplaint,
    String? management,
    String? admittedAt,
    String? dischargedAt,
    String? admissionNo,
    String? dischargeSummaryPath,
    String? note,
  }) async {
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'visit_date': date.trim(),
      'encounter_type': encounterTypeOrDefault(type).code,
      'facility': _text(facility),
      'department': _text(department),
      'doctor': _text(doctor),
      'chief_complaint': _text(chiefComplaint),
      'management': _text(management),
      'admitted_at': _text(admittedAt),
      'discharged_at': _text(dischargedAt),
      'admission_no': _text(admissionNo),
      'discharge_summary_path': _text(dischargeSummaryPath),
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll({String? type}) async {
    final db = await this.db;
    final raw = type?.trim() ?? '';
    final code = encounterTypeFromCode(raw)?.code;
    // 传了类型但认不出来时返回空，不能静默当成「全部」，否则筛选会骗人。
    if (raw.isNotEmpty && code == null) {
      return const [];
    }
    return db.query(
      table,
      where: code == null ? null : 'encounter_type = ?',
      whereArgs: code == null ? null : [code],
      orderBy: 'visit_date DESC, created_at DESC',
    );
  }
}

/// 疫苗接种 / 感染筛查（VaccinationRecord + InfectionScreening 共用表）。
class ImmunizationRepository extends _RecordRepoBase {
  ImmunizationRepository({super.database});

  static const String table = 'immunizations';
  @override
  String get tableName => table;

  @override
  String get timelineRefPrefix => 'immunization';

  @override
  Set<String> get editableColumns => const {
    'record_date',
    'category',
    'item',
    'dose_no',
    'result',
    'note',
  };

  /// 编辑：与 [insert] 同签名 + [id]。
  Future<void> update({
    required String id,
    required String date,
    String? category,
    required String item,
    int? doseNo,
    String? result,
    String? note,
  }) async {
    await updateById(id, {
      'record_date': date.trim(),
      'category': immunizationCategoryOrDefault(category).code,
      'item': item.trim(),
      'dose_no': doseNo,
      'result': _text(result),
      'note': _text(note),
    });
  }

  Future<String> insert({
    required String date,
    String? category,
    required String item,
    int? doseNo,
    String? result,
    String? note,
  }) async {
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'record_date': date.trim(),
      'category': immunizationCategoryOrDefault(category).code,
      'item': item.trim(),
      'dose_no': doseNo,
      'result': _text(result),
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll({String? category}) async {
    final db = await this.db;
    final raw = category?.trim() ?? '';
    final code = immunizationCategoryFromCode(raw)?.code;
    // 传了类别但认不出来时返回空，不能静默当成「全部」。
    if (raw.isNotEmpty && code == null) {
      return const [];
    }
    return db.query(
      table,
      where: code == null ? null : 'category = ?',
      whereArgs: code == null ? null : [code],
      orderBy: 'record_date DESC, created_at DESC',
    );
  }
}

/// 营养状态（NutritionRecord）：体重 + 可选身高算 BMI，缺失留空。
class NutritionRepository extends _RecordRepoBase {
  NutritionRepository({super.database});

  static const String table = 'nutrition_records';
  @override
  String get tableName => table;

  @override
  String get timelineRefPrefix => 'nutrition';

  @override
  Set<String> get editableColumns => const {
    'record_date',
    'weight_kg',
    'height_cm',
    'bmi',
    'special_diet',
    'diet_start',
    'diet_end',
    'note',
  };

  /// 编辑：与 [insert] 同签名 + [id]。
  Future<void> update({
    required String id,
    required String date,
    double? weightKg,
    double? heightCm,
    String? specialDiet,
    String? dietStart,
    String? dietEnd,
    String? note,
  }) async {
    await updateById(id, {
      'record_date': date.trim(),
      'weight_kg': weightKg,
      'height_cm': heightCm,
      // BMI 是派生列：改了体重/身高必须一起重算，否则列表与时间轴显示旧值。
      'bmi': bmiFrom(weightKg: weightKg, heightCm: heightCm),
      'special_diet': _text(specialDiet),
      'diet_start': _text(dietStart),
      'diet_end': _text(dietEnd),
      'note': _text(note),
    });
  }

  Future<String> insert({
    required String date,
    double? weightKg,
    double? heightCm,
    String? specialDiet,
    String? dietStart,
    String? dietEnd,
    String? note,
  }) async {
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'record_date': date.trim(),
      'weight_kg': weightKg,
      'height_cm': heightCm,
      'bmi': bmiFrom(weightKg: weightKg, heightCm: heightCm), // 派生值留档，可回溯
      'special_diet': _text(specialDiet),
      'diet_start': _text(dietStart),
      'diet_end': _text(dietEnd),
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await this.db;
    return db.query(table, orderBy: 'record_date DESC, created_at DESC');
  }
}

/// 轻量心理筛查（PsychCheck：PHQ-2 / GAD-2 / 受影响天数）。
class PsychCheckRepository extends _RecordRepoBase {
  PsychCheckRepository({super.database});

  static const String table = 'psych_checks';
  @override
  String get tableName => table;

  @override
  String get timelineRefPrefix => 'psych';

  @override
  Set<String> get editableColumns => const {
    'check_date',
    'phq2',
    'gad2',
    'work_affected_days',
    'note',
  };

  /// 编辑：复用 [insert] 的 [psychDraftIssue] 校验，不接受非法评分。
  Future<void> update({
    required String id,
    required String date,
    int? phq2,
    int? gad2,
    int? workAffectedDays,
    String? note,
  }) async {
    final issue = psychDraftIssue(
      date: date,
      phq2: phq2,
      gad2: gad2,
      workAffectedDays: workAffectedDays,
    );
    if (issue != null) {
      throw ArgumentError.value(date, 'psychCheck', issue);
    }
    await updateById(id, {
      'check_date': date.trim(),
      'phq2': phq2,
      'gad2': gad2,
      'work_affected_days': workAffectedDays,
      'note': _text(note),
    });
  }

  /// V13-34：三项全空或量程越界的记录直接拒绝写入（界面与仓储双层校验）。
  Future<String> insert({
    required String date,
    int? phq2,
    int? gad2,
    int? workAffectedDays,
    String? note,
  }) async {
    final issue = psychDraftIssue(
      date: date,
      phq2: phq2,
      gad2: gad2,
      workAffectedDays: workAffectedDays,
    );
    if (issue != null) {
      throw ArgumentError.value(date, 'psychCheck', issue);
    }
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'check_date': date.trim(),
      'phq2': phq2,
      'gad2': gad2,
      'work_affected_days': workAffectedDays,
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll() async {
    final db = await this.db;
    return db.query(table, orderBy: 'check_date DESC, created_at DESC');
  }
}

/// 疾病事件（DiseaseEvent：确诊 / 复发 / 并发症）。
class DiseaseEventRepository extends _RecordRepoBase {
  DiseaseEventRepository({super.database});

  static const String table = 'disease_events';
  @override
  String get tableName => table;

  @override
  String get timelineRefPrefix => 'disease';

  @override
  Set<String> get editableColumns => const {
    'event_date',
    'event_type',
    'description',
    'note',
  };

  /// 编辑：复用 [insert] 的日期必填校验。
  Future<void> update({
    required String id,
    required String date,
    String? type,
    String? description,
    String? note,
  }) async {
    final day = date.trim();
    if (day.isEmpty) {
      throw ArgumentError.value(date, 'diseaseEvent', '疾病事件必须填写发生日期');
    }
    await updateById(id, {
      'event_date': day,
      'event_type': diseaseEventTypeOrDefault(type).code,
      'description': _text(description),
      'note': _text(note),
    });
  }

  Future<String> insert({
    required String date,
    String? type,
    String? description,
    String? note,
  }) async {
    final day = date.trim();
    if (day.isEmpty) {
      throw ArgumentError.value(date, 'diseaseEvent', '疾病事件必须填写发生日期');
    }
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'event_date': day,
      'event_type': diseaseEventTypeOrDefault(type).code,
      'description': _text(description),
      'note': _text(note),
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> listAll({String? type}) async {
    final db = await this.db;
    final raw = type?.trim() ?? '';
    final code = diseaseEventTypeFromCode(raw)?.code;
    // 传了类型但认不出来时返回空，不能静默当成「全部」。
    if (raw.isNotEmpty && code == null) {
      return const [];
    }
    return db.query(
      table,
      where: code == null ? null : 'event_type = ?',
      whereArgs: code == null ? null : [code],
      orderBy: 'event_date DESC, created_at DESC',
    );
  }
}

/// 不良反应事件（AdverseEvent：药物相关的反应记录）。
///
/// 表结构见 `LocalDb` 的 `adverse_events`（库 v1 起就有）；此处补 App 端读写，
/// 并联表带出药物名，供列表与时间轴使用。
class AdverseEventRepository extends _RecordRepoBase {
  AdverseEventRepository({super.database});

  static const String table = 'adverse_events';
  @override
  String get tableName => table;

  @override
  String get timelineRefPrefix => 'adverse';

  @override
  Set<String> get editableColumns => const {
    'title',
    'severity',
    'occurred_at',
    'notes',
    // 刻意不含 medication_id（U4 裁定）：关联后不允许改指向，
    // 否则可能挂到已删除的药物上，留下孤儿不良反应记录。
  };

  /// 编辑：与 [insert] 同签名但**不接受 medicationId**（见 [editableColumns]）。
  Future<void> update({
    required String id,
    required String title,
    String severity = 'mild',
    required String occurredAt,
    String? notes,
  }) async {
    final name = title.trim();
    final titleIssue = adverseEventTitleIssue(name);
    if (titleIssue != null) {
      throw ArgumentError.value(title, 'adverseEvent', titleIssue);
    }
    final severityIssue = adverseSeverityIssue(severity);
    if (severityIssue != null) {
      throw ArgumentError.value(severity, 'adverseEvent', severityIssue);
    }
    final day = occurredAt.trim();
    if (day.isEmpty) {
      throw ArgumentError.value(occurredAt, 'adverseEvent', '不良反应必须填写发生日期');
    }
    await updateById(id, {
      'title': name,
      'severity': adverseSeverityOrDefault(severity).code,
      'occurred_at': day,
      'notes': _text(notes),
    });
  }

  Future<String> insert({
    required String medicationId,
    required String title,
    String severity = 'mild',
    required String occurredAt,
    String? notes,
  }) async {
    final medId = medicationId.trim();
    if (medId.isEmpty) {
      throw ArgumentError.value(medicationId, 'adverseEvent', '不良反应必须关联一种药物');
    }
    final name = title.trim();
    final titleIssue = adverseEventTitleIssue(name);
    if (titleIssue != null) {
      throw ArgumentError.value(title, 'adverseEvent', titleIssue);
    }
    final severityIssue = adverseSeverityIssue(severity);
    if (severityIssue != null) {
      throw ArgumentError.value(severity, 'adverseEvent', severityIssue);
    }
    final day = occurredAt.trim();
    if (day.isEmpty) {
      throw ArgumentError.value(occurredAt, 'adverseEvent', '不良反应必须填写发生日期');
    }
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'medication_id': medId,
      'title': name,
      'severity': adverseSeverityOrDefault(severity).code,
      'occurred_at': day,
      'notes': _text(notes),
    });
    return id;
  }

  /// R14-07：待推送的不良反应（尚未拿到服务端 id）。
  ///
  /// 列由 `LocalDb.addAdverseSyncColumns` 幂等补齐，测试库也走同一条路径。
  Future<List<Map<String, dynamic>>> pendingSync({int limit = 50}) async {
    final db = await this.db;
    await LocalDb.instance.addAdverseSyncColumns(db);
    return db.query(
      table,
      where: 'server_id IS NULL OR server_id = \'\'',
      orderBy: 'occurred_at ASC, id ASC',
      limit: limit,
    );
  }

  Future<int> countPendingSync() async {
    final db = await this.db;
    await LocalDb.instance.addAdverseSyncColumns(db);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM adverse_events '
      "WHERE server_id IS NULL OR server_id = ''",
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// 推送成功后回写服务端 id 与时间，重复同步因此不会再次推送。
  Future<void> markSynced(String localId, String serverId, {String? at}) async {
    final db = await this.db;
    await LocalDb.instance.addAdverseSyncColumns(db);
    await db.update(
      table,
      {
        'server_id': serverId,
        'synced_at': at ?? DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [localId],
    );
  }

  /// 列表：按发生日期倒序；每行补 `medication_name`（联表，缺失显示「未知药物」）。
  Future<List<Map<String, dynamic>>> listAll({String? medicationId}) async {
    final db = await this.db;
    final medId = (medicationId ?? '').trim();
    final rows = await db.query(
      table,
      where: medId.isEmpty ? null : 'medication_id = ?',
      whereArgs: medId.isEmpty ? null : [medId],
      orderBy: 'occurred_at DESC, id ASC',
    );
    if (rows.isEmpty) return const [];
    final meds = await db.query('medications', columns: ['id', 'drug_name']);
    final names = <String, String>{
      for (final m in meds) "${m['id']}": "${m['drug_name'] ?? ''}",
    };
    return [
      for (final r in rows)
        {
          ...r,
          'medication_name':
              (names["${r['medication_id']}"] ?? '').trim().isEmpty
                  ? '未知药物'
                  : (names["${r['medication_id']}"] ?? '').trim(),
        },
    ];
  }
}

/// 删除时间轴投影行。
///
/// 先探测 `timeline_events` 是否存在（旧库未建 v22 表时直接跳过），
/// 不用 try/catch 吞异常——吞掉后「投影没删掉」与「表不存在」无法区分。
///
/// 公开给 `core/db/repositories.dart` 复用（量表/排便/用药的删除也要清投影），
/// 避免在第二个文件里再写一份探测逻辑。
Future<void> deleteTimelineProjection(
  Database db,
  String prefix,
  String id,
) async {
  if (prefix.isEmpty) return;
  final exists = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'timeline_events'",
  );
  if (exists.isEmpty) return;
  await db.delete(
    'timeline_events',
    where: 'ref_id = ?',
    whereArgs: ['$prefix:$id'],
  );
}

String? _text(String? raw) {
  final t = (raw ?? '').trim();
  return t.isEmpty ? null : t;
}
