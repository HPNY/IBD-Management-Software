import 'lab_date.dart';

/// U14：已入库检验日期清洗的判定类别。
///
/// 口径与录入/解析新写入时一致，复用 [normalizeLabDate]：
/// - [canonical]：原值已经是规范 `YYYY-MM-DD`，无需改动；
/// - [normalize]：可解析但原值不是规范形式（如 `2024/3/5`、` 2024-03-05 `），
///   清洗时改写为规范值；
/// - [unparseable]：无法解析（空串、乱串、不存在的日期等），**绝不猜测、不自动改写**，
///   每次运行都原样保留并列入清单，交由人工用编辑功能核对。
enum LabDateCleanupKind { canonical, normalize, unparseable }

/// 单条检验记录的日期清洗判定（纯数据，不依赖数据库）。
class LabDateCleanupEntry {
  const LabDateCleanupEntry({
    required this.labId,
    required this.rawDate,
    required this.kind,
    this.normalizedDate,
  });

  /// `labs.id`，用于定位记录。
  final String labId;

  /// `labs.date` 的原始存储值（NULL 归一为空串展示）。
  final String rawDate;

  final LabDateCleanupKind kind;

  /// 规范 `YYYY-MM-DD`；[LabDateCleanupKind.unparseable] 时为 null。
  final String? normalizedDate;

  bool get willChange => kind == LabDateCleanupKind.normalize;
}

/// 一次清洗的纯计划：由 [planLabDateCleanup] 从 `labs` 行计算，不改任何数据。
class LabDateCleanupPlan {
  const LabDateCleanupPlan({required this.entries});

  /// 与输入行同序（仓储层按 id 排序读取，保证清单稳定）。
  final List<LabDateCleanupEntry> entries;

  int get total => entries.length;
  int get canonicalCount =>
      entries.where((e) => e.kind == LabDateCleanupKind.canonical).length;
  int get normalizeCount =>
      entries.where((e) => e.kind == LabDateCleanupKind.normalize).length;
  int get unparseableCount =>
      entries.where((e) => e.kind == LabDateCleanupKind.unparseable).length;

  /// 可解析但非规范、将被（或 dry-run 时将被）改写的记录。
  List<LabDateCleanupEntry> get changes => List.unmodifiable(
        entries.where((e) => e.kind == LabDateCleanupKind.normalize),
      );

  /// 无法解析、保持原样的记录。
  List<LabDateCleanupEntry> get unparseable => List.unmodifiable(
        entries.where((e) => e.kind == LabDateCleanupKind.unparseable),
      );

  bool get hasNormalizableChanges => normalizeCount > 0;
}

/// U14：根据 `labs` 行（至少含 `id`、`date`）生成清洗计划。
///
/// 纯函数、幂等：同一批行重复计算结果一致；对规范日期不产生改动；
/// 无法解析的行只登记不改写。
LabDateCleanupPlan planLabDateCleanup(
  Iterable<Map<String, dynamic>> labRows,
) {
  final entries = <LabDateCleanupEntry>[];
  for (final row in labRows) {
    final id = '${row['id'] ?? ''}';
    final raw = row['date'] == null ? '' : '${row['date']}';
    final normalized = normalizeLabDate(raw);
    final kind = normalized == null
        ? LabDateCleanupKind.unparseable
        : (normalized == raw
            ? LabDateCleanupKind.canonical
            : LabDateCleanupKind.normalize);
    entries.add(LabDateCleanupEntry(
      labId: id,
      rawDate: raw,
      kind: kind,
      normalizedDate: normalized,
    ));
  }
  return LabDateCleanupPlan(entries: List.unmodifiable(entries));
}

/// U14：一次清洗运行的计数报告（dry-run 与 apply 共用结构）。
class LabDateCleanupReport {
  const LabDateCleanupReport({
    required this.applied,
    required this.total,
    required this.canonicalBefore,
    required this.normalizableBefore,
    required this.unparseableBefore,
    required this.updatedLabs,
    required this.labWideRowsUpdated,
    required this.timelineRowsUpdated,
    required this.canonicalAfter,
    required this.normalizableAfter,
    required this.unparseableAfter,
    required this.normalizedEntries,
    required this.unparseableEntries,
  });

  /// false = dry-run（只读预演）；true = 已尝试写入（单事务）。
  final bool applied;

  /// `labs` 总行数。
  final int total;

  /// 清洗前：已是规范 `YYYY-MM-DD` 的行数。
  final int canonicalBefore;

  /// 清洗前：可解析但非规范（计划/实际改写）的行数。
  final int normalizableBefore;

  /// 清洗前：无法解析（保持原样）的行数。
  final int unparseableBefore;

  /// 本次实际更新的 `labs` 行数；dry-run 恒为 0。
  final int updatedLabs;

  /// 本次实际同步 `lab_wide.date` 的行数；dry-run 恒为 0。
  final int labWideRowsUpdated;

  /// 本次实际同步 `timeline_events.at`（仅 type='lab' 且 ref_id='lab:<id>'）的行数。
  final int timelineRowsUpdated;

  /// 清洗后（apply 时重新读库统计；dry-run 等于清洗前）。
  final int canonicalAfter;
  final int normalizableAfter;
  final int unparseableAfter;

  /// 计划/实际归一清单（labId、原值、规范值），可用于回滚对照。
  final List<LabDateCleanupEntry> normalizedEntries;

  /// 无法解析清单（labId、原值），始终保留不改。
  final List<LabDateCleanupEntry> unparseableEntries;

  bool get isDryRun => !applied;

  /// 是否仍有可自动归一的记录（apply 后应为 false，用于判断幂等）。
  bool get hasRemainingNormalizable => normalizableAfter > 0;

  /// 人类可读的中文报告：计数 + 逐条清单（dry-run 先审阅，再决定是否 apply）。
  String toReportText() {
    final lines = <String>[
      applied ? '[检验日期清洗] 执行结果（apply=true）' : '[检验日期清洗] 预演（dry-run，未修改任何数据）',
      '检验记录总数：$total',
      '清洗前：规范 $canonicalBefore / 可归一 $normalizableBefore / 无法解析 $unparseableBefore',
      '本次实际更新：检验 $updatedLabs 条，宽表 $labWideRowsUpdated 条，时间轴 $timelineRowsUpdated 条',
      '清洗后：规范 $canonicalAfter / 可归一 $normalizableAfter / 无法解析 $unparseableAfter',
      if (normalizedEntries.isNotEmpty)
        applied ? '已归一清单（labId: 原值 → 规范值）：' : '待归一清单（labId: 原值 → 规范值）：',
      for (final e in normalizedEntries)
        '  - ${e.labId}: "${e.rawDate}" → "${e.normalizedDate}"',
      if (unparseableEntries.isNotEmpty) '无法解析、保持原样（labId: 原值）：',
      for (final e in unparseableEntries) '  - ${e.labId}: "${e.rawDate}"',
    ];
    return lines.join('\n');
  }
}
