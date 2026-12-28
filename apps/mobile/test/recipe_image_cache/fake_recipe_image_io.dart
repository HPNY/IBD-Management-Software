import 'package:ibd_mobile/core/recipe/images/recipe_image_fetcher.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_file_system.dart';
import 'package:path/path.dart' as p;

/// 内存假文件系统：不碰真实磁盘，测试完全离线且确定性。
///
/// 文件内容用 [FakeRecipeImageFile.bytes] 保存；[FakeRecipeImageFile.size] 可以
/// 与字节数不同（见 [FakeRecipeImageFileSystem.seedSparse]），这样无需真的分配
/// 150 MB 就能验证缓存上限与 LRU。
class FakeRecipeImageFileSystem implements RecipeImageFileSystem {
  /// path -> 文件。
  final Map<String, FakeRecipeImageFile> files = <String, FakeRecipeImageFile>{};

  /// 已创建的目录。
  final Set<String> directories = <String>{};

  /// 非空时 [writeBytes] 抛该异常（模拟存储不足 / 写入失败）。
  Object? writeError;

  /// 非空时 [delete] 抛该异常。
  Object? deleteError;

  /// 写入过的路径（按顺序），用于断言「是否重复落盘」。
  final List<String> writes = <String>[];

  /// 删除过的路径（按顺序），用于断言「淘汰 / 清理删了哪些文件」。
  final List<String> deletes = <String>[];

  /// 刷新过「最近使用」的路径（按顺序）。
  final List<String> touches = <String>[];

  int get writeCount => writes.length;

  int get deleteCount => deletes.length;

  @override
  Future<void> ensureDirectory(String dir) async {
    directories.add(dir);
  }

  @override
  Future<bool> directoryExists(String dir) async => directories.contains(dir);

  @override
  Future<int?> sizeOf(String path) async => files[path]?.size;

  @override
  Future<DateTime?> lastModifiedOf(String path) async =>
      files[path]?.modifiedAt;

  @override
  Future<void> writeBytes(
    String path,
    List<int> bytes, {
    required DateTime modifiedAt,
  }) async {
    final error = writeError;
    if (error != null) throw error;
    writes.add(path);
    files[path] = FakeRecipeImageFile(bytes: bytes, modifiedAt: modifiedAt);
  }

  @override
  Future<void> rename(String from, String to) async {
    final file = files.remove(from);
    if (file == null) {
      throw RecipeImageStorageException('rename: 源文件不存在', path: from);
    }
    files[to] = file;
  }

  @override
  Future<List<int>> readBytes(String path) async {
    final file = files[path];
    if (file == null) {
      throw RecipeImageStorageException('read: 文件不存在', path: path);
    }
    return List<int>.of(file.bytes);
  }

  @override
  Future<void> delete(String path) async {
    final error = deleteError;
    if (error != null) throw error;
    deletes.add(path);
    files.remove(path);
  }

  @override
  Future<void> touch(String path, DateTime at) async {
    final file = files[path];
    if (file == null) {
      throw RecipeImageStorageException('touch: 文件不存在', path: path);
    }
    touches.add(path);
    file.modifiedAt = at;
  }

  @override
  Future<List<RecipeImageFileEntry>> listFiles(String dir) async {
    final normalized = p.normalize(dir);
    final entries = <RecipeImageFileEntry>[];
    for (final entry in files.entries) {
      if (p.dirname(p.normalize(entry.key)) != normalized) continue;
      entries.add(RecipeImageFileEntry(
        path: entry.key,
        name: p.basename(entry.key),
        size: entry.value.size,
        modifiedAt: entry.value.modifiedAt,
      ));
    }
    return entries;
  }

  /// 直接放一个真实内容的文件（文字数据、已有缓存等）。
  void seed(String path, List<int> bytes, DateTime modifiedAt) {
    files[path] = FakeRecipeImageFile(bytes: bytes, modifiedAt: modifiedAt);
  }

  /// 只声明大小、不分配字节：用来在无内存压力的情况下测 150 MB 上限。
  void seedSparse(String path, int size, DateTime modifiedAt) {
    files[path] = FakeRecipeImageFile.sparse(size: size, modifiedAt: modifiedAt);
  }
}

/// 假文件系统里的一个文件。
class FakeRecipeImageFile {
  FakeRecipeImageFile({required List<int> bytes, required this.modifiedAt})
      : bytes = List<int>.of(bytes),
        _size = bytes.length;

  FakeRecipeImageFile.sparse({required int size, required this.modifiedAt})
      : bytes = const <int>[],
        _size = size;

  /// 文件内容；稀疏文件为空。
  final List<int> bytes;

  final int _size;

  /// 最近修改时间（LRU 依据）。
  DateTime modifiedAt;

  /// 声明的字节数。
  int get size => _size;
}

/// 可控假网络：按 URL 排队返回响应，测试据此断言「下载次数」。
///
/// 入队元素可以是：
/// - `List<int>`：HTTP 200 + 这些字节
/// - [RecipeImageFetchResult]：直接返回（HTTP 失败 / 无网 / URL 非法）
/// - `Exception` / `Error`：网络层抛错（验证「不抛异常阻断 UI」）
class FakeRecipeImageFetcher implements RecipeImageFetcher {
  /// 每个 URL 的响应队列。
  final Map<String, List<Object>> queues = <String, List<Object>>{};

  /// 队列用尽后的兜底响应；为 null 时按「无网」处理。
  Object? fallback;

  /// 每次 fetch 的 URL（按顺序）。
  final List<String> calls = <String>[];

  int get callCount => calls.length;

  /// 该 URL 被请求过的次数。
  int callsFor(String url) => calls.where((u) => u == url).length;

  void enqueue(String url, Object response) {
    (queues[url] ??= <Object>[]).add(response);
  }

  void enqueueTimes(String url, int times, Object response) {
    for (var i = 0; i < times; i++) {
      enqueue(url, response);
    }
  }

  @override
  Future<RecipeImageFetchResult> fetch(String imageUrl) async {
    calls.add(imageUrl);
    final queue = queues[imageUrl];
    final Object? response =
        (queue != null && queue.isNotEmpty) ? queue.removeAt(0) : fallback;
    if (response is RecipeImageFetchResult) return response;
    if (response is List<int>) return RecipeImageFetchResult.ok(response);
    if (response is Exception) throw response;
    if (response is Error) throw response;
    if (response == null) {
      return RecipeImageFetchResult.offline(detail: '假网络没有排队响应');
    }
    throw StateError('不支持的假响应类型：${response.runtimeType}');
  }
}