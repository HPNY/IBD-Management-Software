import 'package:flutter/foundation.dart';

import 'recipe_asset_source.dart';
import 'recipe_content_loader.dart';
import 'recipe_content_status.dart';
import 'recipe_pack_syncer.dart';
import 'recipe_update.dart';

/// M-27 食谱字典库门面（单例）。
///
/// App 壳在启动时调一次 [bootstrap]（并发调用单飞），之后各页面按 [status]
/// 决定展示食谱、展示「修复」按钮还是重装提示。
///
/// 本层**不产生任何持久化用户数据**：9 张内容表全是只读字典内容。
///
/// M-28 起内容有两个来源：内置种子包（离线兜底）与服务端发布、已同步到本地的
/// 内容包。[bootstrap] 永远先用内置种子包（保证离线可用），同步成功后由
/// [usePackDirectory] 换源。
class RecipeLibrary {
  RecipeLibrary._();

  static final RecipeLibrary instance = RecipeLibrary._();

  RecipeContentLoader _loader = RecipeContentLoader();

  /// M-28：内容包同步器（App 壳在启动时注入）。为 null 表示同步不可用
  /// （关于页据此如实说明，而不是假装在下载）。
  RecipePackSyncer? packSyncer;

  /// M-28：真实的更新检查器（App 壳在启动时注入）。
  RecipeUpdateChecker? updateChecker;

  /// 当前状态（未安装 / 校验中 / 就绪 / 损坏）。
  RecipeContentStatus get status => _loader.status;

  /// 最近一次加载 / 修复结果。
  RecipeContentLoadResult? get lastResult => _loader.lastResult;

  /// min_app_version 比较用的当前 App 版本。
  String get currentAppVersion => _loader.currentAppVersion;

  /// 当前生效的内容包目录；null 表示仍在用内置种子包。
  String? get packDirectory => _loader.source.rootPath;

  /// 启动入口：读 manifest → 校验 → 导入（或回退 / 自愈）。
  Future<RecipeContentLoadResult> bootstrap() => _loader.load();

  /// 用户点「修复」：清空内容表并重新导入内容包。
  ///
  /// 注意：修复读的是**当前来源**。当前来源是下载目录时，自愈会从第 2 次尝试起
  /// 回落到内置种子包（见 `RecipeContentLoader.seedSource`）。
  Future<RecipeContentLoadResult> repair() => _loader.repair();

  /// M-28：把内容源切到磁盘上**已校验过**的同步内容包，并重新加载。
  ///
  /// 为什么不复用 [useLoader]：那个标了 `@visibleForTesting`，是测试接缝；
  /// 生产需要一条正式入口。换源通过 `RecipeContentLoader.withSource` 完成，
  /// 库的覆盖参数（测试接缝）与 App 版本因此原样保留。
  ///
  /// 换源前先等当前加载结束：导入是「删表重写」，两个加载器并发写同一批内容表
  /// 会互相干扰（表现为行数校验随机失败）。
  Future<RecipeContentLoadResult> usePackDirectory(String rootPath) async {
    try {
      await _loader.load();
    } catch (_) {
      // 上一次加载的结果不影响换源：新源会自己校验、自己回退。
    }
    _loader = _loader.withSource(
      RecipeAssetSource.directory(rootPath),
      seedSource: RecipeAssetSource.assets(),
    );
    return _loader.load();
  }

  /// M-28：跑一次内容包同步；拿到可用目录就自动换源并重新导入。
  ///
  /// 返回本次同步结果（失败也在结果里，**不抛异常**）。
  /// 调用方只需要看 [RecipePackSyncResult.packDirectory] 是否为空。
  Future<RecipePackSyncResult> syncPack({String? currentVersion}) async {
    final syncer = packSyncer;
    if (syncer == null) {
      return const RecipePackSyncResult(
        status: RecipePackSyncStatus.failed,
        message: '内容包同步器未配置',
      );
    }
    final result = await syncer.sync(
      currentVersion: currentVersion ?? _loader.currentAppVersion,
    );
    final dir = result.packDirectory;
    if (dir == null) return result;
    // 同一目录且已就绪：再跑一次只是白算一遍 2 MB 的哈希。
    if (dir == packDirectory && _loader.status == RecipeContentStatus.ready) {
      return result;
    }
    await usePackDirectory(dir);
    return result;
  }

  /// 测试注入加载器（生产不调用）。
  @visibleForTesting
  void useLoader(RecipeContentLoader loader) {
    _loader = loader;
  }
}
