import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import 'lab_dictionary.dart';
import 'lab_value.dart';

/// 宽表数值列前缀：`m_<METRIC_CODE>`，例如 `m_CRP`、`m_LDL_C`。
/// 用 code 而非中文规范名做列名，避免中文列名与改名后旧列残留。
const kLabWideValuePrefix = 'm_';

/// 指标 code → 宽表列名。非字母数字统一替换为下划线，大小写归一。
String labWideColumnName(String metricCode) {
  final cleaned =
      metricCode.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_').toUpperCase();
  return '$kLabWideValuePrefix$cleaned';
}

/// 一次宽表写入的结果（用于测试与证据核对）。
class LabWideWriteResult {
  const LabWideWriteResult({
    required this.metricCount,
    required this.skipped,
    required this.columnsAdded,
  });

  /// 进入宽表的指标条数。
  final int metricCount;

  /// 长表有、但字典未登记因而未进宽表的条数（如套餐附加项）。
  final int skipped;

  /// 本次新建的值列数（列只增不删，重复写入为 0）。
  final int columnsAdded;

  @override
  String toString() =>
      'LabWideWriteResult(metricCount: $metricCount, skipped: $skipped, columnsAdded: $columnsAdded)';
}

/// 检验宽表写入器。
///
/// 口径（PRD v1.3 §3.1 L587-596）：解析长表（`lab_items`）与存储宽表
/// （`lab_wide`）在同一事务内双写；列集合 = 核心 14 ∪ 历史出现过的可选指标，
/// 未测留空（NULL），列只增不删。
class LabWideWriter {
  LabWideWriter._();

  /// 已登记的指标列：metric_code → column_name。
  static Future<Map<String, String>> knownColumns(
    DatabaseExecutor db,
  ) async {
    final rows = await db.query('lab_metric_columns');
    return {
      for (final r in rows) '${r['metric_code']}': '${r['column_name']}',
    };
  }

  /// 确保该指标在宽表里有列；已存在返回 false。
  ///
  /// 列名与登记行的 metric_code 冲突时抛 [StateError]，不静默改列名
  /// （改列名会让历史宽表数据错位）。
  static Future<bool> ensureColumn(
    DatabaseExecutor db,
    LabMetricSpec spec,
  ) async {
    final column = labWideColumnName(spec.code);
    final existing = await db.query(
      'lab_metric_columns',
      where: 'metric_code = ?',
      whereArgs: [spec.code],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      if ('${existing.first['column_name']}' != column) {
        throw StateError(
          '指标 ${spec.code} 已登记为 ${existing.first['column_name']}，'
          '与当前规则 $column 冲突',
        );
      }
      return false;
    }

    final info = await db.rawQuery('PRAGMA table_info(lab_wide)');
    final taken = {for (final r in info) '${r['name']}': r};
    final clash = taken[column];
    if (clash != null) {
      throw StateError(
        '宽表已存在列 $column（非本次登记），拒绝覆盖',
      );
    }

    await db.execute('ALTER TABLE lab_wide ADD COLUMN $column REAL');
    await db.insert('lab_metric_columns', {
      'metric_code': spec.code,
      'column_name': column,
      'name': spec.name,
      'unit': spec.unit,
      'tier': spec.tier.name,
      'first_seen_at': DateTime.now().toIso8601String(),
    });
    return true;
  }

  /// 宽表当前值列名集合（不含主键/元数据列）。
  static Future<Set<String>> valueColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info(lab_wide)');
    return {
      for (final r in info)
        if ('${r['name']}'.startsWith(kLabWideValuePrefix)) '${r['name']}',
    };
  }

  /// 把一份报告的长表条目写成宽表一行（同事务调用）。
  ///
  /// 字典外的条目（如套餐附加项）只进长表，计入 [LabWideWriteResult.skipped]。
  /// 定性结果（value 为 null）在宽表落 NULL，原文仍保留在长表。
  static Future<LabWideWriteResult> writeRow(
    DatabaseExecutor db, {
    required String labId,
    required String date,
    required List<Map<String, dynamic>> items,
  }) async {
    var columnsAdded = 0;
    var skipped = 0;
    final values = <String, double>{};
    final overrides = <String, String>{};

    for (final it in items) {
      final nameNorm =
          '${it['nameNorm'] ?? it['name_norm'] ?? it['name'] ?? ''}'.trim();
      if (nameNorm.isEmpty) continue;
      // 先按规范名/编码精确命中，再走别名解析（多候选返回 null，只进长表）。
      final spec = labMetricByName(nameNorm) ?? resolveLabMetric(nameNorm);
      if (spec == null) {
        skipped++;
        continue;
      }
      if (await ensureColumn(db, spec)) columnsAdded++;
      // V13-10：只有纯数值进宽表。带运算符（`>1800`）或定性（`阴性`）
      // 的结果在宽表留空（NULL），原文仍完整保留在长表 value_text，
      // 避免下游把 `>1800` 当成 1800 参与统计。
      final lv = LabValue.ofRow(it);
      if (lv.canCompare) {
        values[labWideColumnName(spec.code)] = lv.value!;
      }
      final itemUnit = '${it['unit'] ?? ''}'.trim();
      if (itemUnit.isNotEmpty &&
          spec.unit.isNotEmpty &&
          itemUnit != spec.unit) {
        overrides[spec.code] = itemUnit;
      }
    }

    final row = <String, Object?>{
      'lab_id': labId,
      'date': date,
      'created_at': DateTime.now().toIso8601String(),
      'unit_overrides_json': overrides.isEmpty ? null : jsonEncode(overrides),
      ...values,
    };

    // 重解析同一份报告（同 labId）时整行替换，避免半更新。
    await db.delete('lab_wide', where: 'lab_id = ?', whereArgs: [labId]);
    await db.insert('lab_wide', row);

    return LabWideWriteResult(
      metricCount: values.length,
      skipped: skipped,
      columnsAdded: columnsAdded,
    );
  }

  /// 由长表重建/补齐所有宽表行（迁移、备份导入后调用）。
  /// 幂等：已有宽表行按长表重算。
  static Future<int> rebuildAll(DatabaseExecutor db) async {
    final labs = await db.query('labs');
    final items = await db.query('lab_items');
    var rebuilt = 0;
    for (final lab in labs) {
      final id = '${lab['id']}';
      final rows = items
          .where((i) => i['lab_id'] == id)
          .map((i) => Map<String, dynamic>.from(i))
          .toList();
      if (rows.isEmpty) continue;
      await writeRow(
        db,
        labId: id,
        date: '${lab['date']}',
        items: rows,
      );
      rebuilt++;
    }
    return rebuilt;
  }

  /// 读一份报告的宽表行（未测指标不在返回的 values 里）。
  static Future<Map<String, dynamic>> readRow(
    DatabaseExecutor db,
    String labId,
  ) async {
    final rows = await db.query(
      'lab_wide',
      where: 'lab_id = ?',
      whereArgs: [labId],
      limit: 1,
    );
    if (rows.isEmpty) return const {};
    final row = rows.first;
    final values = <String, double>{};
    final cols = await valueColumns(db);
    for (final col in cols) {
      final v = row[col];
      if (v is num) values[col] = v.toDouble();
    }
    return {
      'lab_id': row['lab_id'],
      'date': row['date'],
      'values': values,
      'unit_overrides_json': row['unit_overrides_json'],
    };
  }
}
