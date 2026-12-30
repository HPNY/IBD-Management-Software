// M-27.1 内容包更新检查（需求 5.1 主流程第 5 条）。
//
// 需求原文：「有新内容包时提示更新（默认仅 Wi-Fi，需用户同意）」。
//
// 现状与边界（如实说明）：M-27 的内容包**随 App 发版内置**、当时没有内容分发服务端，
// 所以保留了 [NoopRecipeUpdateChecker]（永远返回 null——没有服务端时不凭空提示更新）。
// M-28 起服务端有了公开的 `GET /recipe-content/pack/*`，真的实现是
// [RecipePackUpdateChecker]（见 recipe_pack_syncer.dart），由 App 壳注入
// `RecipeLibrary.instance.updateChecker`；页面仍保留 Noop 作为未注入时的兜底。

import 'recipe_manifest.dart';

/// 一个可下载的内容包更新。
class RecipeBundleUpdate {
  const RecipeBundleUpdate({
    required this.version,
    required this.sizeBytes,
    this.releaseNote,
  });

  /// 新版本号（形如 `2026.12.29`）。
  final String version;

  final int sizeBytes;

  /// 更新说明（可空）。
  final String? releaseNote;

  /// 人类可读的体积（KB / MB）。
  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// 内容包更新检查器。生产实现见 `RecipePackUpdateChecker`，兜底见 [NoopRecipeUpdateChecker]。
abstract class RecipeUpdateChecker {
  /// 返回可用更新；没有更新或检查失败返回 null（检查失败不该打扰用户）。
  Future<RecipeBundleUpdate?> check(String currentVersion);
}

/// 兜底实现：没有内容分发服务端（或 App 壳还没注入真实现）时永远「没有更新」。
///
/// 刻意不做成「假装检查」——那会在没有服务端的情况下编造更新提示。
/// M-28 的生产实现见 `RecipePackUpdateChecker`。
class NoopRecipeUpdateChecker implements RecipeUpdateChecker {
  const NoopRecipeUpdateChecker();

  @override
  Future<RecipeBundleUpdate?> check(String currentVersion) async => null;
}

/// 当前版本是否比已安装版本新（点分数字比较，复用 manifest 的实现）。
bool isRecipeUpdateNewer(RecipeBundleUpdate update, String currentVersion) =>
    compareAppVersions(update.version, currentVersion) > 0;
