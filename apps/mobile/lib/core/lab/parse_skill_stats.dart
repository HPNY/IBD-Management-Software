import 'package:sqflite_sqlcipher/sqflite.dart';

/// V13-11：解析准确率口径与聚合。
///
/// 口径（PRD §2.1.1）：
/// - 样本单位 = 一条「解析来源（skill/ai）且经用户确认保存」的检验项；
/// - 分子 = 保存时**未被人工改动**的项（值原文未变）；
/// - 分母 = 同批次解析项总数（人工新增/手填项不计入）；
/// - 样本不足 [kParseAccuracyMinSamples] 条时只显示「样本不足（n/5）」，
///   不显示 0%，避免把「还没测过」误读成「准确率为 0」。
const int kParseAccuracyMinSamples = 5;

/// 一次准确率计算的结果（不可变）。
class ParseAccuracy {
  const ParseAccuracy({required this.totalItems, required this.untouchedItems});

  final int totalItems;
  final int untouchedItems;

  static const none = ParseAccuracy(totalItems: 0, untouchedItems: 0);

  /// 无样本时为 null（调用方必须显示「暂无」，不得显示 0%）。
  double? get value => totalItems <= 0 ? null : untouchedItems / totalItems;

  bool get hasEnoughSamples => totalItems >= kParseAccuracyMinSamples;

  /// 展示文案：无样本「暂无」→ 样本不足「样本不足（n/5）」→ 「96%（n 项样本）」。
  String get label {
    if (totalItems <= 0) return '暂无';
    final pct = ((value ?? 0) * 100).round();
    if (!hasEnoughSamples) {
      return '样本不足（$totalItems/$kParseAccuracyMinSamples）';
    }
    return '$pct%（$totalItems 项样本）';
  }
}

/// `parse_skill_stats` 一行。
class ParseSkillStatsRow {
  const ParseSkillStatsRow({
    required this.hospital,
    required this.reportType,
    required this.engine,
    required this.totalItems,
    required this.untouchedItems,
    required this.lastAt,
  });

  final String hospital;
  final String reportType;
  final String engine;
  final int totalItems;
  final int untouchedItems;
  final String lastAt;

  ParseAccuracy get accuracy =>
      ParseAccuracy(totalItems: totalItems, untouchedItems: untouchedItems);
}

/// 解析准确率聚合读写（医院 × 报告类型 × 引擎）。
class ParseSkillStatsStore {
  ParseSkillStatsStore._();

  static const table = 'parse_skill_stats';

  /// 引擎归一：空值统一记 `unknown`，不参与 skill/ai 口径。
  static String engineKey(String? engine) {
    final e = (engine ?? '').trim();
    return e.isEmpty ? 'unknown' : e;
  }

  /// 累加一次保存的样本（同键覆盖更新，重复保存幂等）。
  static Future<void> record(
    DatabaseExecutor db, {
    required String hospital,
    required String reportType,
    required String engine,
    required int totalItems,
    required int untouchedItems,
  }) async {
    if (totalItems <= 0) return;
    final key = engineKey(engine);
    final existing = await db.query(
      table,
      where: 'hospital = ? AND report_type = ? AND engine = ?',
      whereArgs: [hospital, reportType, key],
      limit: 1,
    );
    final now = DateTime.now().toIso8601String();
    if (existing.isEmpty) {
      await db.insert(table, {
        'hospital': hospital,
        'report_type': reportType,
        'engine': key,
        'total_items': totalItems,
        'untouched_items': untouchedItems,
        'last_at': now,
      });
      return;
    }
    final prevTotal = (existing.first['total_items'] as num?)?.toInt() ?? 0;
    final prevUntouched =
        (existing.first['untouched_items'] as num?)?.toInt() ?? 0;
    await db.update(
      table,
      {
        'total_items': prevTotal + totalItems,
        'untouched_items': prevUntouched + untouchedItems,
        'last_at': now,
      },
      where: 'id = ?',
      whereArgs: [existing.first['id']],
    );
  }

  /// 读取指定键的累计值；无记录返回 null（界面显示「暂无」）。
  static Future<ParseSkillStatsRow?> load(
    DatabaseExecutor db, {
    required String hospital,
    required String reportType,
    required String engine,
  }) async {
    final rows = await db.query(
      table,
      where: 'hospital = ? AND report_type = ? AND engine = ?',
      whereArgs: [hospital, reportType, engineKey(engine)],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _fromRow(rows.first);
  }

  /// 列出全部累计值（按最近使用时间倒序），供设置页/质量面板展示。
  static Future<List<ParseSkillStatsRow>> list(
    DatabaseExecutor db, {
    String? hospital,
    String? reportType,
  }) async {
    final where = <String>[];
    final args = <Object>[];
    if (hospital != null && hospital.trim().isNotEmpty) {
      where.add('hospital = ?');
      args.add(hospital.trim());
    }
    if (reportType != null && reportType.trim().isNotEmpty) {
      where.add('report_type = ?');
      args.add(reportType.trim());
    }
    final rows = await db.query(
      table,
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'last_at DESC',
    );
    return rows.map(_fromRow).toList();
  }

  static ParseSkillStatsRow _fromRow(Map<String, Object?> row) =>
      ParseSkillStatsRow(
        hospital: '${row['hospital'] ?? ''}',
        reportType: '${row['report_type'] ?? ''}',
        engine: '${row['engine'] ?? 'unknown'}',
        totalItems: (row['total_items'] as num?)?.toInt() ?? 0,
        untouchedItems: (row['untouched_items'] as num?)?.toInt() ?? 0,
        lastAt: '${row['last_at'] ?? ''}',
      );
}
