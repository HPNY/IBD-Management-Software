import 'package:flutter/foundation.dart';

import 'recipe_content_loader.dart';
import 'recipe_content_status.dart';

/// M-27 食谱字典库门面（单例）。
///
/// App 壳在启动时调一次 [bootstrap]（并发调用单飞），之后各页面按 [status]
/// 决定展示食谱、展示「修复」按钮还是重装提示。
///
/// 本层**不产生任何持久化用户数据**：9 张内容表全是只读字典内容。
class RecipeLibrary {
  RecipeLibrary._();

  static final RecipeLibrary instance = RecipeLibrary._();

  RecipeContentLoader _loader = RecipeContentLoader();

  /// 当前状态（未安装 / 校验中 / 就绪 / 损坏）。
  RecipeContentStatus get status => _loader.status;

  /// 最近一次加载 / 修复结果。
  RecipeContentLoadResult? get lastResult => _loader.lastResult;

  /// min_app_version 比较用的当前 App 版本。
  String get currentAppVersion => _loader.currentAppVersion;

  /// 启动入口：读 manifest → 校验 → 导入（或回退 / 自愈）。
  Future<RecipeContentLoadResult> bootstrap() => _loader.load();

  /// 用户点「修复」：清空内容表并重新导入内置资源包。
  Future<RecipeContentLoadResult> repair() => _loader.repair();

  /// 测试注入加载器（生产不调用）。
  @visibleForTesting
  void useLoader(RecipeContentLoader loader) {
    _loader = loader;
  }
}
