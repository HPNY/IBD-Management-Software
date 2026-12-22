import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../db/local_db.dart';
import '../lab/lab_record_key.dart';

/// V13-16：已处理 PDF 清单（PRD §2.1.6.2）。
///
/// 「用完即删」只删云端原件，**不删本表**——删掉原件之后仍能回答
/// 「这份报告处理过没有、解析出了什么」，这是 §2.1.6.4 的档案可追溯要求。
enum ProcessedPdfStatus {
  done('done', '已完成'),
  updated('updated', '已更新'),
  skippedDuplicate('skipped_duplicate', '重复跳过'),
  failed('failed', '解析失败'),
  pending('pending', '待处理');

  const ProcessedPdfStatus(this.code, this.label);

  final String code;
  final String label;

  /// 五个状态都可由解析链路构造出现，界面按这五个值做筛选。
  static const List<ProcessedPdfStatus> all = ProcessedPdfStatus.values;
}

ProcessedPdfStatus processedPdfStatusFromCode(String? code) {
  for (final s in ProcessedPdfStatus.values) {
    if (s.code == code) return s;
  }
  // 未知状态落「待处理」而不是静默丢弃，便于人工发现脏数据。
  return ProcessedPdfStatus.pending;
}

/// 报告大类：检验 / 检查。去重键规则按大类不同（§2.1.6.3）。
enum ProcessedPdfKind {
  lab('lab', '检验'),
  exam('exam', '检查');

  const ProcessedPdfKind(this.code, this.label);

  final String code;
  final String label;
}

ProcessedPdfKind processedPdfKindFromCode(String? code) {
  for (final k in ProcessedPdfKind.values) {
    if (k.code == code) return k;
  }
  return ProcessedPdfKind.lab;
}

/// 检验去重键：日期 + 项目（§2.1.6.3）。
///
/// 项目名排序去重，避免同一份报告因解析顺序不同算出两个键。
String buildLabDedupeKey(String date, Iterable<String> names) =>
    buildLabRecordKey(date: date, names: names);

/// 检查去重键：日期 + 类型（§2.1.6.3）。
String buildExamDedupeKey(String date, String type) =>
    buildExamRecordKey(date: date, type: type);

/// 已处理 PDF 清单的一条记录。
class ProcessedPdfEntry {
  const ProcessedPdfEntry({
    required this.id,
    required this.fileName,
    required this.fileSize,
    required this.reportDate,
    required this.kind,
    required this.dedupeKey,
    required this.processedAt,
    required this.status,
    required this.resultSummary,
    required this.note,
  });

  final String id;
  final String fileName;
  final int? fileSize;
  final String reportDate;
  final ProcessedPdfKind kind;
  final String dedupeKey;
  final DateTime processedAt;
  final ProcessedPdfStatus status;
  final String? resultSummary;
  final String? note;

  /// 解析结果的摘要（`[{name, value}]` JSON），原件删除后仍展示。
  List<Map<String, dynamic>> get resultItems {
    final raw = resultSummary;
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final e in decoded)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    } catch (_) {
      return const [];
    }
  }

  String get resultText {
    final items = resultItems;
    if (items.isEmpty) return '未记录解析结果';
    return items
        .map((e) =>
            '${e['name'] ?? e['nameNorm'] ?? '?'} ${e['value'] ?? ''}'.trim())
        .join('、');
  }

  String get fileSizeLabel {
    final size = fileSize;
    if (size == null || size <= 0) return '大小未记录';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / 1024 / 1024).toStringAsFixed(2)} MB';
  }

  static ProcessedPdfEntry fromRow(Map<String, dynamic> row) =>
      ProcessedPdfEntry(
        id: row['id'] as String,
        fileName: (row['file_name'] as String?) ?? '',
        fileSize: (row['file_size'] as num?)?.toInt(),
        reportDate: (row['report_date'] as String?) ?? '',
        kind: processedPdfKindFromCode(row['kind'] as String?),
        dedupeKey: (row['dedupe_key'] as String?) ?? '',
        processedAt:
            DateTime.tryParse((row['processed_at'] as String?) ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
        status: processedPdfStatusFromCode(row['status'] as String?),
        resultSummary: row['result_json'] as String?,
        note: row['note'] as String?,
      );
}

class ProcessedPdfAddResult {
  const ProcessedPdfAddResult({
    required this.entry,
    required this.created,
    required this.duplicate,
  });

  final ProcessedPdfEntry entry;

  /// true 表示这次是新报告，false 表示命中了已有去重键。
  final bool created;

  /// true 表示同名同大小，按 §2.1.6.3 判为重复（`skipped_duplicate`）。
  final bool duplicate;
}

class ProcessedPdfRepository {
  ProcessedPdfRepository({Database? database}) : _injected = database;

  final Database? _injected;

  static const String table = 'processed_pdf_log';

  Future<Database> get _db async {
    final injected = _injected;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 记一条已处理记录。
  ///
  /// 判定顺序（§2.1.6.3）：
  /// 1. 去重键不存在 → 新增，状态用 [baseStatus]；
  /// 2. 去重键存在且文件名、大小都一致 → 判重复，只更新处理时间，
  ///    状态落 `skipped_duplicate`，**不新增行**；
  /// 3. 去重键存在但文件名/大小变了 → 视为同名更新，状态落 `updated`。
  ///
  /// 解析失败（[baseStatus] 为 `failed`）永远记 `failed`，不因撞键被吞掉。
  Future<ProcessedPdfAddResult> add({
    required String fileName,
    required int? fileSize,
    required String date,
    required ProcessedPdfKind kind,
    required String dedupeKey,
    String? resultSummary,
    ProcessedPdfStatus baseStatus = ProcessedPdfStatus.done,
    String? note,
  }) async {
    final db = await _db;
    final now = DateTime.now().toIso8601String();
    final existing = await db.query(
      table,
      where: 'dedupe_key = ?',
      whereArgs: [dedupeKey],
      limit: 1,
    );
    if (existing.isEmpty) {
      final id = const Uuid().v4();
      await db.insert(table, {
        'id': id,
        'file_name': fileName,
        'file_size': fileSize,
        'report_date': date,
        'kind': kind.code,
        'dedupe_key': dedupeKey,
        'processed_at': now,
        'status': baseStatus.code,
        'result_json': resultSummary,
        'note': note,
      });
      final entry = await load(id);
      return ProcessedPdfAddResult(
        entry: entry!,
        created: true,
        duplicate: false,
      );
    }

    final row = existing.first;
    final id = row['id'] as String;
    final sameFile = row['file_name'] == fileName &&
        (row['file_size'] as num?)?.toInt() == fileSize;
    final status = baseStatus == ProcessedPdfStatus.failed
        ? ProcessedPdfStatus.failed
        : (sameFile
            ? ProcessedPdfStatus.skippedDuplicate
            : ProcessedPdfStatus.updated);
    await db.update(
      table,
      {
        'processed_at': now,
        'status': status.code,
        if (!sameFile) 'file_name': fileName,
        if (!sameFile) 'file_size': fileSize,
        if (resultSummary != null) 'result_json': resultSummary,
        if (note != null) 'note': note,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    final entry = await load(id);
    return ProcessedPdfAddResult(
      entry: entry!,
      created: false,
      duplicate: status == ProcessedPdfStatus.skippedDuplicate,
    );
  }

  Future<ProcessedPdfEntry?> load(String id) async {
    final db = await _db;
    final rows =
        await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return ProcessedPdfEntry.fromRow(rows.first);
  }

  /// 按处理日期倒序分页（§2.1.6.2 验收要求）。
  Future<List<ProcessedPdfEntry>> list({
    ProcessedPdfStatus? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status.code],
      orderBy: 'processed_at DESC, id DESC',
      limit: limit,
      offset: offset,
    );
    return [for (final r in rows) ProcessedPdfEntry.fromRow(r)];
  }

  Future<int> count({ProcessedPdfStatus? status}) async {
    final db = await _db;
    final rows = await db.rawQuery(
      status == null
          ? 'SELECT COUNT(*) AS n FROM $table'
          : 'SELECT COUNT(*) AS n FROM $table WHERE status = ?',
      status == null ? null : [status.code],
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  Future<void> markStatus(
    String id,
    ProcessedPdfStatus status, {
    String? note,
  }) async {
    final db = await _db;
    await db.update(
      table,
      {
        'status': status.code,
        if (note != null) 'note': note,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> remove(String id) async {
    final db = await _db;
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
  }
}
