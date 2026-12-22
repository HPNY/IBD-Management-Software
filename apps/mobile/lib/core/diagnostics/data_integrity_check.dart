/// V13-41 / PRD §4.5：数据完整性自检（11 项）。
///
/// 口径（PRD §4.5）：设置页「数据体检」，按固定清单检查记录完整性，
/// 只提示问题、不自动修改数据；每项三态——通过 / 失败 / 无法判定。
/// 失败项带修复入口（`IntegrityFix`），由界面映射到具体页面。
/// 域层不依赖 Flutter，也不发起网络请求（无网可跑）。
library;

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../db/local_db.dart';
import '../medication/monitoring_frequency.dart';

/// 单项结论三态。
enum IntegrityStatus { pass, fail, unknown }

/// 三态中文标签（界面与导出共用）。
const Map<IntegrityStatus, String> kIntegrityStatusLabels = {
  IntegrityStatus.pass: '通过',
  IntegrityStatus.fail: '失败',
  IntegrityStatus.unknown: '无法判定',
};

/// 修复入口编码。`none` 表示失败时只提示，不跳转。
enum IntegrityFix {
  none(''),
  upgradeDb('upgrade'),
  ensureTables('tables'),
  reviewQueue('review'),
  processedPdf('processed'),
  injection('injection'),
  monitoring('monitoring'),
  medications('medications'),
  todos('todos'),
  timeline('timeline');

  const IntegrityFix(this.code);

  /// 稳定编码（测试与持久化用）。
  final String code;
}

/// 11 项自检的编号与标题（顺序即 PRD §4.5 表格顺序）。
const Map<String, String> kIntegrityCheckTitles = {
  'version': '版本与修订记录一致',
  'coreTables': '核心数据表存在',
  'moduleTables': '扩展模块存在',
  'reviewQueue': '待核对队列为空',
  'injectionDue': '下次注射日期是否已过',
  'monitoringDue': '监测项是否逾期',
  'backupScope': '备份/导出是否完整',
  'processedPdf': '已处理 PDF 清单已更新',
  'medicationHistory': '用药变更史与当前用药一致',
  'futureDates': '日期不在未来',
  'refSource': '参考范围来源已标注',
};

/// 核心数据表（PRD §4.5 第 2 项）。
const List<String> kCoreIntegrityTables = [
  'labs',
  'lab_items',
  'lab_wide',
  'symptom_diaries',
  'medications',
  'injections',
];

/// 扩展模块表（PRD §4.5 第 3 项；首次使用创建）。
const List<String> kModuleIntegrityTables = [
  'encounters',
  'immunizations',
  'nutrition_records',
  'psych_checks',
  'medication_changes',
  'monitoring_items',
  'parse_review_queue',
  'processed_pdf_log',
  'todos',
  'timeline_events',
];

/// 备份/导出清单（`BackupService.exportAll` 的键对应表）。
/// 导出的表必须都可查询，否则「导出什么能恢复什么」不成立。
const List<String> kBackupScopeTables = [
  'labs',
  'lab_items',
  'medications',
  'adverse_events',
  'injections',
  'medication_checkins',
  'symptom_diaries',
  'bathroom_records',
  'quality_surveys',
  'exams',
  'parse_review_queue',
  'processed_pdf_log',
  'medication_changes',
  'todos',
  'surgeries',
  'food_logs',
  'drug_reviews',
];

/// 单项结论。
class IntegrityCheck {
  const IntegrityCheck({
    required this.id,
    required this.title,
    required this.status,
    required this.detail,
    this.fix = IntegrityFix.none,
  });

  final String id;
  final String title;
  final IntegrityStatus status;
  final String detail;
  final IntegrityFix fix;

  bool get hasFix => fix != IntegrityFix.none;

  String get statusLabel => kIntegrityStatusLabels[status]!;
}

/// 一次自检的完整结果。
class DataIntegrityReport {
  DataIntegrityReport({required this.checks, required this.ranAt});

  final List<IntegrityCheck> checks;
  final DateTime ranAt;

  int get passedCount =>
      checks.where((c) => c.status == IntegrityStatus.pass).length;
  int get failedCount =>
      checks.where((c) => c.status == IntegrityStatus.fail).length;
  int get unknownCount =>
      checks.where((c) => c.status == IntegrityStatus.unknown).length;

  /// 没有失败也没有无法判定。
  bool get allPass => failedCount == 0 && unknownCount == 0;
}

/// 跑完整 11 项自检。
///
/// [database] 供测试注入；生产走 `LocalDb.instance.database`。
/// [now] 供测试固定「今天」，默认本机当前时间。
Future<DataIntegrityReport> runDataIntegrityChecks({
  Database? database,
  DateTime? now,
}) async {
  final injected = database;
  final db = injected ?? await LocalDb.instance.database;
  final today = _dayOf((now ?? DateTime.now()).toIso8601String())!;
  final tables = await _existingTables(db);

  final checks = <IntegrityCheck>[
    await _guard(
      'version',
      () async {
        final rows = await db.rawQuery('PRAGMA user_version');
        final current = (rows.first['user_version'] as num?)?.toInt() ?? 0;
        const expected = LocalDb.schemaVersion;
        if (current == expected) {
          return _ok('version', '库版本 $current，与本版本一致。');
        }
        return _bad(
          'version',
          current < expected
              ? '库版本 $current 低于期望 $expected，打开一次本版本会自动升级。'
              : '库版本 $current 高于期望 $expected，请确认是否降级安装。',
          fix: IntegrityFix.upgradeDb,
        );
      },
    ),
    await _guard('coreTables', () async {
      final missing =
          kCoreIntegrityTables.where((t) => !tables.contains(t)).toList();
      if (missing.isEmpty) {
        return _ok('coreTables', '核心表 ${kCoreIntegrityTables.length} 张均可读。');
      }
      return _bad('coreTables', '缺少核心表：${missing.join('、')}。');
    }),
    await _guard('moduleTables', () async {
      final missing =
          kModuleIntegrityTables.where((t) => !tables.contains(t)).toList();
      if (missing.isEmpty) {
        return _ok(
            'moduleTables', '扩展模块表 ${kModuleIntegrityTables.length} 张均已创建。');
      }
      return _bad('moduleTables', '待创建：${missing.join('、')}。',
          fix: IntegrityFix.ensureTables);
    }),
    await _guard('reviewQueue', () async {
      final pending =
          await _count(db, 'parse_review_queue', where: "status = 'pending'");
      if (pending == 0) {
        return _ok('reviewQueue', '没有待核对项。');
      }
      return _bad('reviewQueue', '待核对 $pending 条（解析失败或未解析出指标）。',
          fix: IntegrityFix.reviewQueue);
    }),
    await _guard('injectionDue', () async {
      final rows = await db.query(
        'injections',
        orderBy: 'planned_date DESC',
        limit: 1,
      );
      if (rows.isEmpty) {
        return const IntegrityCheck(
          id: 'injectionDue',
          title: '下次注射日期是否已过',
          status: IntegrityStatus.unknown,
          detail: '尚无注射记录，无法判定下次注射日期。',
        );
      }
      final row = rows.first;
      final next = _dayOf('${row['next_appointment'] ?? ''}') ??
          _dayOf('${row['planned_date'] ?? ''}');
      if (next == null) {
        return const IntegrityCheck(
          id: 'injectionDue',
          title: '下次注射日期是否已过',
          status: IntegrityStatus.unknown,
          detail: '最近一条注射记录缺下次日期，无法判定。',
        );
      }
      // 正数＝已过期天数，负数＝还剩天数。
      final days = _dayDiff(next, today);
      if (days > 0) {
        return _bad('injectionDue', '下次注射 $next 已过 $days 天（§2.11 注射逾期）。',
            fix: IntegrityFix.injection);
      }
      return _ok('injectionDue', '下次注射 $next（还有 ${-days} 天）。');
    }),
    await _guard('monitoringDue', () async {
      final rows = await db.query('monitoring_items');
      final overdue = <String>[];
      for (final row in rows) {
        final status = monitoringStatus(
          lastDate: '${row['last_date'] ?? ''}',
          frequencyCode: '${row['planned_frequency'] ?? ''}',
          now: DateTime.parse(today),
        );
        if (status.overdue) {
          overdue.add(
            '${row['drug']} · ${row['item']}（逾期 ${status.daysOverdue} 天）',
          );
        }
      }
      if (overdue.isEmpty) {
        return _ok('monitoringDue', '没有逾期监测项（按医嘱与每次注射核对不计逾期）。');
      }
      return _bad('monitoringDue',
          '逾期 ${overdue.length} 项：${overdue.take(3).join('；')}',
          fix: IntegrityFix.monitoring);
    }),
    await _guard('backupScope', () async {
      final missing =
          kBackupScopeTables.where((t) => !tables.contains(t)).toList();
      if (missing.isEmpty) {
        return _ok(
            'backupScope', '导出 ${kBackupScopeTables.length} 张表，与可恢复范围一致。');
      }
      return _bad('backupScope', '导出范围缺表：${missing.join('、')}——这些表的数据导出后无法恢复。',
          fix: IntegrityFix.timeline);
    }),
    await _guard('processedPdf', () async {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM labs WHERE source <> \'manual\' '
        'AND NOT EXISTS (SELECT 1 FROM processed_pdf_log '
        "WHERE kind = 'lab' AND report_date = labs.date)",
      );
      final missing = (rows.first['c'] as num?)?.toInt() ?? 0;
      if (missing == 0) {
        return _ok('processedPdf', '解析来源的检验都有已处理记录。');
      }
      return _bad(
        'processedPdf',
        '有 $missing 条解析来源的检验在「已处理 PDF 清单」中无对应记录。',
        fix: IntegrityFix.processedPdf,
      );
    }),
    await _guard('medicationHistory', () async {
      final active = await db.query(
        'medications',
        columns: ['drug_name'],
        where: "status = 'active'",
      );
      final stopped = await db.rawQuery(
        'SELECT DISTINCT drug FROM medication_changes '
        "WHERE change_type = 'stop'",
      );
      final stoppedDrugs = stopped.map((r) => '${r['drug']}').toSet();
      final conflicts = active
          .map((r) => '${r['drug_name']}')
          .where((drug) => stoppedDrugs.contains(drug))
          .toList();
      if (conflicts.isEmpty) {
        return _ok('medicationHistory', '当前用药与变更史无「已停但仍在用」冲突。');
      }
      return _bad(
        'medicationHistory',
        '以下药物变更史已停止但当前用药仍为在用：${conflicts.join('、')}。',
        fix: IntegrityFix.medications,
      );
    }),
    await _guard('futureDates', () async {
      final parts = <String>[];
      var total = 0;
      Future<void> add(String label, String sql) async {
        final rows = await db.rawQuery(sql, [today]);
        final n = (rows.first['c'] as num?)?.toInt() ?? 0;
        if (n > 0) {
          total += n;
          parts.add('$label $n 条');
        }
      }

      await add('检验', 'SELECT COUNT(*) AS c FROM labs WHERE date > ?');
      await add('检查', 'SELECT COUNT(*) AS c FROM exams WHERE date > ?');
      await add(
          '症状日记', 'SELECT COUNT(*) AS c FROM symptom_diaries WHERE date > ?');
      await add(
          '就诊', 'SELECT COUNT(*) AS c FROM encounters WHERE visit_date > ?');
      await add(
        '注射',
        'SELECT COUNT(*) AS c FROM injections '
            'WHERE actual_date IS NOT NULL AND substr(actual_date, 1, 10) > ?',
      );
      if (total == 0) {
        return _ok('futureDates', '检验/检查/症状/就诊/注射日期均不晚于今天。');
      }
      return _bad('futureDates', '未来日期共 $total 条（${parts.join('、')}），应进待核对。',
          fix: IntegrityFix.reviewQueue);
    }),
    await _guard('refSource', () async {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM lab_items '
        "WHERE ref_source IS NULL OR TRIM(ref_source) = '' "
        "OR ref_source NOT IN ('pdf', 'mapping')",
      );
      final missing = (rows.first['c'] as num?)?.toInt() ?? 0;
      if (missing == 0) {
        return _ok('refSource', '每个指标的参考范围来源均已标注。');
      }
      return _bad('refSource', '有 $missing 个指标缺参考范围来源标注。',
          fix: IntegrityFix.reviewQueue);
    }),
  ];

  return DataIntegrityReport(
    checks: checks,
    ranAt: now ?? DateTime.now(),
  );
}

IntegrityCheck _ok(String id, String detail) => IntegrityCheck(
      id: id,
      title: kIntegrityCheckTitles[id]!,
      status: IntegrityStatus.pass,
      detail: detail,
    );

IntegrityCheck _bad(
  String id,
  String detail, {
  IntegrityFix fix = IntegrityFix.none,
}) =>
    IntegrityCheck(
      id: id,
      title: kIntegrityCheckTitles[id]!,
      status: IntegrityStatus.fail,
      detail: detail,
      fix: fix,
    );

Future<IntegrityCheck> _guard(
  String id,
  Future<IntegrityCheck> Function() body,
) async {
  try {
    return await body();
  } catch (error) {
    final text = '$error';
    return IntegrityCheck(
      id: id,
      title: kIntegrityCheckTitles[id]!,
      status: IntegrityStatus.unknown,
      detail: '查询失败：${text.length > 120 ? text.substring(0, 120) : text}',
    );
  }
}

Future<Set<String>> _existingTables(DatabaseExecutor db) async {
  final rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table'",
  );
  return rows.map((r) => '${r['name']}').toSet();
}

Future<int> _count(
  DatabaseExecutor db,
  String table, {
  String? where,
  List<Object?>? whereArgs,
}) async {
  final rows = await db.query(
    table,
    columns: ['COUNT(*) AS c'],
    where: where,
    whereArgs: whereArgs,
  );
  return (rows.first['c'] as num?)?.toInt() ?? 0;
}

/// 取 `YYYY-MM-DD`；空串、空值或格式不符返回 null（不猜日期）。
String? _dayOf(String raw) {
  final text = raw.trim();
  if (text.length < 10) return null;
  final day = text.substring(0, 10);
  final parsed = DateTime.tryParse(day);
  return parsed == null ? null : day;
}

/// `target - base` 的天数（target 晚于 base 为正）。
int _dayDiff(String base, String target) {
  final a = DateTime.parse(base);
  final b = DateTime.parse(target);
  return b.difference(a).inDays;
}
