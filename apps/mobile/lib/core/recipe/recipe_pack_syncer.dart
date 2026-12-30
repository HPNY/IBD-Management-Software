// M-28 内容包同步：比版本 → 下载 → 校验 → 交给既有加载管线。
//
// 背景变化（如实说明）：M-27 的内容包是**随 App 发版内置**的只读资产，当时确实没有
// 内容分发服务端，所以 [NoopRecipeUpdateChecker] 永远返回 null。M-28 起服务端提供了
// 公开的 `GET /recipe-content/pack/*`（契约 `docs/recipe-library/M28-内容服务端与Web维护-v1.md`
// §4.3），本文件把「同步」这条链补上。
//
// 硬约束：**复用现有管线，不重写**。
// - 校验算法直接用 [RecipeAssetSource.sha256Of]——与加载器同一个实现，
//   「同步时算的哈希」与「加载时算的哈希」不可能漂移；
// - manifest 解析直接用 [RecipeBundleManifest.parse]；
// - 落盘目录直接交给 `RecipeAssetSource.directory()`，由既有加载/导入管线消费；
// - HTTP 走 [IbdApiClient]，本层不自己 new HttpClient。
//
// 失败语义沿用 [RecipeUpdateChecker] 的既定口径：**检查失败不该打扰用户**。
// 因此 [RecipePackSyncer.sync] 不抛异常，一切失败都落在 [RecipePackSyncResult] 上，
// 且失败时**绝不改动**已同步的旧内容（离线是 M-27 的硬要求）。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/ibd_api_client.dart';
import 'recipe_asset_source.dart';
import 'recipe_content_status.dart';
import 'recipe_manifest.dart';
import 'recipe_update.dart';

/// 同步目录名（位于应用文档目录下）：`<文档目录>/recipe_pack/<version>/`。
const String kRecipePackDirectoryName = 'recipe_pack';

/// 校验失败后的重试次数上限（契约 §6 第 4 条：删目录重试一次）。
const int kRecipePackSyncMaxAttempts = 2;

/// 一份可用的本地内容包必须有的文件。
///
/// 为什么不只是 checksum_covers：加载器还要读 manifest.json 本身，
/// 而 covers 少声明一个文件时下载出来的就是「半套包」。
const List<String> kRecipePackRequiredFiles = <String>[
  kRecipeManifestFile,
  kRecipeRecipesFile,
  kRecipeLabelsFile,
  kRecipeNutrientsFile,
];

/// 一次同步的结局。
enum RecipePackSyncStatus {
  /// 下载并校验通过、已落盘。调用方应把内容源切到 [RecipePackSyncResult.packDirectory]。
  updated,

  /// 服务端版本不新于本地已同步版本，本地副本仍可用（本次没有下载）。
  upToDate,

  /// 服务端还没发布过任何版本（404 `no_release`）——正常态，不是错误。
  noRelease,

  /// 服务端版本要求更高的 App 版本：跳过下载，保留旧内容（与加载器同一判定）。
  minAppVersionTooHigh,

  /// 检查 / 下载 / 校验失败。**不抛异常**，调用方按「没有更新」处理。
  failed,
}

/// 一次同步的结果。
class RecipePackSyncResult {
  const RecipePackSyncResult({
    required this.status,
    this.version,
    this.packDirectory,
    this.message = '',
    this.detail,
  });

  const RecipePackSyncResult.noRelease()
      : status = RecipePackSyncStatus.noRelease,
        version = null,
        packDirectory = null,
        message = '服务端还没有发布内容包',
        detail = null;

  final RecipePackSyncStatus status;

  /// 本次涉及的服务端版本号（可能为空：清单都读不到时）。
  final String? version;

  /// **已校验、可直接使用**的本地内容包目录。
  ///
  /// `updated`（新下载）与 `upToDate`（复用上次副本）都非空；
  /// 失败 / 无发布版本 / 版本太旧一律为 null——调用方据此判断要不要换源。
  final String? packDirectory;

  /// 人类可读说明（日志与设置页用；判定请用 [status]）。
  final String message;

  /// 附加细节（原始异常文本等），只进日志。
  final String? detail;

  /// 是否拿到了可用的本地内容包目录。
  bool get hasPackDirectory => packDirectory != null;

  /// 本次是否真的下载了新版本。
  bool get isUpdated => status == RecipePackSyncStatus.updated;

  @override
  String toString() => 'RecipePackSyncResult(${status.name}, version=$version,'
      ' dir=$packDirectory)${message.isEmpty ? '' : ' | $message'}';
}

/// 内容包远端读取接缝。
///
/// 做成接口而不是直接依赖 [IbdApiClient]：同步逻辑不该知道 HTTP 细节，
/// 测试也才能注入「按**真实字节**回包」的替身（假哈希会掩盖真实缺陷）。
abstract class RecipePackRemote {
  /// 取 `manifest.json` 原始字节；服务端没有发布版本（404）返回 null。
  Future<Uint8List?> fetchManifest();

  /// 取一个内容包文件的原始字节（文件名带扩展名，如 `recipes.json`）。
  Future<Uint8List> fetchFile(String fileName);
}

/// 生产实现：走 [IbdApiClient] 的公开读取接口（不带鉴权）。
class IbdRecipePackRemote implements RecipePackRemote {
  IbdRecipePackRemote(this._api);

  final IbdApiClient _api;

  @override
  Future<Uint8List?> fetchManifest() => _api.recipePackManifest();

  @override
  Future<Uint8List> fetchFile(String fileName) {
    // 契约 §4.3：`/files/:name` 的 name ∈ {recipes,labels,nutrients_zh}，**不带扩展名**。
    final name = fileName.endsWith('.json')
        ? fileName.substring(0, fileName.length - '.json'.length)
        : fileName;
    return _api.recipePackFile(name);
  }
}

/// 本地「已同步版本」的持久化接缝（生产用 SharedPreferences，测试用内存实现）。
abstract class RecipePackVersionStore {
  Future<String?> read();

  Future<void> write(String version);

  Future<void> clear();
}

/// 生产实现：与项目既有本机配置一致，落 SharedPreferences。
class SharedPreferencesRecipePackVersionStore
    implements RecipePackVersionStore {
  const SharedPreferencesRecipePackVersionStore();

  /// 键名带 `ibd_` 前缀，与项目其它本机配置（`ibd_diagnostics_enabled` 等）同口径。
  static const String key = 'ibd_recipe_pack_version';

  @override
  Future<String?> read() async {
    final sp = await SharedPreferences.getInstance();
    final value = sp.getString(key)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  @override
  Future<void> write(String version) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(key, version);
  }

  @override
  Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(key);
  }
}

/// M-28 内容包同步器。
class RecipePackSyncer {
  RecipePackSyncer({
    required this.remote,
    required this.packRoot,
    RecipePackVersionStore? versionStore,
  }) : versionStore =
            versionStore ?? const SharedPreferencesRecipePackVersionStore();

  /// 远端读取接缝（[RecipePackUpdateChecker] 复用它问同一个 manifest）。
  final RecipePackRemote remote;

  /// 内容包根目录：`<文档目录>/recipe_pack`。
  final String packRoot;

  final RecipePackVersionStore versionStore;

  /// 生产入口：用注入的 [IbdApiClient] 读公开接口，落到应用文档目录。
  ///
  /// 客户端由 App 壳注入（那里已有 [AuthSession]）：本层不自己造 HTTP 客户端。
  static Future<RecipePackSyncer> create({
    required IbdApiClient client,
    String? packRoot,
    RecipePackVersionStore? versionStore,
  }) async {
    final root = packRoot ??
        p.join((await getApplicationDocumentsDirectory()).path,
            kRecipePackDirectoryName);
    return RecipePackSyncer(
      remote: IbdRecipePackRemote(client),
      packRoot: root,
      versionStore: versionStore,
    );
  }

  /// 同步一次。
  ///
  /// [currentVersion] 是本机 App 版本，用于 `min_app_version` 判定。
  /// **不抛异常**：任何失败都返回 [RecipePackSyncStatus.failed]，旧内容不受影响。
  Future<RecipePackSyncResult> sync({required String currentVersion}) async {
    try {
      return await _sync(currentVersion: currentVersion);
    } catch (e, st) {
      // 兜底：下面每一步都自己捕获了，但「不抛异常」是硬契约
      // （检查失败不该打扰用户）。这里再兜一层，避免将来新增步骤时漏掉——
      // 比如版本记录读写失败，就不该让启动流程收到一个裸异常。
      return RecipePackSyncResult(
        status: RecipePackSyncStatus.failed,
        message: '内容包同步失败',
        detail: '$e | $st',
      );
    }
  }

  Future<RecipePackSyncResult> _sync({required String currentVersion}) async {
    final Uint8List? manifestBytes;
    try {
      manifestBytes = await remote.fetchManifest();
    } catch (e, st) {
      // 检查失败不打扰用户：食谱是离线字典，同步只是可选增强。
      return RecipePackSyncResult(
        status: RecipePackSyncStatus.failed,
        message: '读取内容包清单失败',
        detail: '$e | $st',
      );
    }
    if (manifestBytes == null) {
      // 404 `no_release`：服务端还没发布过任何版本，属正常态。
      return const RecipePackSyncResult.noRelease();
    }

    final RecipeBundleManifest manifest;
    try {
      manifest = RecipeBundleManifest.parse(manifestBytes);
    } on RecipeContentException catch (e) {
      return RecipePackSyncResult(
        status: RecipePackSyncStatus.failed,
        message: '内容包清单不合法：${e.message}',
        detail: e.detail,
      );
    }

    // 契约 §6 第 6 条：版本没变就跳过下载（仍做一次 manifest 比对）。
    // 只在本地副本**确实完整**时才复用——文件被清掉时必须重下，
    // 否则会拿着一个残缺目录去换源。
    final localVersion = await _readLocalVersion();
    if (localVersion != null) {
      final localDir = p.join(packRoot, localVersion);
      if (await _packDirIsComplete(localDir) &&
          compareAppVersions(manifest.version, localVersion) <= 0) {
        return RecipePackSyncResult(
          status: RecipePackSyncStatus.upToDate,
          version: localVersion,
          packDirectory: localDir,
          message: '内容包 $localVersion 已是最新',
        );
      }
    }

    // 需求 5.1 异常流：本 App 版本低于 min_app_version → 不下载、保留旧内容。
    final minAppVersion = manifest.minAppVersion;
    if (minAppVersion != null &&
        compareAppVersions(minAppVersion, currentVersion) > 0) {
      return RecipePackSyncResult(
        status: RecipePackSyncStatus.minAppVersionTooHigh,
        version: manifest.version,
        message:
            '内容包 ${manifest.version} 要求 App 版本 ≥ $minAppVersion，当前 $currentVersion',
      );
    }

    Object? lastError;
    for (var attempt = 1; attempt <= kRecipePackSyncMaxAttempts; attempt++) {
      final dir = p.join(packRoot, manifest.version);
      try {
        await _downloadAndVerify(dir, manifest, manifestBytes);
        // 只有「校验通过且已落盘」才记录版本：先记录再下载会在中途失败时
        // 留下一个指向坏目录的版本号，下次启动就会误判「已是最新」。
        try {
          await versionStore.write(manifest.version);
        } catch (_) {
          // 记不住也不影响本次使用（内容已校验落盘）：下次启动会重新下载一次。
        }
        return RecipePackSyncResult(
          status: RecipePackSyncStatus.updated,
          version: manifest.version,
          packDirectory: dir,
          message: '内容包 ${manifest.version} 已下载并校验通过',
        );
      } catch (e, st) {
        lastError = '$e | $st';
        // 坏目录必须删掉：留着会被下一次启动当成「已同步」而永久跳过下载。
        // 删除本身失败（文件被占用等）不再抛出，否则会掩盖真正的失败原因。
        try {
          await _deleteDirectory(dir);
        } catch (_) {
          // 忽略：失败原因已经在 lastError 里。
        }
      }
    }
    return RecipePackSyncResult(
      status: RecipePackSyncStatus.failed,
      version: manifest.version,
      message: '内容包 ${manifest.version} 下载或校验失败（已重试 '
          '$kRecipePackSyncMaxAttempts 次），保留旧内容',
      detail: '$lastError',
    );
  }

  /// 下载 manifest 覆盖的文件 + 加载器必读的三份内容文件，然后**独立复算**校验。
  Future<void> _downloadAndVerify(
    String dir,
    RecipeBundleManifest manifest,
    Uint8List manifestBytes,
  ) async {
    await _deleteDirectory(dir);
    await Directory(dir).create(recursive: true);
    // manifest.json 也要落盘：`RecipeAssetSource.directory()` 的加载器第一个读的就是它。
    await File(p.join(dir, kRecipeManifestFile))
        .writeAsBytes(manifestBytes, flush: true);

    // checksum_covers 声明的文件按序下载，再补齐加载器必读的三份：
    // 只按 covers 下载的话，服务端少声明一个文件时下载出来的就是「半套包」。
    final names = <String>{
      for (final name in manifest.checksumCovers)
        if (name != kRecipeManifestFile) name,
      kRecipeRecipesFile,
      kRecipeLabelsFile,
      kRecipeNutrientsFile,
    };
    for (final name in names) {
      final bytes = await remote.fetchFile(name);
      await File(p.join(dir, name)).writeAsBytes(bytes, flush: true);
    }

    // 复算用加载器**同一个实现**（RecipeAssetSource.sha256Of），
    // 而不是在这里另写一遍哈希：两处算法一旦漂移，表现是「同步通过但加载失败」。
    final source = RecipeAssetSource.directory(dir);
    final digest = await source.sha256Of(manifest.checksumCovers);
    if (digest.toLowerCase() != manifest.checksum) {
      throw RecipeContentException(
        RecipeContentErrorCode.checksumMismatch,
        '下载的内容包 SHA-256 与 manifest 不符（manifest=${manifest.checksum}，实际=$digest）',
      );
    }

    // 契约 §5：recipe_count 必须等于 recipes.json 数组长度。
    // 这条与 checksum 相互独立——checksum 只证明「字节没被调换」，
    // 证明不了「服务端发布的条数与它自己声明的一致」。
    final recipes = await source.readJsonArray(kRecipeRecipesFile);
    if (recipes.length != manifest.recipeCount) {
      throw RecipeContentException(
        RecipeContentErrorCode.recipeCountMismatch,
        'recipe_count=${manifest.recipeCount}，但下载的 $kRecipeRecipesFile '
        '实际 ${recipes.length} 条',
      );
    }
  }

  /// 读本机已同步版本。
  ///
  /// 存储读失败 → 当作「没有本地副本」，重新下载一遍（浪费 2 MB，但内容仍然正确）。
  /// 不能因为 prefs 故障就整个同步失败：那会让用户永久停在内置种子包上。
  Future<String?> _readLocalVersion() async {
    try {
      return await versionStore.read();
    } catch (_) {
      return null;
    }
  }

  /// 本地副本是否**看起来完整**（四个文件都在）。
  ///
  /// 刻意不重算 2 MB 的哈希：那会把「启动比版本」变成一次全量读盘。
  /// 真正的完整性由加载器在换源后自己校验（它有自愈与回退）。
  Future<bool> _packDirIsComplete(String dir) async {
    for (final name in kRecipePackRequiredFiles) {
      if (!await File(p.join(dir, name)).exists()) return false;
    }
    return true;
  }

  Future<void> _deleteDirectory(String dir) async {
    final directory = Directory(dir);
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}

/// 真的更新检查器（M-28）：问服务端 manifest，比**当前已加载**的内容包版本。
///
/// 与 [NoopRecipeUpdateChecker] 的区别：那时没有服务端，现在有了。
/// 失败仍然返回 null（检查失败不打扰用户）。
class RecipePackUpdateChecker implements RecipeUpdateChecker {
  RecipePackUpdateChecker(this.remote);

  final RecipePackRemote remote;

  @override
  Future<RecipeBundleUpdate?> check(String currentVersion) async {
    try {
      final bytes = await remote.fetchManifest();
      if (bytes == null) return null; // 还没发布过任何版本
      final manifest = RecipeBundleManifest.parse(bytes);
      final minAppVersion = manifest.minAppVersion;
      if (minAppVersion != null &&
          compareAppVersions(minAppVersion, currentVersion) > 0) {
        // 本 App 太旧：提示了也装不上，不如不提示。
        return null;
      }
      return RecipeBundleUpdate(
        version: manifest.version,
        sizeBytes: _declaredSizeBytes(bytes),
      );
    } catch (_) {
      return null;
    }
  }

  /// manifest 里的可选体积字段（契约未定义，服务端可能给 `size_bytes`）。
  ///
  /// 取不到就返回 0，由 UI 决定不显示体积行——**不编造数字**。
  static int _declaredSizeBytes(Uint8List bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map) {
        for (final key in const <String>[
          'size_bytes',
          'total_bytes',
          'bytes',
        ]) {
          final value = decoded[key];
          if (value is num && value > 0) return value.toInt();
        }
      }
    } catch (_) {
      // 解析失败就当作「体积未知」。
    }
    return 0;
  }
}
