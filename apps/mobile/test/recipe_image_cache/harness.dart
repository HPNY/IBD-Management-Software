import 'package:ibd_mobile/core/recipe/images/recipe_image_cache.dart';
import 'package:path/path.dart' as p;

import 'fake_recipe_image_io.dart';

/// 测试夹具：内存假文件系统 + 假网络 + 可推进的假时钟。
///
/// 全程不联网、不碰真实磁盘，因此断言完全确定。
class RecipeImageCacheHarness {
  RecipeImageCacheHarness({
    int? maxCacheBytes,
    int? minImageBytes,
    int? maxDownloadAttempts,
    DateTime? start,
  }) {
    clock = start ?? DateTime(2026, 12, 28, 9);
    cache = RecipeImageCache(
      cacheDir: imageDir,
      fileSystem: fs,
      fetcher: fetcher,
      now: () => clock,
      maxCacheBytes: maxCacheBytes ?? kRecipeImageCacheMaxBytes,
      minImageBytes: minImageBytes ?? kRecipeImageMinBytes,
      maxDownloadAttempts: maxDownloadAttempts ?? kRecipeImageMaxDownloadAttempts,
    );
  }

  /// 假时钟的当前时刻；[advance] 推进。
  late DateTime clock;

  /// 被测组件。
  late final RecipeImageCache cache;

  final FakeRecipeImageFileSystem fs = FakeRecipeImageFileSystem();

  final FakeRecipeImageFetcher fetcher = FakeRecipeImageFetcher();

  /// 假的应用缓存根目录（纯字符串，不会被真实访问）。
  final String root = p.join(p.separator, 'ibders-fake-app-cache');

  /// 图片缓存目录。
  String get imageDir => p.join(root, kRecipeImageCacheDirName);

  /// 推进假时钟。
  void advance([Duration delta = const Duration(minutes: 1)]) {
    clock = clock.add(delta);
  }

  /// 某 URL 应落盘到的路径。
  String imagePath(String url) => p.join(imageDir, recipeImageFileName(url));

  /// 预置一张「已缓存」的图片（稀疏文件，只声明大小）。
  String seedImage(String url, int size, {DateTime? at}) {
    final path = imagePath(url);
    fs.seedSparse(path, size, at ?? clock);
    return path;
  }

  /// 缓存目录之外的文字数据（内容包 / 数据库）路径。
  String textDataPath([String name = 'recipes.json']) => p.join(root, name);
}