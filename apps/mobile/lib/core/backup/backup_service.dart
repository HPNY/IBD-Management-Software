import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../db/local_db.dart';
import '../lab/lab_wide.dart';
import '../medication/medication_history_repositories.dart';
import '../db/repositories.dart';
import '../exam/exam_type.dart';
import '../export/export_naming.dart';
import '../parse/parse_review.dart';
import '../parse/processed_pdf.dart';
import '../skill/local_skill_store.dart';
import '../todo/todo_repository.dart';
import 'backup_crypto.dart';

/// 本地导出/导入 + 可选云密文快照。
///
/// H1/H19/A2-O-13：导出与恢复必须**同构**——导出什么就能恢复什么；
/// 检查/手术/用药打卡/副作用/症状/排便/量表/饮食/药评全部纳入。
/// 恢复按主键（症状按日期、打卡按唯一键）幂等，重复恢复不翻倍。
class BackupService {
  BackupService(this.appUserId, {Database? database}) : _dbOverride = database;

  final String appUserId;
  final Database? _dbOverride;

  Future<Database> get _db async =>
      _dbOverride ?? await LocalDb.instance.database;
  static const _kPass = 'ibd_backup_passphrase_v2';
  static const _legacyPass = 'ibd_backup_passphrase';

  // V13-42：命名与格式契约统一放在 `core/export/export_naming.dart`，
  // 此处保留公开别名，便于调用方与测试按 BackupService 引用。
  static const String backupFormat = ExportNaming.backupFormat;
  static const String legacyBackupFormat = ExportNaming.legacyBackupFormat;
  static const int backupSchemaVersion = ExportNaming.backupSchemaVersion;
  static const String backupFilePrefix = ExportNaming.backupFilePrefix;
  static const String backupFileExtension = ExportNaming.backupFileExtension;
  static const List<String> backupTopLevelKeys =
      ExportNaming.backupTopLevelKeys;

  /// 时间戳片段：`yyyy-MM-ddTHH-mm-ss`（本地时间）。
  static String backupTimeStamp(DateTime t) => ExportNaming.timeStamp(t);

  /// 导出文件名：`ibders_backup_<yyyy-MM-ddTHH-mm-ss>.json`。
  static String backupFileName(DateTime t) => ExportNaming.backupFileName(t);

  static const _format = backupFormat;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  final labs = LabRepository();
  final meds = MedicationRepository();
  final injections = InjectionRepository();
  final symptoms = SymptomRepository();
  final bathroom = BathroomRepository();
  final surveys = QualitySurveyRepository();
  final food = FoodRepository();
  final drugReviews = DrugReviewRepository();
  final exams = ExamRepository();
  final surgeries = SurgeryRepository();

  Future<void> savePassphrase(String pass) async {
    await _storage.write(key: _kPass, value: pass);
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_legacyPass);
  }

  Future<String?> loadPassphrase() async {
    final secure = await _storage.read(key: _kPass);
    if (secure != null && secure.isNotEmpty) return secure;
    // 迁移旧明文并删除
    final sp = await SharedPreferences.getInstance();
    final legacy = sp.getString(_legacyPass);
    if (legacy != null && legacy.isNotEmpty) {
      await _storage.write(key: _kPass, value: legacy);
      await sp.remove(_legacyPass);
      return legacy;
    }
    return null;
  }

  Future<Map<String, dynamic>> exportAll() async {
    final db = await _db;
    final skillCount = await LocalSkillStore.count();
    return {
      'format': _format,
      'schemaVersion': backupSchemaVersion,
      'appUserId': appUserId,
      'exportedAt': DateTime.now().toIso8601String(),
      'labs': await labs.listAll(),
      'medications': await meds.listAll(),
      'adverseEvents': await db.query('adverse_events'),
      'injections': await injections.listAll(),
      'medicationCheckins': await db.query('medication_checkins'),
      'symptoms': await symptoms.listAll(),
      'bathroom': await bathroom.listAll(),
      'surveys': await surveys.listAll(),
      'exams': await exams.listAll(),
      // V13-15：待核对队列的核对状态属于病历档案的一部分，
      // 删除云端原件不得连核对记录一起丢（PRD §2.1.6.4）。
      'parseReviewQueue': await db.query(ParseReviewQueueRepository.table),
      // V13-16：已处理 PDF 清单（§2.1.6.4：删原件不得删处理痕迹与去重键）。
      'processedPdfLog': await db.query(ProcessedPdfRepository.table),
      // V13-30：用药变更史（七类）与时间轴同源，导出时整表留档。
      'medicationChanges': await db.query(MedicationChangeRepository.table),
      // V13-37：待办中心（完成留痕属于病历档案，导出时整表留档）。
      'todos': await db.query(TodoRepository.table),
      'surgeries': await surgeries.listAll(),
      'foodLogs': await food.listAll(),
      'drugReviews': await drugReviews.listAll(),
      'localSkillCount': skillCount,
    };
  }

  Future<String> exportToFile() async {
    final data = await exportAll();
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/${backupFileName(DateTime.now())}');
    await file.writeAsString(jsonEncode(data), flush: true);
    return file.path;
  }

  /// 幂等导入：已存在的记录跳过，返回实际新增条数。
  Future<int> importFromJsonString(String raw) async {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final format = data['format'];
    if (format != _format && format != legacyBackupFormat) {
      throw Exception('unsupported backup format: $format');
    }
    final db = await _db;
    var restored = 0;

    await db.transaction((txn) async {
      // 1) 检验：labs + lab_items（父子表，先父后子）
      for (final lab in _rows(data['labs'])) {
        final id = _str(lab['id']) ?? const Uuid().v4();
        if (!await _exists(txn, 'labs', id)) {
          await txn.insert('labs', {
            'id': id,
            'date': _str(lab['date']) ?? _today(),
            'hospital': _str(lab['hospital']),
            'source': _str(lab['source']) ?? 'import',
            // V13-24：日期来源随备份往返；旧备份无该字段 → 空串（未记录）。
            'date_source': _str(lab['date_source'] ?? lab['dateSource']) ?? '',
            'created_at':
                _str(lab['created_at']) ?? DateTime.now().toIso8601String(),
          });
          restored++;
        }
        for (final it in _rows(lab['items'])) {
          final itemId = _str(it['id']) ?? const Uuid().v4();
          if (await _exists(txn, 'lab_items', itemId)) continue;
          await txn.insert('lab_items', {
            'id': itemId,
            'lab_id': id,
            'name_norm':
                _str(it['name_norm'] ?? it['nameNorm'] ?? it['name']) ?? '',
            'name_raw': _str(it['name_raw'] ?? it['nameRaw']) ??
                _str(it['name_norm'] ?? it['name']) ??
                '',
            // V13-10：带运算符/定性的行 value 为空，原文随备份往返。
            'value': it['value'],
            'unit': _str(it['unit']),
            'ref_min': it['ref_min'] ?? it['refMin'],
            'ref_max': it['ref_max'] ?? it['refMax'],
            'flag': _str(it['flag']),
            // V13-09：来源随备份往返，缺失时按 mapping 兜底。
            'ref_source':
                _str(it['ref_source'] ?? it['refSource']) ?? 'mapping',
            'ref_text': _str(it['ref_text'] ?? it['refText']),
            // V13-10：值语义三列；旧备份缺失时按「无数值」处理。
            'value_text': _str(it['value_text'] ?? it['valueText']),
            'value_operator':
                _str(it['value_operator'] ?? it['valueOperator']) ?? '',
            'value_qualitative':
                (it['value_qualitative'] ?? it['valueQualitative']) == true ||
                        (it['value_qualitative'] ?? it['valueQualitative']) == 1
                    ? 1
                    : 0,
          });
          restored++;
        }
      }
      // V13-08：备份只含长表，导入后按长表幂等重建宽表行（旧行缺列留空）。
      await LabWideWriter.rebuildAll(txn);

      // 2) 用药 + 副作用
      for (final m in _rows(data['medications'])) {
        final id = _str(m['id']) ?? const Uuid().v4();
        if (!await _exists(txn, 'medications', id)) {
          await txn.insert('medications', {
            'id': id,
            'drug_name': _str(m['drug_name'] ?? m['drugName']) ?? '',
            'brand_name': _str(m['brand_name'] ?? m['brandName']),
            'category': _str(m['category']),
            'dosage': _str(m['dosage']) ?? '',
            'frequency': _str(m['frequency']) ?? '',
            'route': _str(m['route']) ?? 'oral',
            'start_date': _str(m['start_date'] ?? m['startDate']) ?? _today(),
            'end_date': _str(m['end_date'] ?? m['endDate']),
            'status': _str(m['status']) ?? 'active',
            'reason': _str(m['reason']),
          });
          restored++;
        }
      }
      // R14-07：老库可能还没有推送状态列，按实际列决定是否写。
      final adverseColumns = {
        for (final c in await txn.rawQuery('PRAGMA table_info(adverse_events)'))
          '${c['name']}'
      };
      for (final e in _rows(data['adverseEvents'])) {
        final id = _str(e['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'adverse_events', id)) {
          continue;
        }
        final medId = _str(e['medication_id'] ?? e['medicationId']);
        if (medId == null || !await _exists(txn, 'medications', medId)) {
          continue;
        }
        await txn.insert('adverse_events', {
          'id': id,
          'medication_id': medId,
          'title': _str(e['title']) ?? '',
          'severity': _str(e['severity']) ?? 'mild',
          'occurred_at': _str(e['occurred_at'] ?? e['occurredAt']) ?? _today(),
          'notes': _str(e['notes']),
          // R14-07：保留推送状态，恢复备份后不会把已同步事件再推一次。
          if (adverseColumns.contains('server_id'))
            'server_id': _str(e['server_id'] ?? e['serverId']),
          if (adverseColumns.contains('synced_at'))
            'synced_at': _str(e['synced_at'] ?? e['syncedAt']),
        });
        restored++;
      }

      // 3) 注射
      for (final j in _rows(data['injections'])) {
        final id = _str(j['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'injections', id)) continue;
        await txn.insert('injections', {
          'id': id,
          'drug': _str(j['drug'] ?? j['drug_name']) ?? '',
          'planned_date':
              _str(j['planned_date'] ?? j['plannedDate']) ?? _today(),
          'actual_date': _str(j['actual_date'] ?? j['actualDate']),
          'phase': _str(j['phase']) ?? 'maintenance',
          'dose': _str(j['dose']) ?? '',
          'route': _str(j['route']) ?? 'sc',
          'week_number': j['week_number'] ?? j['weekNumber'] ?? 0,
          'notes': _str(j['notes']),
          // V13-20：预约/排期规则/偏差字段随备份往返（旧备份缺键按空处理）。
          'next_appointment':
              _str(j['next_appointment'] ?? j['nextAppointment']),
          'schedule_rule': _str(j['schedule_rule'] ?? j['scheduleRule']) ?? '',
          'deviation_days': j['deviation_days'] ?? j['deviationDays'],
          'deviation_reason':
              _str(j['deviation_reason'] ?? j['deviationReason']),
          'deviation_note': _str(j['deviation_note'] ?? j['deviationNote']),
          'reschedule_log': _str(j['reschedule_log'] ?? j['rescheduleLog']),
        });
        restored++;
      }

      // 4) 用药打卡（唯一键 medication_id+date+slot）
      for (final c in _rows(data['medicationCheckins'])) {
        final medId = _str(c['medication_id'] ?? c['medicationId']);
        final date = _str(c['date']);
        final slot = _str(c['slot']);
        if (medId == null || date == null || slot == null) continue;
        final dup = await txn.query(
          'medication_checkins',
          where: 'medication_id = ? AND date = ? AND slot = ?',
          whereArgs: [medId, date, slot],
          limit: 1,
        );
        if (dup.isNotEmpty) continue;
        await txn.insert('medication_checkins', {
          'id': _str(c['id']) ?? const Uuid().v4(),
          'medication_id': medId,
          'date': date,
          'slot': slot,
          'taken_at': _str(c['taken_at'] ?? c['takenAt']),
          'created_at':
              _str(c['created_at']) ?? DateTime.now().toIso8601String(),
        });
        restored++;
      }

      // 5) 症状日记（date UNIQUE）
      for (final s in _rows(data['symptoms'])) {
        final date = _str(s['date']);
        if (date == null) continue;
        final dup = await txn.query(
          'symptom_diaries',
          where: 'date = ?',
          whereArgs: [date],
          limit: 1,
        );
        if (dup.isNotEmpty) continue;
        await txn.insert('symptom_diaries', {
          'id': _str(s['id']) ?? const Uuid().v4(),
          'date': date,
          'pain_level': s['pain_level'] ?? s['painLevel'],
          'diarrhea_count': s['diarrhea_count'] ?? s['diarrheaCount'],
          'stool_type': s['stool_type'] ?? s['stoolType'],
          'bloody_stool': _str(s['bloody_stool'] ?? s['bloodyStool']),
          'bloating': s['bloating'],
          'fatigue': s['fatigue'],
          'data_flags': s['data_flags'] ?? 0,
          'nausea': _boolInt(s['nausea']),
          'overall_feeling': _str(s['overall_feeling'] ?? s['overallFeeling']),
          'urgency': _boolInt(s['urgency']),
          'mucus': _boolInt(s['mucus']),
          'bowel_count': s['bowel_count'] ?? s['bowelCount'],
          'oral_ulcer': _boolInt(s['oral_ulcer'] ?? s['oralUlcer']),
          'joint_pain': _boolInt(s['joint_pain'] ?? s['jointPain']),
          'joint_pain_site': _str(s['joint_pain_site'] ?? s['jointPainSite']),
          'custom_items': _str(s['custom_items'] ?? s['customItems']),
          'sleep_hours': s['sleep_hours'] ?? s['sleepHours'],
          'sleep_quality': s['sleep_quality'] ?? s['sleepQuality'],
          'sleep_insomnia': _boolInt(s['sleep_insomnia'] ?? s['sleepInsomnia']),
          'night_wakes': s['night_wakes'] ?? s['nightWakes'],
          'stress_level': s['stress_level'] ?? s['stressLevel'],
          'stress_source': _str(s['stress_source'] ?? s['stressSource']),
          // V13-19：体重 / 体温 / 急性加重 / 夜间症状（旧备份无这些键 → null，
          // 即「未记录」，不会被当成 0）。
          'weight_kg': s['weight_kg'] ?? s['weightKg'],
          'fever_c': s['fever_c'] ?? s['feverC'],
          'flare_flag': _boolInt(s['flare_flag'] ?? s['flareFlag']),
          'nocturnal_symptom': _boolInt(
            s['nocturnal_symptom'] ?? s['nocturnalSymptom'],
          ),
        });
        restored++;
      }

      // 6) 排便细表
      for (final b in _rows(data['bathroom'])) {
        final id = _str(b['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'bathroom_records', id)) continue;
        await txn.insert('bathroom_records', {
          'id': id,
          'date': _str(b['date']) ?? _today(),
          'time': _str(b['time']),
          'stool_type': b['stool_type'] ?? b['stoolType'],
          'urgency': b['urgency'],
          'blood': b['blood'],
          'mucus': b['mucus'],
          'source': _str(b['source']) ?? 'import',
          'daily_count': b['daily_count'] ?? b['dailyCount'],
          'diarrhea_count': b['diarrhea_count'] ?? b['diarrheaCount'],
          'notes': _str(b['notes']),
        });
        restored++;
      }

      // 7) 量表
      for (final q in _rows(data['surveys'])) {
        final id = _str(q['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'quality_surveys', id)) continue;
        await txn.insert('quality_surveys', {
          'id': id,
          'date': _str(q['date']) ?? _today(),
          'kind': _str(q['kind']) ?? 'IBDQ',
          'total': q['total'] ?? 0,
          'detail_json': _str(q['detail_json'] ?? q['detailJson']),
          'created_at':
              _str(q['created_at']) ?? DateTime.now().toIso8601String(),
        });
        restored++;
      }

      // 8) 检查 / 手术（A2-O-13：此前从未进入备份）
      for (final e in _rows(data['exams'])) {
        final id = _str(e['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'exams', id)) continue;
        await txn.insert('exams', {
          'id': id,
          'date': _str(e['date']) ?? _today(),
          'type': _str(e['type']) ?? '',
          'body_part': _str(e['body_part'] ?? e['bodyPart']),
          'findings': _str(e['findings']),
          'diagnosis': _str(e['diagnosis']),
          'score': _str(e['score']),
          // V13-12/V13-14：评分三拆与检查类型六值编码必须一起备份，
          // 否则恢复后评分分段与类型分组会退化成「分段缺失 / 其他」。
          'score_type': _str(e['score_type'] ?? e['scoreType']) ?? '',
          'score_value': e['score_value'] ?? e['scoreValue'],
          'score_raw': _str(e['score_raw'] ?? e['scoreRaw']),
          'score_table_version':
              _str(e['score_table_version'] ?? e['scoreTableVersion']),
          'type_code': _str(e['type_code'] ?? e['typeCode']) ??
              examTypeCodeFromText(_str(e['type']) ?? ''),
          'comparison': _str(e['comparison']),
          'created_at':
              _str(e['created_at']) ?? DateTime.now().toIso8601String(),
        });
        restored++;
      }
      for (final s in _rows(data['surgeries'])) {
        final id = _str(s['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'surgeries', id)) continue;
        await txn.insert('surgeries', {
          'id': id,
          'date': _str(s['date']) ?? _today(),
          'type': _str(s['type']),
          'body_part': _str(s['body_part'] ?? s['bodyPart']),
          'findings': _str(s['findings']),
          'procedure': _str(s['procedure']),
          'resected_length_cm':
              s['resected_length_cm'] ?? s['resectedLengthCm'],
          'anastomosis': _str(s['anastomosis']),
          'surgeon': _str(s['surgeon']),
          'notes': _str(s['notes']),
        });
        restored++;
      }

      // 8b) V13-15：解析待核对队列（同文件按 file_name 去重，失败次数取大值）
      for (final q in _rows(data['parseReviewQueue'])) {
        final fileName = _str(q['file_name'] ?? q['fileName']) ?? '';
        if (fileName.isEmpty) continue;
        final existing = await txn.query(
          ParseReviewQueueRepository.table,
          where: 'file_name = ?',
          whereArgs: [fileName],
          limit: 1,
        );
        final row = {
          'id': _str(q['id']) ?? const Uuid().v4(),
          'file_name': fileName,
          'pdf_path': _str(q['pdf_path'] ?? q['pdfPath']),
          'recognized_fields':
              _str(q['recognized_fields'] ?? q['recognizedFields']),
          'missing_fields': _str(q['missing_fields'] ?? q['missingFields']),
          'reason': _str(q['reason']),
          'added_at': _str(q['added_at'] ?? q['addedAt']) ??
              DateTime.now().toIso8601String(),
          'updated_at': _str(q['updated_at'] ?? q['updatedAt']) ??
              DateTime.now().toIso8601String(),
          'status': parseReviewStatusFromCode(
            _str(q['status'] ?? q['state']),
          ).code,
          'fail_count': (q['fail_count'] ?? q['failCount'] ?? 1) as int? ?? 1,
          'note': _str(q['note']),
        };
        if (existing.isEmpty) {
          await txn.insert(ParseReviewQueueRepository.table, row);
        } else {
          // 本机已有同文件：只补记更大的失败次数，不覆盖人工修正状态。
          final prev = (existing.first['fail_count'] as num?)?.toInt() ?? 1;
          final incoming = row['fail_count'] as int;
          if (incoming > prev) {
            await txn.update(
              ParseReviewQueueRepository.table,
              {'fail_count': incoming},
              where: 'id = ?',
              whereArgs: [existing.first['id']],
            );
          }
        }
        restored++;
      }

      // 8c) V13-16：已处理 PDF 清单（同去重键取处理时间更晚的一条）
      for (final p in _rows(data['processedPdfLog'])) {
        final key = _str(p['dedupe_key'] ?? p['dedupeKey']) ?? '';
        final fileName = _str(p['file_name'] ?? p['fileName']) ?? '';
        if (key.isEmpty || fileName.isEmpty) continue;
        final existing = await txn.query(
          ProcessedPdfRepository.table,
          where: 'dedupe_key = ?',
          whereArgs: [key],
          limit: 1,
        );
        final processedAt = _str(p['processed_at'] ?? p['processedAt']) ??
            DateTime.now().toIso8601String();
        final row = {
          'id': _str(p['id']) ?? const Uuid().v4(),
          'file_name': fileName,
          'file_size': (p['file_size'] ?? p['fileSize']) as int?,
          'report_date': _str(p['report_date'] ?? p['date']) ?? '',
          'kind': processedPdfKindFromCode(_str(p['kind'])).code,
          'dedupe_key': key,
          'processed_at': processedAt,
          'status': processedPdfStatusFromCode(_str(p['status'])).code,
          'result_json': _str(p['result_json'] ?? p['resultSummary']),
          'note': _str(p['note']),
        };
        if (existing.isEmpty) {
          await txn.insert(ProcessedPdfRepository.table, row);
        } else {
          // 本机已有同去重键：保留更早记录，只在备份里更新更晚时替换痕迹。
          final prevAt = _str(existing.first['processed_at']) ?? '';
          if (processedAt.compareTo(prevAt) > 0) {
            await txn.update(
              ProcessedPdfRepository.table,
              {
                'processed_at': processedAt,
                'status': row['status'],
                'result_json': row['result_json'],
                'note': row['note'],
              },
              where: 'id = ?',
              whereArgs: [existing.first['id']],
            );
          }
        }
        restored++;
      }
      // 8d) V13-30：用药变更史（按 id 去重；本机已有则不覆盖，避免回滚已有记录）
      for (final c in _rows(data['medicationChanges'])) {
        final id = _str(c['id']);
        if (id == null || await _exists(txn, 'medication_changes', id)) {
          continue;
        }
        await txn.insert('medication_changes', {
          'id': id,
          'change_date': _str(c['change_date'] ?? c['changeDate']) ?? '',
          'drug': _str(c['drug']) ?? '',
          'change_type': _str(c['change_type'] ?? c['changeType']) ?? '',
          'before_text': _str(c['before_text'] ?? c['beforeText']),
          'after_text': _str(c['after_text'] ?? c['afterText']),
          'reason': _str(c['reason']),
          'source': _str(c['source']),
          'medication_id': _str(c['medication_id'] ?? c['medicationId']),
          'note': _str(c['note']),
          'legacy_code': _str(c['legacy_code'] ?? c['legacyCode']),
          'created_at': _str(c['created_at'] ?? c['createdAt']) ??
              DateTime.now().toIso8601String(),
        });
        restored++;
      }
      // 8e) V13-37：待办中心（按去重键幂等；本机已有同键则不覆盖，保留完成状态）
      for (final t in _rows(data['todos'])) {
        final key = _str(t['dedupe_key'] ?? t['dedupeKey']);
        if (key == null || key.isEmpty) continue;
        final existing = await txn.query(
          TodoRepository.table,
          where: 'dedupe_key = ?',
          whereArgs: [key],
          limit: 1,
        );
        if (existing.isNotEmpty) continue;
        await txn.insert(TodoRepository.table, {
          'id': _str(t['id']) ?? const Uuid().v4(),
          'rule_code': _str(t['rule_code'] ?? t['ruleCode']) ?? '',
          'dedupe_key': key,
          'title': _str(t['title']) ?? '',
          'detail': _str(t['detail']),
          'evidence': _str(t['evidence']),
          'level': _str(t['level']) ?? 'info',
          'status': _str(t['status']) ?? 'pending',
          'note': _str(t['note']),
          'created_at': _str(t['created_at'] ?? t['createdAt']) ??
              DateTime.now().toIso8601String(),
          'completed_at': _str(t['completed_at'] ?? t['completedAt']),
        });
        restored++;
      }
      // 9) 饮食 / 药物评价
      for (final f in _rows(data['foodLogs'])) {
        final id = _str(f['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'food_logs', id)) continue;
        await txn.insert('food_logs', {
          'id': id,
          'date': _str(f['date']) ?? _today(),
          'meal': _str(f['meal']),
          'foods': _str(f['foods']) ?? '',
          'created_at': _str(f['created_at']),
          'calories': f['calories'],
          'protein_g': f['protein_g'] ?? f['proteinG'],
        });
        restored++;
      }
      for (final d in _rows(data['drugReviews'])) {
        final id = _str(d['id']) ?? const Uuid().v4();
        if (await _exists(txn, 'drug_reviews', id)) continue;
        await txn.insert('drug_reviews', {
          'id': id,
          'drug_name': _str(d['drug_name'] ?? d['drugName']) ?? '',
          'ibd_type': _str(d['ibd_type'] ?? d['ibdType']),
          'efficacy': d['efficacy'] ?? 0,
          'se_side_effect': d['se_side_effect'] ?? d['seSideEffect'] ?? 0,
          'side_effect_types':
              _str(d['side_effect_types'] ?? d['sideEffectTypes']),
          'still_using': _boolInt(d['still_using'] ?? d['stillUsing']),
          'comment': _str(d['comment']),
          'uploaded': d['uploaded'] ?? 0,
          'created_at': _str(d['created_at']),
        });
        restored++;
      }
    });
    return restored;
  }

  Future<Map<String, String>> encryptSnapshot(String passphrase) async {
    final data = await exportAll();
    return BackupCrypto.encryptJson(
      data,
      passphrase: passphrase,
      appUserId: appUserId,
    );
  }

  Future<int> restoreFromCloud({
    required String passphrase,
    required String cipher,
    required String nonce,
    required String mac,
    String? salt,

    /// 换机恢复：旧设备的 appUserId（历史无盐快照仍按它派生）
    String? sourceAppUserId,
  }) async {
    final data = await BackupCrypto.decryptJson(
      cipherB64: cipher,
      nonceB64: nonce,
      macB64: mac,
      passphrase: passphrase,
      appUserId: sourceAppUserId ?? appUserId,
      saltB64: salt,
    );
    return importFromJsonString(jsonEncode(data));
  }

  static List<Map<String, dynamic>> _rows(Object? raw) {
    if (raw is! List) return const [];
    return raw.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  static String? _str(Object? v) {
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  static int? _boolInt(Object? v) {
    if (v == null) return null;
    if (v is bool) return v ? 1 : 0;
    if (v is num) return v.toInt();
    return null;
  }

  static String _today() => DateTime.now().toIso8601String().substring(0, 10);

  static Future<bool> _exists(
    Transaction txn,
    String table,
    String id,
  ) async {
    final rows = await txn.query(
      table,
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }
}

/// 本地敏感文本字段加密（停药原因等）：返回 JSON 包 {cipher,nonce,mac}
Future<String> encryptSensitiveField(
  String plain,
  String passphrase,
  String appUserId,
) async {
  if (plain.isEmpty) return '';
  final box = await BackupCrypto.encryptJson(
    {'v': plain},
    passphrase: passphrase,
    appUserId: appUserId,
  );
  return jsonEncode(box);
}

Future<String> decryptSensitiveField(
  String packed,
  String passphrase,
  String appUserId,
) async {
  if (packed.isEmpty) return '';
  final map = jsonDecode(packed) as Map<String, dynamic>;
  final data = await BackupCrypto.decryptJson(
    cipherB64: map['cipher'] as String,
    nonceB64: map['nonce'] as String,
    macB64: map['mac'] as String,
    passphrase: passphrase,
    appUserId: appUserId,
    saltB64: map['salt'] as String?,
  );
  return data['v'] as String? ?? '';
}
