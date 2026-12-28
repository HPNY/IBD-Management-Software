import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'recipe_image_fetcher.dart';
import 'recipe_image_file_system.dart';

/// 图片缓存上限：150 MB。
///
/// 来源：M-27 需求 v3.1 §5.1 字段规则「缓存上限 150 MB，按最近使用时间淘汰」。
/// 超限时按 LRU 淘汰**只删图片**，绝不触碰任何文字数据（内容包 / 数据库）。
const int kRecipeImageCacheMaxBytes = 150 * 1024 * 1024;

/// 单张图片可接受的最小体积：1 KB。
///
/// 来源：M-27 §5.1 异常流「图片文件小于 1 KB → 删除重下，最多 2 次，仍失败用占位图」；
/// 与 §7.1「图片可缓存率」的判定口径（HTTP 200 且大于 1 KB）一致。
const int kRecipeImageMinBytes = 1024;

/// 单次 [RecipeImageCache.ensure] 内的最大下载尝试次数（含首次）。
///
/// 只有「内容小于 1 KB」会重试；网络失败不重试（由 UI 提供用户主动重试）。
const int kRecipeImageMaxDownloadAttempts = 2;

/// 图片缓存目录名，位于应用缓存目录下。
///
/// 单独一个子目录，与文字数据（文档目录下的内容包 / 加密库）物理隔离，
/// 使「淘汰 / 清理只删图片」成为结构性保证，而不是靠调用方自觉。
const String kRecipeImageCacheDirName = 'recipe_images';

/// 本模块自己写入的文件名：URL 的 SHA-1（40 位小写十六进制）+ 小写扩展名，
/// 允许 `.tmp` 后缀（原子写入的中间态）。
///
/// 清理与 LRU 淘汰**只**动匹配该模式的文件：即使缓存目录里混进了别的文件
/// （比如误放的文本），也永远不会被本模块删除。
final RegExp _kOwnFileName =
    RegExp(r'^[0-9a-f]{40}\.[a-z0-9]{1,5}(\.tmp)?$');

/// [name] 是否由本模块派生（清理与淘汰只动这类文件）。
bool isRecipeImageCacheFileName(String name) => _kOwnFileName.hasMatch(name);

/// 由 `image_url` 稳定派生缓存文件名：同一 URL 永远得到同一个文件名。
///
/// - 主干用 URL 原文（trim 后）的 SHA-1：与 URL 一一对应、与平台无关、不含
///   路径分隔符，天然免疫路径穿越与非法字符。
/// - 扩展名只用于可读性，统一小写（`.JPG` → `jpg`）；认不出时回落 `jpg`。
String recipeImageFileName(String imageUrl) =>
    '${_sha1Of(imageUrl)}.${recipeImageExtension(imageUrl)}';

/// 由 `image_url` 派生的小写扩展名（不含点）；认不出时返回 `jpg`。
String recipeImageExtension(String imageUrl) {
  final ext = _rawExtension(imageUrl);
  if (ext.isEmpty || ext.length > 5) return 'jpg';
  return RegExp(r'^[a-z0-9]+$').hasMatch(ext) ? ext : 'jpg';
}

String _rawExtension(String imageUrl) {
  final trimmed = imageUrl.trim();
  final uri = Uri.tryParse(trimmed);
  final path = uri?.path ?? trimmed;
  final segment = path.split('/').last;
  final dot = segment.lastIndexOf('.');
  if (dot < 0 || dot == segment.length - 1) return '';
  return segment.substring(dot + 1).toLowerCase();
}

String _sha1Of(String imageUrl) =>
    sha1.convert(utf8.encode(imageUrl.trim())).toString();

/// `ensure()` 的结果状态：调用方只据此前端降级。
enum RecipeImageStatus {
  /// 有可用图片：本地命中或刚下载落盘，[RecipeImageResult.filePath] 非空。
  ready,

  /// 没有可用图片：调用方显示占位图 + 食谱名称。**不阻塞文字、筛选与搜索**。
  placeholder,

  /// 存储不足：提示用户「清理图片缓存」；文字数据未受影响。
  storageFull,
}

/// 失败 / 降级原因（机器可判定，便于 UI 文案与问题定位）。
enum RecipeImageFailure {
  none,

  /// 食谱没有 `image_url`
  noUrl,

  /// 无网 / DNS 失败 / 连接失败 / 超时
  offline,

  /// HTTP 状态码非 2xx
  httpError,

  /// URL 非法
  invalidUrl,

  /// 内容小于 1 KB，且重试次数已用尽
  tooSmall,

  /// 单张图片超过缓存上限，无法缓存（上限是硬约束）
  tooLarge,

  /// 写入失败（非存储不足）
  writeFailed,

  /// 存储不足
  storageFull,

  /// 未预期异常（已兜底为占位图）
  unexpected,
}

/// 一次 `ensure()` 的结果。
class RecipeImageResult {
  const RecipeImageResult({
    required this.status,
    required this.failure,
    this.filePath,
    this.sizeBytes,
    this.fromCache = false,
    this.attempts = 0,
    this.detail,
  });

  /// 有可用图片。
  factory RecipeImageResult.ready({
    required String filePath,
    required int sizeBytes,
    required bool fromCache,
    int attempts = 0,
  }) =>
      RecipeImageResult(
        status: RecipeImageStatus.ready,
        failure: RecipeImageFailure.none,
        filePath: filePath,
        sizeBytes: sizeBytes,
        fromCache: fromCache,
        attempts: attempts,
      );

  /// 回落占位图（无网、下载失败、内容过小、无法缓存）。
  factory RecipeImageResult.placeholder({
    required RecipeImageFailure failure,
    int attempts = 0,
    String? detail,
  }) =>
      RecipeImageResult(
        status: RecipeImageStatus.placeholder,
        failure: failure,
        attempts: attempts,
        detail: detail,
      );

  /// 结果状态。
  final RecipeImageStatus status;

  /// 降级原因；成功时为 [RecipeImageFailure.none]。
  final RecipeImageFailure failure;

  /// 本地文件绝对路径；仅 [RecipeImageStatus.ready] 时非空。
  final String? filePath;

  /// 本地文件字节数。
  final int? sizeBytes;

  /// true = 命中本地缓存，本次没有联网。
  final bool fromCache;

  /// 本次 `ensure()` 实际发起的下载次数（用于断言重试上限）。
  final int attempts;

  /// 诊断细节（不展示给用户）。
  final String? detail;

  /// 是否拿到可用图片。
  bool get isReady => status == RecipeImageStatus.ready;

  /// 是否应显示占位图。
  bool get isPlaceholder => status == RecipeImageStatus.placeholder;

  /// 是否应提示「清理图片缓存」（UI 由设置页接）。
  bool get needsCacheCleanup => status == RecipeImageStatus.storageFull;

  @override
  String toString() => 'RecipeImageResult(${status.name}, ${failure.name}, '
      'attempts=$attempts, fromCache=$fromCache, path=$filePath)';
}

/// 图片缓存占用统计。
class RecipeImageCacheStats {
  const RecipeImageCacheStats({
    required this.fileCount,
    required this.totalBytes,
    required this.maxBytes,
  });

  /// 缓存中的图片文件数。
  final int fileCount;

  /// 缓存占用字节数（只统计本模块派生的文件）。
  final int totalBytes;

  /// 缓存上限字节数。
  final int maxBytes;

  /// 占用比例（0..1+）。
  double get usageRatio => maxBytes <= 0 ? 0 : totalBytes / maxBytes;

  /// 是否已超上限。
  bool get isOverLimit => totalBytes > maxBytes;
}

/// 「清理图片缓存」的结果（设置页用）。
class RecipeImageClearResult {
  const RecipeImageClearResult({
    required this.deletedFiles,
    required this.freedBytes,
    this.failedFiles = 0,
  });

  /// 删除的图片文件数。
  final int deletedFiles;

  /// 释放的字节数。
  final int freedBytes;

  /// 删除失败的文件数（失败不影响其余文件，也不抛异常）。
  final int failedFiles;

  /// 是否全部删除成功。
  bool get ok => failedFiles == 0;
}

/// M-27.1 食谱图片缓存（C-03：文字内置、图片按需缓存）。
///
/// 职责：给定 `image_url` → 返回一个**本地可用**的文件路径，或者一个可判定的
/// 降级状态。所有失败路径都返回结果对象，**从不抛异常**，因此调用方可以安全地
/// 在列表 / 详情页里 `await` 它而不影响文字、筛选与搜索。
///
/// 三个可注入 seam（测试因此完全离线、确定性）：
/// - [RecipeImageFileSystem] 文件系统
/// - [RecipeImageFetcher] 网络
/// - `now` 时钟（决定 LRU 的「最近使用时间」）
///
/// 关键规则（逐条对应 M-27 v3.1 §5.1）：
/// 1. 首次下载落盘；再次查看命中本地，不再联网。
/// 2. 落盘文件小于 1 KB → 删除重下；下载内容小于 1 KB → 重下，最多
///    [maxDownloadAttempts] 次，仍失败回落占位图。
/// 3. 缓存上限 [maxCacheBytes]（默认 150 MB），超限按 LRU 淘汰；淘汰与清理
///    只删本模块派生的图片文件，绝不碰文字数据。
/// 4. 存储不足 → [RecipeImageStatus.storageFull]，调用方提示清理图片缓存。
class RecipeImageCache {
  RecipeImageCache({
    required this.cacheDir,
    required RecipeImageFileSystem fileSystem,
    required RecipeImageFetcher fetcher,
    DateTime Function()? now,
    this.maxCacheBytes = kRecipeImageCacheMaxBytes,
    this.minImageBytes = kRecipeImageMinBytes,
    this.maxDownloadAttempts = kRecipeImageMaxDownloadAttempts,
    void Function(String message)? log,
  })  : _fs = fileSystem,
        _fetcher = fetcher,
        _now = now ?? DateTime.now,
        _log = log ?? _noopLog {
    if (cacheDir.trim().isEmpty) {
      throw ArgumentError.value(cacheDir, 'cacheDir', '图片缓存目录不能为空');
    }
    if (maxCacheBytes <= 0) {
      throw ArgumentError.value(
        maxCacheBytes,
        'maxCacheBytes',
        '缓存上限必须为正数',
      );
    }
    if (minImageBytes < 0) {
      throw ArgumentError.value(
        minImageBytes,
        'minImageBytes',
        '最小体积不能为负',
      );
    }
    if (maxDownloadAttempts < 1) {
      throw ArgumentError.value(
        maxDownloadAttempts,
        'maxDownloadAttempts',
        '下载尝试次数至少为 1',
      );
    }
  }

  /// 图片缓存目录（绝对路径）。
  final String cacheDir;

  /// 缓存上限字节数。
  final int maxCacheBytes;

  /// 单张图片的最小可接受体积。
  final int minImageBytes;

  /// 单次 [ensure] 内的最大下载尝试次数。
  final int maxDownloadAttempts;

  final RecipeImageFileSystem _fs;
  final RecipeImageFetcher _fetcher;
  final DateTime Function() _now;
  final void Function(String message) _log;

  /// 同一张图的并发请求合并为一次下载（列表快速滚动时很常见）。
  final Map<String, Future<RecipeImageResult>> _inFlight =
      <String, Future<RecipeImageResult>>{};

  /// 取一张食谱图片的本地文件；失败一律降级为占位图 / 存储不足状态。
  ///
  /// [imageUrl] 为内容包的 `image_url`；为 null / 空白时直接返回 `noUrl` 占位图。
  Future<RecipeImageResult> ensure(String? imageUrl) async {
    final url = (imageUrl ?? '').trim();
    if (url.isEmpty) {
      return RecipeImageResult.placeholder(
        failure: RecipeImageFailure.noUrl,
      );
    }

    final name = recipeImageFileName(url);
    final path = p.join(cacheDir, name);

    final pending = _inFlight[path];
    if (pending != null) return pending;

    final completer = Completer<RecipeImageResult>();
    _inFlight[path] = completer.future;
    try {
      completer.complete(await _load(url, path, name));
    } catch (e) {
      // 最后一道兜底：图片链路的任何异常都不得冒泡到 UI。
      _log('图片缓存未预期异常：$e');
      completer.complete(RecipeImageResult.placeholder(
        failure: RecipeImageFailure.unexpected,
        detail: '$e',
      ));
    } finally {
      _inFlight.remove(path);
    }
    return completer.future;
  }

  /// 当前缓存占用（设置页「图片缓存」一行用）。
  Future<RecipeImageCacheStats> stats() async {
    final entries = await _listOwnFiles();
    return RecipeImageCacheStats(
      fileCount: entries.length,
      totalBytes: _totalOf(entries),
      maxBytes: maxCacheBytes,
    );
  }

  /// 清理图片缓存：删除本模块派生的全部图片文件。
  ///
  /// 只删图片，**不触碰任何文字数据**（内容包 / 加密库都在别的目录）。
  /// 单个文件删除失败不影响其余文件，也不抛异常。
  Future<RecipeImageClearResult> clearCache() async {
    final entries = await _listOwnFiles();
    var deleted = 0;
    var freed = 0;
    var failed = 0;
    for (final entry in entries) {
      if (await _deleteQuietly(entry.path)) {
        deleted++;
        freed += entry.size;
      } else {
        failed++;
      }
    }
    return RecipeImageClearResult(
      deletedFiles: deleted,
      freedBytes: freed,
      failedFiles: failed,
    );
  }

  /// 本地命中 → 返回；否则下载（最多 [maxDownloadAttempts] 次）。
  Future<RecipeImageResult> _load(
    String url,
    String path,
    String name,
  ) async {
    // ① 本地命中：不小于 1 KB 即视为可用，刷新「最近使用」后直接返回。
    final cachedSize = await _readLocalSize(path);
    if (cachedSize != null) {
      if (cachedSize >= minImageBytes) {
        await _touchQuietly(path);
        return RecipeImageResult.ready(
          filePath: path,
          sizeBytes: cachedSize,
          fromCache: true,
        );
      }
      // 落盘文件小于 1 KB：视为损坏 / 被截断，删除后重下（§5.1 异常流）。
      await _deleteQuietly(path);
      _log('缓存文件 $cachedSize B 小于 $minImageBytes B，删除重下：$name');
    }

    // ② 下载：只有「内容小于 1 KB」会重试；网络失败立即降级。
    var attempts = 0;
    while (attempts < maxDownloadAttempts) {
      attempts++;
      final fetched = await _fetch(url);
      if (fetched == null) {
        // 网络层抛异常：占位图，不抛给调用方。
        return RecipeImageResult.placeholder(
          failure: RecipeImageFailure.offline,
          attempts: attempts,
          detail: 'fetcher threw',
        );
      }
      if (!fetched.ok) {
        return RecipeImageResult.placeholder(
          failure: _mapFetchFailure(fetched.failure),
          attempts: attempts,
          detail: fetched.detail,
        );
      }
      final bytes = fetched.bytes!;
      if (bytes.length < minImageBytes) {
        _log('下载内容 ${bytes.length} B 小于 $minImageBytes B，'
            '第 $attempts/$maxDownloadAttempts 次尝试');
        continue;
      }
      return _persist(
        name: name,
        path: path,
        bytes: bytes,
        attempts: attempts,
      );
    }
    return RecipeImageResult.placeholder(
      failure: RecipeImageFailure.tooSmall,
      attempts: attempts,
    );
  }

  /// 原子落盘（临时文件 → 改名）+ 上限淘汰。
  Future<RecipeImageResult> _persist({
    required String name,
    required String path,
    required List<int> bytes,
    required int attempts,
  }) async {
    // 单张图片自身就超过上限：不写盘、直接回落占位图，已有缓存原样保留。
    if (bytes.length > maxCacheBytes) {
      _log('单张图片 ${bytes.length} B 超过缓存上限 $maxCacheBytes B，不缓存');
      return RecipeImageResult.placeholder(
        failure: RecipeImageFailure.tooLarge,
        attempts: attempts,
      );
    }
    final at = _now();
    final tmpPath = p.join(cacheDir, '$name.tmp');
    try {
      await _fs.ensureDirectory(cacheDir);
      await _fs.writeBytes(tmpPath, bytes, modifiedAt: at);
      await _fs.rename(tmpPath, path);
    } on RecipeImageStorageFullException catch (e) {
      await _deleteQuietly(tmpPath);
      _log('存储不足，图片无法落盘：${e.message}');
      return RecipeImageResult(
        status: RecipeImageStatus.storageFull,
        failure: RecipeImageFailure.storageFull,
        attempts: attempts,
        detail: e.message,
      );
    } on RecipeImageStorageException catch (e) {
      await _deleteQuietly(tmpPath);
      _log('图片落盘失败：${e.message}');
      return RecipeImageResult.placeholder(
        failure: RecipeImageFailure.writeFailed,
        attempts: attempts,
        detail: e.message,
      );
    } catch (e) {
      await _deleteQuietly(tmpPath);
      _log('图片落盘未预期异常：$e');
      return RecipeImageResult.placeholder(
        failure: RecipeImageFailure.unexpected,
        attempts: attempts,
        detail: '$e',
      );
    }

    if (await _enforceCacheLimit(protectPath: path)) {
      _log('单张图片 ${bytes.length} B 超过缓存上限 $maxCacheBytes B，不缓存');
      return RecipeImageResult.placeholder(
        failure: RecipeImageFailure.tooLarge,
        attempts: attempts,
      );
    }
    return RecipeImageResult.ready(
      filePath: path,
      sizeBytes: bytes.length,
      fromCache: false,
      attempts: attempts,
    );
  }

  /// 按 LRU 淘汰直到不超过 [maxCacheBytes]。
  ///
  /// 返回 true 表示**受保护的新文件自身就超过上限**、已被删除（调用方回落占位图）。
  ///
  /// 淘汰只删 [isRecipeImageCacheFileName] 命中的文件：缓存目录里的其他文件
  /// （以及目录外的文字数据）永远不会被删。
  Future<bool> _enforceCacheLimit({required String protectPath}) async {
    final entries = await _listOwnFiles();
    var total = _totalOf(entries);
    if (total <= maxCacheBytes) return false;

    final victims = entries
        .where((entry) => entry.path != protectPath)
        .toList()
      ..sort(_byLastUsed);
    for (final victim in victims) {
      if (total <= maxCacheBytes) break;
      if (await _deleteQuietly(victim.path)) total -= victim.size;
    }
    if (total <= maxCacheBytes) return false;

    // 只剩受保护的新文件且它自己就超上限：不缓存它（上限是硬约束）。
    await _deleteQuietly(protectPath);
    return true;
  }

  /// LRU 顺序：最近使用时间升序（最久未用的在前）；时间相同按文件名，
  /// 保证淘汰结果可复现。
  static int _byLastUsed(RecipeImageFileEntry a, RecipeImageFileEntry b) {
    final byTime = a.modifiedAt.compareTo(b.modifiedAt);
    return byTime != 0 ? byTime : a.name.compareTo(b.name);
  }

  /// 列出缓存目录里本模块派生的文件（其他文件一律忽略）。
  Future<List<RecipeImageFileEntry>> _listOwnFiles() async {
    try {
      final all = await _fs.listFiles(cacheDir);
      return all
          .where((entry) => isRecipeImageCacheFileName(entry.name))
          .toList();
    } catch (e) {
      _log('列举图片缓存失败：$e');
      return const <RecipeImageFileEntry>[];
    }
  }

  Future<int?> _readLocalSize(String path) async {
    try {
      return await _fs.sizeOf(path);
    } catch (e) {
      _log('读取本地图片大小失败：$e');
      return null;
    }
  }

  Future<RecipeImageFetchResult?> _fetch(String url) async {
    try {
      return await _fetcher.fetch(url);
    } catch (e) {
      _log('抓取图片抛异常：$e');
      return null;
    }
  }

  /// 刷新「最近使用时间」；失败不影响本次展示（最坏后果是 LRU 顺序略偏）。
  Future<void> _touchQuietly(String path) async {
    try {
      await _fs.touch(path, _now());
    } catch (e) {
      _log('刷新最近使用时间失败：$e');
    }
  }

  /// 删除单个文件；返回是否成功。删除失败不抛异常。
  Future<bool> _deleteQuietly(String path) async {
    try {
      await _fs.delete(path);
      return true;
    } catch (e) {
      _log('删除缓存文件失败：$e');
      return false;
    }
  }

  static int _totalOf(List<RecipeImageFileEntry> entries) =>
      entries.fold<int>(0, (sum, entry) => sum + entry.size);

  static RecipeImageFailure _mapFetchFailure(
    RecipeImageFetchFailure failure,
  ) {
    switch (failure) {
      case RecipeImageFetchFailure.offline:
        return RecipeImageFailure.offline;
      case RecipeImageFetchFailure.httpStatus:
        return RecipeImageFailure.httpError;
      case RecipeImageFetchFailure.invalidUrl:
        return RecipeImageFailure.invalidUrl;
      case RecipeImageFetchFailure.none:
        return RecipeImageFailure.unexpected;
    }
  }

  static void _noopLog(String message) {}
}