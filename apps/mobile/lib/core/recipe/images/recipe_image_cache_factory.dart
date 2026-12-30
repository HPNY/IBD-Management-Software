import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'recipe_image_cache.dart';
import 'recipe_image_fetcher.dart';
import 'recipe_image_file_system.dart';

/// 生产入口：解析应用缓存目录并组装真实依赖。
///
/// - 目录：`getApplicationCacheDirectory()/recipe_images` —— 应用**缓存**目录下的
///   独立子目录，与文档目录里的文字数据（内容包 / 加密库）物理隔离，
///   因此「淘汰 / 清理图片」在结构上不可能碰到文字数据。
/// - 网络：[HttpRecipeImageFetcher]（内部用 `package:http`）。
/// - 时钟：默认 `DateTime.now`；测试注入固定时钟即可确定性验证 LRU。
///
/// 需要替换依赖（测试、预取、离线包）时直接构造 `RecipeImageCache`，不要改这个函数。
Future<RecipeImageCache> createRecipeImageCache({
  RecipeImageFileSystem? fileSystem,
  RecipeImageFetcher? fetcher,
  DateTime Function()? now,
  String? cacheRootDir,
}) async {
  final root = cacheRootDir ?? (await getApplicationCacheDirectory()).path;
  return RecipeImageCache(
    cacheDir: p.join(root, kRecipeImageCacheDirName),
    fileSystem: fileSystem ?? const IoRecipeImageFileSystem(),
    fetcher: fetcher ?? HttpRecipeImageFetcher(),
    now: now,
    log: debugPrint,
  );
}
