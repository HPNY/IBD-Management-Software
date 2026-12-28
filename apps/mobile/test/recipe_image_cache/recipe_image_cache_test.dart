import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_cache.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_fetcher.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_file_system.dart';
import 'package:path/path.dart' as p;

import 'harness.dart';

/// M-27.1 食谱图片缓存（A4）的纯 Dart 单测：假网络 + 假文件系统 + 假时钟。
///
/// 覆盖 M-27 v3.1 §5.1 的图片相关异常流：首次下载落盘、二次命中本地、
/// 小于 1 KB 重下（上限 2 次）、无网 / 下载失败降级占位图、存储不足。
/// 全程不联网、不碰真实磁盘。
void main() {
  const url =
      'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/modulife/'
      'bdafa8a97ebb6b4925b64f3e3e579448.jpg';
  final bytes2k = List<int>.filled(2048, 7);
  final bytesTiny = List<int>.filled(500, 1);

  group('下载与命中本地', () {
    test('首次下载：落盘到由 URL 派生的文件名，返回 ready 且 fromCache=false', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytes2k);

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.ready);
      expect(result.failure, RecipeImageFailure.none);
      expect(result.fromCache, isFalse);
      expect(result.attempts, 1);
      expect(result.filePath, h.imagePath(url));
      expect(result.sizeBytes, 2048);
      expect(h.fetcher.callCount, 1);
      expect(h.fs.files.containsKey(h.imagePath(url)), isTrue);
      expect(h.fs.files[h.imagePath(url)]!.bytes, bytes2k);
    });

    test('再次查看走本地：第二次 ensure 不再联网、不再落盘', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytes2k);
      final first = await h.cache.ensure(url);
      h.advance();

      final second = await h.cache.ensure(url);

      expect(second.status, RecipeImageStatus.ready);
      expect(second.fromCache, isTrue);
      expect(second.filePath, first.filePath);
      expect(second.sizeBytes, 2048);
      expect(h.fetcher.callCount, 1, reason: '命中本地后不得重复下载');
      expect(h.fs.writeCount, 1, reason: '命中本地后不得重复落盘');
    });

    test('不同 URL 各自落盘，互不覆盖', () async {
      final h = RecipeImageCacheHarness();
      const urlB =
          'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/edamam/'
          '405bef3e733e96c1412ae499fdbda662-l.jpg';
      h.fetcher.enqueue(url, bytes2k);
      h.fetcher.enqueue(urlB, List<int>.filled(3000, 2));

      final a = await h.cache.ensure(url);
      final b = await h.cache.ensure(urlB);

      expect(a.filePath, isNot(b.filePath));
      expect(h.fs.files.length, 2);
      expect(h.fs.files[a.filePath]!.bytes.length, 2048);
      expect(h.fs.files[b.filePath]!.bytes.length, 3000);
      expect(h.fetcher.callCount, 2);
    });

    test('并发 ensure 同一 URL：只下载一次', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytes2k);

      final results = await Future.wait(<Future<RecipeImageResult>>[
        h.cache.ensure(url),
        h.cache.ensure(url),
      ]);

      expect(h.fetcher.callCount, 1);
      expect(results[0].status, RecipeImageStatus.ready);
      expect(results[1].status, RecipeImageStatus.ready);
      expect(results[0].filePath, results[1].filePath);
    });

    test('命中本地会刷新「最近使用时间」', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytes2k);
      await h.cache.ensure(url);
      final writtenAt = h.fs.files[h.imagePath(url)]!.modifiedAt;

      h.advance(const Duration(hours: 1));
      await h.cache.ensure(url);

      expect(h.fs.files[h.imagePath(url)]!.modifiedAt,
          h.clock, reason: '命中即视为最近使用');
      expect(h.fs.files[h.imagePath(url)]!.modifiedAt, isNot(writtenAt));
      expect(h.fs.touches, <String>[h.imagePath(url)]);
    });
  });

  group('文件名派生', () {
    test('同一 URL 稳定派生同一文件名；不同 URL 不同文件名', () {
      final name = recipeImageFileName(url);
      expect(recipeImageFileName(url), name);
      expect(recipeImageFileName('  $url  '), name, reason: 'trim 后同图同名');
      expect(recipeImageFileName('${url}x'), isNot(name));
      expect(isRecipeImageCacheFileName(name), isTrue);
    });

    test('文件名不含路径分隔符与 ..，免疫路径穿越', () {
      for (final evil in <String>[
        'https://h/../../etc/passwd',
        'https://h/a/b.jpg?x=../../etc/passwd',
        r'https://h/a\..\..\windows\x.jpg',
      ]) {
        final name = recipeImageFileName(evil);
        expect(name, isNot(contains('/')), reason: evil);
        expect(name, isNot(contains('\\')), reason: evil);
        expect(name, isNot(contains('..')), reason: evil);
        expect(p.basename(name), name, reason: evil);
        expect(isRecipeImageCacheFileName(name), isTrue, reason: evil);
      }
    });

    test('扩展名统一小写；认不出时回落 jpg', () {
      expect(recipeImageFileName('https://h/a/Tacos_1_20260410202149.JPG'),
          endsWith('.jpg'));
      expect(recipeImageFileName('https://h/a/photo.png'), endsWith('.png'));
      expect(recipeImageFileName('https://h/a/no-extension'), endsWith('.jpg'));
      expect(recipeImageFileName('https://h/a/weird.jgp%00'), endsWith('.jpg'));
    });
  });

  group('小于 1 KB', () {
    test('落盘文件小于 1 KB：删除后重下（只下载 1 次）', () async {
      final h = RecipeImageCacheHarness();
      final path = h.imagePath(url);
      h.fs.seed(path, List<int>.filled(300, 5), h.clock);
      h.fetcher.enqueue(url, bytes2k);

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.ready);
      expect(result.fromCache, isFalse, reason: '损坏文件不算命中');
      expect(result.attempts, 1);
      expect(h.fs.deletes, contains(path), reason: '损坏文件必须先删');
      expect(h.fs.files[path]!.bytes, bytes2k);
      expect(h.fetcher.callCount, 1);
    });

    test('下载内容小于 1 KB：重下，最多 2 次后回落占位图', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueueTimes(url, 5, bytesTiny);

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.placeholder);
      expect(result.failure, RecipeImageFailure.tooSmall);
      expect(result.attempts, kRecipeImageMaxDownloadAttempts,
          reason: '尝试次数正好用满上限');
      expect(result.attempts, 2);
      expect(h.fetcher.callCount, 2);
      expect(h.fs.writeCount, 0, reason: '小于 1 KB 的内容不落盘');
      expect(h.fs.files, isEmpty);
    });

    test('第 1 次过小、第 2 次正常：第 2 次成功后落盘', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytesTiny);
      h.fetcher.enqueue(url, bytes2k);

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.ready);
      expect(result.attempts, 2);
      expect(result.fromCache, isFalse);
      expect(h.fs.files[h.imagePath(url)]!.bytes, bytes2k);
    });
  });

  group('降级：失败不阻断 UI', () {
    test('无网（返回 offline）：占位图 + 不抛异常', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, RecipeImageFetchResult.offline(detail: 'no route'));

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.placeholder);
      expect(result.isPlaceholder, isTrue);
      expect(result.needsCacheCleanup, isFalse);
      expect(result.failure, RecipeImageFailure.offline);
      expect(result.attempts, 1, reason: '网络失败不自动重试');
      expect(h.fs.files, isEmpty);
    });

    test('网络层抛异常（SocketException）：占位图 + 不抛异常', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, const SocketException('Failed host lookup'));

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.placeholder);
      expect(result.failure, RecipeImageFailure.offline);
      expect(result.attempts, 1);
    });

    test('HTTP 非 2xx：占位图 + httpError', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, RecipeImageFetchResult.httpStatus(404));

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.placeholder);
      expect(result.failure, RecipeImageFailure.httpError);
      expect(result.detail, 'http 404');
      expect(h.fs.files, isEmpty);
    });

    test('URL 非法：占位图 + invalidUrl', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue('not-a-url', RecipeImageFetchResult.invalidUrl());

      final result = await h.cache.ensure('not-a-url');

      expect(result.status, RecipeImageStatus.placeholder);
      expect(result.failure, RecipeImageFailure.invalidUrl);
    });

    test('没有 image_url：占位图 + noUrl，且不发请求', () async {
      final h = RecipeImageCacheHarness();

      final nullResult = await h.cache.ensure(null);
      final emptyResult = await h.cache.ensure('   ');

      expect(nullResult.status, RecipeImageStatus.placeholder);
      expect(nullResult.failure, RecipeImageFailure.noUrl);
      expect(emptyResult.failure, RecipeImageFailure.noUrl);
      expect(h.fetcher.callCount, 0);
    });
  });

  group('存储不足', () {
    test('写入时存储不足：暴露 storageFull，已有图片与文字数据都保留', () async {
      final h = RecipeImageCacheHarness();
      const cachedUrl =
          'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/modulife/'
          '0dbdae14f38dc1bdc737cb29c201aa96.jpg';
      h.seedImage(cachedUrl, 4096);
      final textPath = h.textDataPath();
      h.fs.seed(textPath, List<int>.filled(2048, 9), h.clock);
      h.fetcher.enqueue(url, bytes2k);
      h.fs.writeError =
          const RecipeImageStorageFullException('No space left on device');

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.storageFull);
      expect(result.needsCacheCleanup, isTrue, reason: 'UI 据此提示清理图片缓存');
      expect(result.isPlaceholder, isFalse);
      expect(result.failure, RecipeImageFailure.storageFull);
      expect(result.filePath, isNull);
      expect(h.fs.files.containsKey(h.imagePath(url)), isFalse);
      expect(h.fs.files.containsKey(h.imagePath(cachedUrl)), isTrue,
          reason: '已有图片不得因写入失败被删');
      expect(h.fs.files[textPath]!.bytes.length, 2048,
          reason: '文字数据不得受影响');
    });

    test('写入失败（非存储不足）：占位图 + writeFailed', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytes2k);
      h.fs.writeError = const RecipeImageStorageException('permission denied');

      final result = await h.cache.ensure(url);

      expect(result.status, RecipeImageStatus.placeholder);
      expect(result.failure, RecipeImageFailure.writeFailed);
      expect(result.needsCacheCleanup, isFalse);
    });
  });

  group('清理图片缓存', () {
    test('只删图片文件；文字数据与缓存目录里的非图片文件都不动', () async {
      final h = RecipeImageCacheHarness();
      const urlB =
          'https://du0u9cfj2xmhk.cloudfront.net/prod/recipe-images/edamam/'
          '405bef3e733e96c1412ae499fdbda662-l.jpg';
      h.fetcher.enqueue(url, bytes2k);
      h.fetcher.enqueue(urlB, List<int>.filled(3000, 3));
      await h.cache.ensure(url);
      await h.cache.ensure(urlB);

      final textPath = h.textDataPath();
      h.fs.seed(textPath, List<int>.filled(2048, 9), h.clock);
      final junkInCache = p.join(h.imageDir, 'notes.txt');
      h.fs.seed(junkInCache, List<int>.filled(100, 4), h.clock);
      expect((await h.cache.stats()).fileCount, 2);

      final cleared = await h.cache.clearCache();

      expect(cleared.deletedFiles, 2);
      expect(cleared.freedBytes, 2048 + 3000);
      expect(cleared.ok, isTrue);
      expect(h.fs.files.containsKey(h.imagePath(url)), isFalse);
      expect(h.fs.files.containsKey(h.imagePath(urlB)), isFalse);
      expect(h.fs.files.containsKey(textPath), isTrue, reason: '文字数据不得被清理');
      expect(h.fs.files.containsKey(junkInCache), isTrue,
          reason: '非本模块派生的文件不删');
      expect((await h.cache.stats()).fileCount, 0);
      expect((await h.cache.stats()).totalBytes, 0);
    });

    test('清理后同一 URL 会重新联网', () async {
      final h = RecipeImageCacheHarness();
      h.fetcher.enqueue(url, bytes2k);
      h.fetcher.enqueue(url, bytes2k);
      await h.cache.ensure(url);
      await h.cache.clearCache();

      final again = await h.cache.ensure(url);

      expect(again.fromCache, isFalse);
      expect(h.fetcher.callsFor(url), 2);
    });
  });
}