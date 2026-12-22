import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../db/local_db.dart';

/// V13-15：解析待核对队列（PRD §2.1.6.1）。
///
/// 判定规则（与 PRD 一致）：**检验**——「日期 + 至少一个核心或可选指标」即可
/// 写入；一个指标都没解析出、或解析过程抛错，才进队列。进队列的记录**不静默**
/// 丢弃：保留文件名、已识别/缺失字段、失败原因，人工补齐后状态转
/// `manual_fixed` 并移出待核对。
///
/// 同一文件重复失败**合并计数**（`fail_count` 累加、不新增行），
/// 这样「同一份报告反复解析失败」不会把队列刷成一堆重复项。
enum ParseReviewStatus {
  pending('pending', '待核对'),
  manualFixed('manual_fixed', '已人工修正');

  const ParseReviewStatus(this.code, this.label);

  /// 落库编码。
  final String code;

  /// 中文展示名。
  final String label;
}

/// 状态编码 → 枚举；未知编码按 `pending` 处理（老数据/脏数据不丢）。
ParseReviewStatus parseReviewStatusFromCode(String? code) {
  final c = (code ?? '').trim();
  for (final s in ParseReviewStatus.values) {
    if (s.code == c) return s;
  }
  return ParseReviewStatus.pending;
}

/// 解析结果 → 是否需要进待核对队列。
///
/// 纯函数，便于单测「构造解析失败 → 队列 +1」的判定口径：
/// - 抛错（[error] 非空）→ 进队列，缺失「解析结果」；
/// - 成功但一项都没解析出 → 进队列，缺失「全部指标」；
/// - 解析出至少一项 → 不进队列（能否写入由录入页的确认与保存决定）。
class ParseReviewDecision {
  const ParseReviewDecision(
      {required this.missingFields, required this.reason});

  final List<String> missingFields;
  final String reason;
}

ParseReviewDecision? decideParseReview({
  required List<Map<String, dynamic>> items,
  Object? error,
}) {
  if (error != null) {
    return ParseReviewDecision(
      missingFields: const ['解析结果'],
      reason: '解析失败：$error',
    );
  }
  if (items.isEmpty) {
    return const ParseReviewDecision(
      missingFields: ['全部指标'],
      reason: '未解析出任何检验指标',
    );
  }
  return null;
}

/// V13-24：把「四层日期提取都没命中」并入同一条判定。
///
/// 日期取不到不等于解析失败，但报告挂到错误日期上比缺失更糟，所以：
/// - 只缺日期 → 队列记「缺失 日期」，原因写明四层都没命中；
/// - 既没解析出指标又缺日期 → 两项一起记，避免只修一半又反复失败。
ParseReviewDecision? decideParseReviewWithDate({
  required List<Map<String, dynamic>> items,
  Object? error,
  bool dateMissing = false,
}) {
  final base = decideParseReview(items: items, error: error);
  if (!dateMissing) return base;
  if (base == null) {
    return const ParseReviewDecision(
      missingFields: ['日期'],
      reason: '四层日期提取（样本号/采集日期/报告时间/文件名）均未命中',
    );
  }
  if (base.missingFields.contains('日期')) return base;
  return ParseReviewDecision(
    missingFields: [...base.missingFields, '日期'],
    reason: base.reason,
  );
}

/// 队列条目（与 `parse_review_queue` 一行一一对应）。
class ParseReviewEntry {
  const ParseReviewEntry({
    required this.id,
    required this.fileName,
    this.pdfPath,
    this.recognizedFields = const [],
    this.missingFields = const [],
    this.reason,
    required this.addedAt,
    required this.updatedAt,
    required this.status,
    this.failCount = 1,
    this.note,
  });

  final String id;
  final String fileName;
  final String? pdfPath;
  final List<String> recognizedFields;
  final List<String> missingFields;
  final String? reason;
  final DateTime addedAt;
  final DateTime updatedAt;
  final ParseReviewStatus status;

  /// 同一文件失败次数（重复失败合并计数）。
  final int failCount;
  final String? note;

  bool get isPending => status == ParseReviewStatus.pending;

  /// 缺失字段展示文案（空表示「未记录」，不猜）。
  String get missingLabel =>
      missingFields.isEmpty ? '未记录' : missingFields.join('、');

  /// 已识别字段展示文案。
  String get recognizedLabel =>
      recognizedFields.isEmpty ? '未记录' : recognizedFields.join('、');

  ParseReviewEntry copyWith({
    ParseReviewStatus? status,
    int? failCount,
    String? note,
    String? reason,
    List<String>? missingFields,
    DateTime? updatedAt,
  }) =>
      ParseReviewEntry(
        id: id,
        fileName: fileName,
        pdfPath: pdfPath,
        recognizedFields: recognizedFields,
        missingFields: missingFields ?? this.missingFields,
        reason: reason ?? this.reason,
        addedAt: addedAt,
        updatedAt: updatedAt ?? this.updatedAt,
        status: status ?? this.status,
        failCount: failCount ?? this.failCount,
        note: note ?? this.note,
      );

  static ParseReviewEntry fromRow(Map<String, dynamic> row) {
    final added = DateTime.tryParse('${row['added_at']}') ?? DateTime.now();
    final updated = DateTime.tryParse('${row['updated_at']}') ?? added;
    return ParseReviewEntry(
      id: '${row['id']}',
      fileName: '${row['file_name'] ?? ''}',
      pdfPath: row['pdf_path'] as String?,
      recognizedFields: _decodeList(row['recognized_fields']),
      missingFields: _decodeList(row['missing_fields']),
      reason: row['reason'] as String?,
      addedAt: added,
      updatedAt: updated,
      status: parseReviewStatusFromCode(row['status'] as String?),
      failCount: (row['fail_count'] as num?)?.toInt() ?? 1,
      note: row['note'] as String?,
    );
  }
}

List<String> _decodeList(Object? raw) {
  if (raw == null) return const [];
  if (raw is List) {
    return raw.map((e) => '$e').where((e) => e.isNotEmpty).toList();
  }
  final text = '$raw'.trim();
  if (text.isEmpty) return const [];
  try {
    final decoded = jsonDecode(text);
    if (decoded is List) {
      return decoded.map((e) => '$e').where((e) => e.isNotEmpty).toList();
    }
  } catch (_) {
    // 非 JSON 的老数据：按「、」拆分，避免整条记录读不出来。
    return text
        .split('、')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return const [];
}

String _encodeList(List<String> values) =>
    values.isEmpty ? '' : jsonEncode(values);

/// 一次入队结果：[created] 为 false 表示同文件已存在、只做合并计数。
class ParseReviewAddResult {
  const ParseReviewAddResult({required this.entry, required this.created});

  final ParseReviewEntry entry;
  final bool created;
}

/// 待核对队列仓库（本机 SQLCipher 库，`parse_review_queue`）。
class ParseReviewQueueRepository {
  ParseReviewQueueRepository({Database? database}) : _injected = database;

  final Database? _injected;

  static const table = 'parse_review_queue';

  Future<Database> get _db async {
    final injected = _injected;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 入队。
  ///
  /// 同 `file_name` 已存在时：`fail_count + 1`、更新时间、刷新缺失字段与原因，
  /// 并把状态拉回 `pending`（再次失败说明还没修好）；**不新增行**。
  Future<ParseReviewAddResult> add({
    required String fileName,
    String? pdfPath,
    List<String> recognizedFields = const [],
    List<String> missingFields = const [],
    String? reason,
  }) async {
    final db = await _db;
    final now = DateTime.now().toIso8601String();
    final existing = await db.query(
      table,
      where: 'file_name = ?',
      whereArgs: [fileName],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final row = existing.first;
      final prevCount = (row['fail_count'] as num?)?.toInt() ?? 1;
      await db.update(
        table,
        {
          'fail_count': prevCount + 1,
          'updated_at': now,
          'status': ParseReviewStatus.pending.code,
          'missing_fields': _encodeList(missingFields),
          'reason': reason,
          'pdf_path': pdfPath ?? row['pdf_path'],
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      final updated = await db.query(
        table,
        where: 'id = ?',
        whereArgs: [row['id']],
        limit: 1,
      );
      return ParseReviewAddResult(
        entry: ParseReviewEntry.fromRow(updated.first),
        created: false,
      );
    }
    final id = const Uuid().v4();
    await db.insert(table, {
      'id': id,
      'file_name': fileName,
      'pdf_path': pdfPath,
      'recognized_fields': _encodeList(recognizedFields),
      'missing_fields': _encodeList(missingFields),
      'reason': reason,
      'added_at': now,
      'updated_at': now,
      'status': ParseReviewStatus.pending.code,
      'fail_count': 1,
    });
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return ParseReviewAddResult(
      entry: ParseReviewEntry.fromRow(rows.first),
      created: true,
    );
  }

  /// 列表（默认按加入时间倒序；[status] 为空表示全部）。
  Future<List<ParseReviewEntry>> list({ParseReviewStatus? status}) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [status.code],
      orderBy: 'added_at DESC',
    );
    return rows.map(ParseReviewEntry.fromRow).toList();
  }

  /// 待核对条数（首页/设置页角标用）。
  Future<int> countPending() async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $table WHERE status = ?',
      [ParseReviewStatus.pending.code],
    );
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  /// 人工补齐完成：状态转 `manual_fixed`，移出待核对。
  Future<void> markManualFixed(String id, {String? note}) async {
    final db = await _db;
    await db.update(
      table,
      {
        'status': ParseReviewStatus.manualFixed.code,
        'updated_at': DateTime.now().toIso8601String(),
        'note': note,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 重新打开（人工修正后发现还缺内容）。
  Future<void> reopen(String id) async {
    final db = await _db;
    await db.update(
      table,
      {
        'status': ParseReviewStatus.pending.code,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 删除记录（用户确认丢弃该文件的核对任务）。
  Future<void> remove(String id) async {
    final db = await _db;
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
  }
}
