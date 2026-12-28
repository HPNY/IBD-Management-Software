/// M-27 食谱字典库 · 内容包状态与错误码（任务 A3）。
///
/// 需求 5.1「状态」：未安装 → 校验中 → 就绪 / 损坏。
///
/// 状态与错误码都做成**可判定的枚举**：调用方（UI / 日志 / 测试）按枚举分支，
/// 不按中文文案判断。加载入口 `RecipeContentLoader.load()` **不抛业务异常**，
/// 一切失败都落在 [RecipeContentLoadResult.errorCode] 上（需求：给出明确错误码）。
enum RecipeContentStatus {
  /// 从未成功导入过内容包（库里没有可读食谱）。
  notInstalled,

  /// 正在校验 / 导入。异步过程中的瞬时态，调用方看到它说明还没结束。
  verifying,

  /// 可读。包含两种情形：本次校验通过并完成导入；或校验失败但**保留了上一版本**
  /// （需求 5.1：拒绝加载、回退上一版本，旧包继续只读可用）。
  ready,

  /// 内置资源包也无法通过校验：不可读，需用户点「修复」或重装。
  corrupted,
}

/// 错误码（稳定字符串，供日志、埋点与自动化断言使用）。
enum RecipeContentErrorCode {
  /// 无错误。
  none(''),

  /// 内容包缺 manifest.json。
  manifestMissing('content_manifest_missing'),

  /// manifest.json 不是合法 JSON，或缺必需字段。
  manifestInvalid('content_manifest_invalid'),

  /// 内容文件缺失（recipes / labels / nutrients_zh）。
  assetMissing('content_asset_missing'),

  /// 内容文件不是合法 JSON。
  contentJsonInvalid('content_json_invalid'),

  /// SHA-256 与 manifest.checksum 不符（需求 5.1 异常流第 1 条）。
  checksumMismatch('content_checksum_mismatch'),

  /// recipe_count 与实际条数不符（需求 5.1 字段规则：必须相等，否则视为损坏）。
  recipeCountMismatch('content_recipe_count_mismatch'),

  /// 当前 App 版本低于 min_app_version（需求 5.1：不加载该包，保留旧包只读）。
  minAppVersionTooHigh('content_min_app_version_too_high'),

  /// 写库失败（磁盘满 / 库不可用等），事务已回滚。
  importFailed('content_import_failed'),

  /// 自愈失败：清空并重新导入内置资源包，重试上限内仍未通过校验。
  repairFailed('content_repair_failed'),
  ;

  const RecipeContentErrorCode(this.code);

  /// 对外稳定的错误码字符串（`none` 为空串）。
  final String code;

  /// 是否代表一次失败（`none` 不算）。
  bool get isFailure => this != RecipeContentErrorCode.none;
}

/// 一次内容包加载 / 修复的结果。
class RecipeContentLoadResult {
  const RecipeContentLoadResult({
    required this.status,
    this.errorCode = RecipeContentErrorCode.none,
    this.bundleVersion,
    this.recipeCount = 0,
    this.skipped = false,
    this.fellBackToPreviousVersion = false,
    this.repaired = false,
    this.repairAttempts = 0,
    this.causeCode,
    this.warnings = const <String>[],
    this.message = '',
    this.loadedAt,
  });

  /// 最终状态（未安装 / 校验中 / 就绪 / 损坏）。
  final RecipeContentStatus status;

  /// 本次的判定结果码。
  final RecipeContentErrorCode errorCode;

  /// 当前可读的内容包版本（就绪态才有意义）。
  final String? bundleVersion;

  /// 库里实际可读的食谱行数。
  final int recipeCount;

  /// 因 min_app_version 不满足而主动跳过：未加载、未改库。
  final bool skipped;

  /// 本次校验失败，但保留了上一版本继续只读（需求 5.1「回退上一版本」）。
  final bool fellBackToPreviousVersion;

  /// 本次通过「清空并重新导入内置资源包」恢复成功。
  final bool repaired;

  /// 自愈实际尝试次数（上限 2，需求 5.1）。
  final int repairAttempts;

  /// 自愈失败时的底层原因码（此时 [errorCode] 为 repairFailed）。
  final RecipeContentErrorCode? causeCode;

  /// 数据级告警（如标签覆盖数与实时统计不符）。不阻断加载。
  final List<String> warnings;

  /// 人类可读说明，用于日志与设置页；判定请用 [errorCode]。
  final String message;

  /// 内容包落库时间。
  final DateTime? loadedAt;

  /// 是否可读（就绪态，含「保留上一版本」的情形）。
  bool get isReady => status == RecipeContentStatus.ready;

  /// 是否进入损坏态。
  bool get isCorrupted => status == RecipeContentStatus.corrupted;

  /// 是否需要用户介入（损坏 / 校验失败 / 主动跳过）。
  bool get needsAttention =>
      errorCode.isFailure || status == RecipeContentStatus.corrupted;
}

/// 内容文件在内容包里的固定文件名（与 `gutfriendly-recipes/build_bundle.py` 一致）。
const String kRecipeManifestFile = 'manifest.json';
const String kRecipeRecipesFile = 'recipes.json';
const String kRecipeLabelsFile = 'labels.json';
const String kRecipeNutrientsFile = 'nutrients_zh.json';
const String kRecipeDefaultPer = '每份';

/// 内容包加载期的内部异常。
///
/// 只在**加载器内部**（校验 / 读取 / 导入）流转，`RecipeContentLoader.load()`
/// 会把它翻译成 [RecipeContentLoadResult]，**不向调用方抛出**（需求：不要裸异常）。
class RecipeContentException implements Exception {
  const RecipeContentException(this.errorCode, this.message, {this.detail});

  /// 对应的对外错误码。
  final RecipeContentErrorCode errorCode;

  /// 人类可读说明。
  final String message;

  /// 附加细节（原始异常文本等），只用于日志。
  final String? detail;

  @override
  String toString() => 'RecipeContentException(${errorCode.code}): $message'
      '${detail == null ? '' : ' | $detail'}';
}
