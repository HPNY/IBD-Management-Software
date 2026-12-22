/// V13-42 备份与导出产物命名约定（唯一来源）。
///
/// 对应 `docs/backup-export-convention.md`：时间戳格式、文件名、按月归档目录、
/// 顶层键与格式标识都在此定义；恢复脚本与测试按同一份常量校验，避免文档与代码漂移。
class ExportNaming {
  const ExportNaming._();

  /// 时间戳片段：`yyyy-MM-ddTHH-mm-ss`（本地时间，冒号替换为连字符，跨平台文件名安全）。
  static String timeStamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}'
        'T${two(t.hour)}-${two(t.minute)}-${two(t.second)}';
  }

  /// 归档目录片段：`yyyy-MM`（按月归档，避免单个目录堆积上千个文件）。
  static String monthDir(DateTime t) {
    final m = t.month.toString().padLeft(2, '0');
    return '${t.year}-$m';
  }

  // ---- JSON 备份（设置页「导出本地备份 JSON（明文）」）----

  /// 当前备份格式标识，写入 JSON 的 `format` 字段，恢复脚本据此识别。
  static const String backupFormat = 'ibders.backup.v2';

  /// v1 备份仍可读（旧版本写出的文件）。
  static const String legacyBackupFormat = 'ibders.backup.v1';

  /// `schemaVersion` 字段当前值。
  static const int backupSchemaVersion = 2;

  /// 文件名前缀（不含扩展名）。
  static const String backupFilePrefix = 'ibders_backup_';

  /// 文件名扩展名。
  static const String backupFileExtension = '.json';

  /// 导出文件名：`ibders_backup_<yyyy-MM-ddTHH-mm-ss>.json`。
  static String backupFileName(DateTime t) =>
      '$backupFilePrefix${timeStamp(t)}$backupFileExtension';

  /// 恢复脚本可依赖的顶层键（元字段 format/schemaVersion/exportedAt/appUserId 除外）。
  static const List<String> backupTopLevelKeys = [
    'labs',
    'medications',
    'adverseEvents',
    'injections',
    'medicationCheckins',
    'symptoms',
    'bathroom',
    'surveys',
    'exams',
    'parseReviewQueue',
    'processedPdfLog',
    'medicationChanges',
    'todos',
    'surgeries',
    'foodLogs',
    'drugReviews',
    'localSkillCount',
  ];

  // ---- CSV 多表导出（分析页「数据导出」）----

  /// 导出目录前缀。
  static const String exportFolderPrefix = 'ibders_export_';

  /// CSV 打包 JSON 的格式标识（`buildJsonBundle`，当前未挂 UI）。
  static const String exportFormat = 'ibders.export.v1';

  /// 导出目录内的固定 CSV 文件名（顺序即分享顺序）。
  static const List<String> csvTableFiles = [
    'labs.csv',
    'medications.csv',
    'symptoms.csv',
    'bathroom.csv',
    'surveys.csv',
  ];

  /// 导出目录名：`ibders_export_<yyyy-MM-ddTHH-mm-ss>`。
  static String exportFolderName(DateTime t) =>
      '$exportFolderPrefix${timeStamp(t)}';
}
