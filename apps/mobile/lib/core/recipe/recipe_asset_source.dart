import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:path/path.dart' as p;

import 'recipe_content_status.dart';

/// 内置内容包目录（与 `apps/mobile/pubspec.yaml` 的 assets 声明一致）。
const String kRecipeAssetDirectory = 'assets/recipe';

/// 内容包读取层：**只读本地资源，不产生任何网络请求**（离线是 M-27 的硬要求）。
///
/// 两个实现：
/// - [RecipeAssetSource.assets]：生产路径，走 asset bundle（随 App 内置）；
/// - [RecipeAssetSource.directory]：测试路径，直接读磁盘上的**真实**内容包文件，
///   便于构造「改坏一个字节」这类破坏性用例。
class RecipeAssetSource {
  RecipeAssetSource._(this._bundle, this._rootPath, this._assetDirectory);

  /// 生产：从 App 内置资源包读（默认 `assets/recipe/`）。
  factory RecipeAssetSource.assets({
    AssetBundle? bundle,
    String assetDirectory = kRecipeAssetDirectory,
  }) =>
      RecipeAssetSource._(bundle ?? rootBundle, null, assetDirectory);

  /// 测试：从磁盘目录读（目录内直接是 manifest.json / recipes.json ...）。
  factory RecipeAssetSource.directory(String rootPath) =>
      RecipeAssetSource._(null, rootPath, '');

  final AssetBundle? _bundle;
  final String? _rootPath;
  final String _assetDirectory;

  /// 目录来源的根路径（assets 来源为 null）。
  ///
  /// M-28 用它把「当前生效的是哪份内容包」暴露给上层（日志、关于页、测试），
  /// 避免上层再自己存一份可能漂移的副本。
  String? get rootPath => _rootPath;

  /// 读取一个内容文件。缺文件抛 [RecipeContentErrorCode.assetMissing]。
  Future<Uint8List> read(String fileName) async {
    final bundle = _bundle;
    if (bundle != null) {
      final key =
          _assetDirectory.isEmpty ? fileName : '$_assetDirectory/$fileName';
      try {
        final data = await bundle.load(key);
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } catch (e) {
        throw RecipeContentException(
          RecipeContentErrorCode.assetMissing,
          '内容包缺少 $key',
          detail: '$e',
        );
      }
    }
    final file = File(p.join(_rootPath!, fileName));
    if (!await file.exists()) {
      throw RecipeContentException(
        RecipeContentErrorCode.assetMissing,
        '内容包缺少 ${file.path}',
      );
    }
    try {
      return await file.readAsBytes();
    } catch (e) {
      throw RecipeContentException(
        RecipeContentErrorCode.assetMissing,
        '内容文件不可读 ${file.path}',
        detail: '$e',
      );
    }
  }

  /// 读 JSON 并断言顶层是数组（recipes.json）。
  Future<List<dynamic>> readJsonArray(String fileName) async {
    final decoded = await _decode(fileName);
    if (decoded is! List) {
      throw RecipeContentException(
        RecipeContentErrorCode.contentJsonInvalid,
        '$fileName 顶层必须是数组',
      );
    }
    return decoded;
  }

  /// 读 JSON 并断言顶层是对象（manifest / labels / nutrients_zh）。
  Future<Map<String, dynamic>> readJsonObject(String fileName) async {
    final decoded = await _decode(fileName);
    if (decoded is! Map) {
      throw RecipeContentException(
        RecipeContentErrorCode.contentJsonInvalid,
        '$fileName 顶层必须是对象',
      );
    }
    return <String, dynamic>{
      for (final entry in decoded.entries) '${entry.key}': entry.value,
    };
  }

  Future<Object?> _decode(String fileName) async {
    final bytes = await read(fileName);
    try {
      return jsonDecode(utf8.decode(bytes));
    } catch (e) {
      throw RecipeContentException(
        RecipeContentErrorCode.contentJsonInvalid,
        '$fileName 不是合法 JSON',
        detail: '$e',
      );
    }
  }

  /// 按 [fileNames] **顺序拼接字节**后取 SHA-256（内容包契约 §2）。
  ///
  /// 用分块哈希而不是把整个文件拼成一个大数组：recipes.json 已有 2.2 MB。
  Future<String> sha256Of(List<String> fileNames) async {
    final sink = _DigestCollector();
    final input = sha256.startChunkedConversion(sink);
    for (final name in fileNames) {
      input.add(await read(name));
    }
    input.close();
    return sink.digest.toString();
  }
}

/// 收集分块哈希的唯一输出（[Hash.startChunkedConversion] 的 sink）。
class _DigestCollector implements Sink<Digest> {
  Digest? _digest;

  Digest get digest => _digest ?? (throw StateError('哈希尚未产生输出（未 close）'));

  @override
  void add(Digest data) => _digest = data;

  @override
  void close() {}
}
