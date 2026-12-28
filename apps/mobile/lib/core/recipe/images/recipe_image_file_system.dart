import 'dart:io';

import 'package:path/path.dart' as p;

/// 缓存目录中的一个文件条目（[RecipeImageFileSystem.listFiles] 的元素）。
class RecipeImageFileEntry {
  const RecipeImageFileEntry({
    required this.path,
    required this.name,
    required this.size,
    required this.modifiedAt,
  });

  /// 绝对路径。
  final String path;

  /// 文件名（不含目录）。
  final String name;

  /// 字节数。
  final int size;

  /// 最近修改时间；本模块用它判定「最近使用时间」。
  final DateTime modifiedAt;

  @override
  String toString() => 'RecipeImageFileEntry($name, $size bytes)';
}

/// 文件系统层的可预期失败。
class RecipeImageStorageException implements Exception {
  const RecipeImageStorageException(this.message, {this.path});

  final String message;
  final String? path;

  @override
  String toString() =>
      'RecipeImageStorageException: $message${path == null ? '' : ' ($path)'}';
}

/// 存储不足（磁盘满 / 配额用尽）。
///
/// 单独成类是因为调用方要据此提示「清理图片缓存」，而不是笼统地说「读写失败」；
/// 对应 M-27 需求 v3.1 §5.1 异常流「存储不足 → 提示清理图片缓存，保留文字数据」。
class RecipeImageStorageFullException extends RecipeImageStorageException {
  const RecipeImageStorageFullException(super.message, {super.path});

  @override
  String toString() =>
      'RecipeImageStorageFullException: $message${path == null ? '' : ' ($path)'}';
}

/// 图片缓存需要的文件系统原语（可注入 seam）。
///
/// 为什么抽这一层：图片缓存必须能离线、确定性地测试（不碰真实磁盘），而
/// `dart:io` 的 `File` / `Directory` 是静态入口，无法替换。做法沿用项目既有
/// seam 风格（`lib/core/parse/report_capture.dart` 的 `ReportImagePicker`、
/// `lib/core/storage/parse_source_purge.dart` 的回调注入）：只暴露本模块真正
/// 需要的原语，生产实现包一层 `dart:io`。
///
/// 约定：
/// - 实现**不吞异常**，把 `FileSystemException` 归一为
///   [RecipeImageStorageException] / [RecipeImageStorageFullException]，由
///   `RecipeImageCache` 决定是否降级（图片降级绝不影响文字与筛选）。
/// - 路径一律为绝对路径字符串，拼接由调用方用 `package:path` 完成。
/// - 所有「时间」都由调用方传入（时钟注入），实现内部不读系统时间。
abstract class RecipeImageFileSystem {
  /// 确保目录存在（递归创建）。
  Future<void> ensureDirectory(String dir);

  /// 目录是否存在。
  Future<bool> directoryExists(String dir);

  /// 文件字节数；文件不存在返回 null（避免「先 exists 再 length」的竞态）。
  Future<int?> sizeOf(String path);

  /// 最近修改时间；文件不存在返回 null。
  Future<DateTime?> lastModifiedOf(String path);

  /// 写入字节，并把修改时间设为 [modifiedAt]。
  Future<void> writeBytes(
    String path,
    List<int> bytes, {
    required DateTime modifiedAt,
  });

  /// 重命名 / 移动（用于「先写临时文件、再落定名」的原子写入）。
  Future<void> rename(String from, String to);

  /// 读取字节；文件不存在时抛 [RecipeImageStorageException]。
  Future<List<int>> readBytes(String path);

  /// 删除文件；文件不存在视为成功。
  Future<void> delete(String path);

  /// 刷新修改时间（即「最近使用」）；文件不存在时抛异常。
  Future<void> touch(String path, DateTime at);

  /// 列出目录下的**直接**文件（不递归、不跟随符号链接）。
  Future<List<RecipeImageFileEntry>> listFiles(String dir);
}

/// 生产实现：直接包 `dart:io`。
class IoRecipeImageFileSystem implements RecipeImageFileSystem {
  const IoRecipeImageFileSystem();

  @override
  Future<void> ensureDirectory(String dir) async {
    try {
      final directory = Directory(dir);
      if (!await directory.exists()) await directory.create(recursive: true);
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, dir);
    }
  }

  @override
  Future<bool> directoryExists(String dir) => Directory(dir).exists();

  @override
  Future<int?> sizeOf(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return (await file.stat()).size;
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, path);
    }
  }

  @override
  Future<DateTime?> lastModifiedOf(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return (await file.stat()).modified;
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, path);
    }
  }

  @override
  Future<void> writeBytes(
    String path,
    List<int> bytes, {
    required DateTime modifiedAt,
  }) async {
    try {
      final file = File(path);
      await file.writeAsBytes(bytes, flush: true);
      await file.setLastModified(modifiedAt);
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, path);
    }
  }

  @override
  Future<void> rename(String from, String to) async {
    try {
      await File(from).rename(to);
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, to);
    }
  }

  @override
  Future<List<int>> readBytes(String path) async {
    try {
      return await File(path).readAsBytes();
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, path);
    }
  }

  @override
  Future<void> delete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, path);
    }
  }

  @override
  Future<void> touch(String path, DateTime at) async {
    try {
      await File(path).setLastModified(at);
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, path);
    }
  }

  @override
  Future<List<RecipeImageFileEntry>> listFiles(String dir) async {
    final directory = Directory(dir);
    if (!await directory.exists()) return const <RecipeImageFileEntry>[];
    final entries = <RecipeImageFileEntry>[];
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          entries.add(RecipeImageFileEntry(
            path: entity.path,
            name: p.basename(entity.path),
            size: stat.size,
            modifiedAt: stat.modified,
          ));
        } on FileSystemException {
          // 枚举期间文件被删 / 被占用：跳过，不影响其余文件。
        }
      }
    } on FileSystemException catch (e) {
      throw _classifyIoError(e, dir);
    }
    return entries;
  }
}

/// 磁盘满 / 配额用尽的 errno：Linux·Android ENOSPC(28)、EDQUOT(122)，
/// Windows ERROR_HANDLE_DISK_FULL(39)、ERROR_DISK_FULL(112)。
const Set<int> _kStorageFullErrnos = <int>{28, 39, 112, 122};

/// 把 `FileSystemException` 归一为缓存层异常，并识别「存储不足」。
RecipeImageStorageException _classifyIoError(
  FileSystemException error,
  String path,
) {
  final errno = error.osError?.errorCode;
  final text =
      '${error.message} ${error.osError?.message}'.toLowerCase();
  final isFull = (errno != null && _kStorageFullErrnos.contains(errno)) ||
      text.contains('no space left') ||
      text.contains('disk full') ||
      text.contains('not enough space') ||
      text.contains('insufficient space') ||
      text.contains('空间不足') ||
      text.contains('没有空间');
  if (isFull) {
    return RecipeImageStorageFullException(error.message, path: path);
  }
  return RecipeImageStorageException(error.message, path: path);
}