import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_cache.dart';
import 'package:path/path.dart' as p;

import 'harness.dart';

/// M-27.1 图片缓存上限与 LRU 淘汰的单测（A4）。
///
/// 用稀疏假文件（只声明大小）验证真实的 150 MB 上限，无需分配 150 MB 内存；
/// 再用小上限夹具验证「逐个淘汰」「命中刷新最近使用时间」等细节。
/// 核心断言：淘汰只删图片，文字数据（内容包 / 数据库）分毫不动。
void main() {
  const mb = 1024 * 1024;
  const urlA =
      'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/modulife/a.jpg';
  const urlB =
      'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/modulife/b.jpg';
  const urlC =
      'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/modulife/c.jpg';
  const urlD =
      'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/modulife/d.jpg';
  const urlNew =
      'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/edamam/new.jpg';

  test('缓存上限常量就是 150 MB', () {
    expect(kRecipeImageCacheMaxBytes, 150 * 1024 * 1024);
  });

  test('超过 150 MB 上限：淘汰最久未用的图片，文字数据不受影响', () async {
    final h = RecipeImageCacheHarness();
    final pathA = h.seedImage(urlA, 60 * mb);
    h.advance();
    final pathB = h.seedImage(urlB, 60 * mb);
    h.advance();
    final pathC = h.seedImage(urlC, 60 * mb);
    // 文字数据：内容包 / 数据库都在缓存目录之外
    final textPath = h.textDataPath();
    h.fs.seed(textPath, List<int>.filled(2048, 9), h.clock);
    final dbPath = h.textDataPath('local.db');
    h.fs.seed(dbPath, List<int>.filled(4096, 8), h.clock);
    h.fetcher.enqueue(urlNew, List<int>.filled(mb, 3));

    final result = await h.cache.ensure(urlNew);

    expect(result.status, RecipeImageStatus.ready);
    expect(h.fs.files.containsKey(pathA), isFalse, reason: 'A 最久未用，先被淘汰');
    expect(h.fs.files.containsKey(pathB), isTrue);
    expect(h.fs.files.containsKey(pathC), isTrue);
    expect(h.fs.files.containsKey(h.imagePath(urlNew)), isTrue);

    final stats = await h.cache.stats();
    expect(stats.fileCount, 3);
    expect(stats.totalBytes, 121 * mb, reason: '60+60+1 MB，未超上限');
    expect(stats.isOverLimit, isFalse);
    expect(stats.maxBytes, kRecipeImageCacheMaxBytes);

    expect(h.fs.files[textPath]!.bytes.length, 2048, reason: '文字数据不得受影响');
    expect(h.fs.files[dbPath]!.bytes.length, 4096, reason: '文字数据不得受影响');
    expect(h.fs.deletes, <String>[pathA], reason: '只删了最久未用的那一张');
  });

  test('命中会刷新「最近使用时间」，从而改变淘汰顺序', () async {
    final h = RecipeImageCacheHarness(maxCacheBytes: 3000);
    h.fetcher.enqueue(urlA, List<int>.filled(1200, 1));
    await h.cache.ensure(urlA);
    h.advance();
    h.fetcher.enqueue(urlB, List<int>.filled(1200, 2));
    await h.cache.ensure(urlB);
    h.advance();
    final hit = await h.cache.ensure(urlA);
    expect(hit.fromCache, isTrue);
    h.advance();
    h.fetcher.enqueue(urlC, List<int>.filled(1200, 3));

    final result = await h.cache.ensure(urlC);

    expect(result.status, RecipeImageStatus.ready);
    expect(h.fs.files.containsKey(h.imagePath(urlB)), isFalse,
        reason: 'B 最久未用（A 刚被命中刷新过）');
    expect(h.fs.files.containsKey(h.imagePath(urlA)), isTrue);
    expect(h.fs.files.containsKey(h.imagePath(urlC)), isTrue);
  });

  test('逐个淘汰直到满足上限', () async {
    final h = RecipeImageCacheHarness(maxCacheBytes: 3000);
    h.seedImage(urlA, 1200);
    h.advance();
    h.seedImage(urlB, 1200);
    h.advance();
    h.seedImage(urlC, 1200);
    h.fetcher.enqueue(urlD, List<int>.filled(1200, 4));

    final result = await h.cache.ensure(urlD);

    expect(result.status, RecipeImageStatus.ready);
    expect(h.fs.files.containsKey(h.imagePath(urlA)), isFalse);
    expect(h.fs.files.containsKey(h.imagePath(urlB)), isFalse);
    expect(h.fs.files.containsKey(h.imagePath(urlC)), isTrue);
    expect(h.fs.files.containsKey(h.imagePath(urlD)), isTrue);
    expect((await h.cache.stats()).totalBytes, 2400);
  });

  test('未超上限时不淘汰任何文件', () async {
    final h = RecipeImageCacheHarness(maxCacheBytes: 3000);
    h.seedImage(urlA, 1200);
    h.fetcher.enqueue(urlB, List<int>.filled(1200, 2));

    await h.cache.ensure(urlB);

    expect(h.fs.files.length, 2);
    expect(h.fs.deletes, isEmpty);
  });

  test('淘汰只删图片：缓存目录里的非图片文件与目录外的文字数据都不动', () async {
    final h = RecipeImageCacheHarness(maxCacheBytes: 2500);
    final junk = p.join(h.imageDir, 'notes.txt');
    h.fs.seed(junk, List<int>.filled(5000, 9), h.clock);
    final textPath = h.textDataPath();
    h.fs.seed(textPath, List<int>.filled(2048, 9), h.clock);
    h.seedImage(urlA, 1200);
    h.advance();
    h.seedImage(urlB, 1200);
    h.fetcher.enqueue(urlC, List<int>.filled(1200, 3));

    await h.cache.ensure(urlC);

    expect(h.fs.files.containsKey(junk), isTrue, reason: '非图片文件不删');
    expect(h.fs.files[junk]!.bytes.length, 5000);
    expect(h.fs.files.containsKey(textPath), isTrue);
    expect((await h.cache.stats()).totalBytes, 2400,
        reason: '非图片文件不计入缓存占用');
    expect((await h.cache.stats()).fileCount, 2);
    expect(h.fs.deletes, <String>[h.imagePath(urlA)]);
  });

  test('单张图片超过上限：不缓存（tooLarge），已有缓存保留', () async {
    final h = RecipeImageCacheHarness(maxCacheBytes: 3000);
    final existing = h.seedImage(urlA, 1200);
    h.fetcher.enqueue(urlNew, List<int>.filled(5000, 1));

    final result = await h.cache.ensure(urlNew);

    expect(result.status, RecipeImageStatus.placeholder);
    expect(result.failure, RecipeImageFailure.tooLarge);
    expect(h.fs.files.containsKey(h.imagePath(urlNew)), isFalse);
    expect(h.fs.files.containsKey(existing), isTrue,
        reason: '不得为放不下的新图牺牲已有缓存');
  });
}