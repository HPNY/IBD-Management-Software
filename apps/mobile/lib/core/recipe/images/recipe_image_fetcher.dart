import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// 网络层失败原因（机器可判定，供 UI 决定文案与是否提示「检查网络」）。
enum RecipeImageFetchFailure {
  none,

  /// 无网 / DNS 失败 / 连接被拒 / 超时
  offline,

  /// HTTP 状态码非 2xx
  httpStatus,

  /// URL 非法（空、无 scheme、非 http(s)）
  invalidUrl,
}

/// 一次抓取的结果：要么有字节，要么有失败原因。
class RecipeImageFetchResult {
  const RecipeImageFetchResult._({
    required this.bytes,
    required this.statusCode,
    required this.failure,
    this.detail,
  });

  /// HTTP 2xx 且拿到字节。
  factory RecipeImageFetchResult.ok(
    List<int> bytes, {
    int statusCode = 200,
  }) =>
      RecipeImageFetchResult._(
        bytes: bytes,
        statusCode: statusCode,
        failure: RecipeImageFetchFailure.none,
      );

  /// 网络不可达 / 超时。
  factory RecipeImageFetchResult.offline({String? detail}) =>
      RecipeImageFetchResult._(
        bytes: null,
        statusCode: null,
        failure: RecipeImageFetchFailure.offline,
        detail: detail,
      );

  /// HTTP 非 2xx。
  factory RecipeImageFetchResult.httpStatus(int statusCode) =>
      RecipeImageFetchResult._(
        bytes: null,
        statusCode: statusCode,
        failure: RecipeImageFetchFailure.httpStatus,
        detail: 'http $statusCode',
      );

  /// URL 非法。
  factory RecipeImageFetchResult.invalidUrl({String? detail}) =>
      RecipeImageFetchResult._(
        bytes: null,
        statusCode: null,
        failure: RecipeImageFetchFailure.invalidUrl,
        detail: detail,
      );

  /// 成功时的响应字节；失败时为 null。
  final List<int>? bytes;

  /// HTTP 状态码；网络层失败时为 null。
  final int? statusCode;

  /// 失败原因；成功时为 [RecipeImageFetchFailure.none]。
  final RecipeImageFetchFailure failure;

  /// 诊断细节（不展示给用户）。
  final String? detail;

  /// 是否拿到可用字节。
  bool get ok =>
      failure == RecipeImageFetchFailure.none && bytes != null;
}

/// 网络抓取 seam：测试注入假实现，全程不联网。
abstract class RecipeImageFetcher {
  /// 抓取 [imageUrl] 的字节。
  ///
  /// 实现应尽量返回失败结果而不是抛异常；调用方（`RecipeImageCache`）仍会兜底
  /// 捕获异常并降级为占位图。
  Future<RecipeImageFetchResult> fetch(String imageUrl);
}

/// 生产实现：走 `package:http`。
///
/// [client] 可注入（测试用 `MockClient`），默认自建一个长连接客户端。
class HttpRecipeImageFetcher implements RecipeImageFetcher {
  HttpRecipeImageFetcher({http.Client? client, Duration? timeout})
      : _client = client ?? http.Client(),
        _timeout = timeout ?? const Duration(seconds: 20);

  final http.Client _client;
  final Duration _timeout;

  @override
  Future<RecipeImageFetchResult> fetch(String imageUrl) async {
    final uri = Uri.tryParse(imageUrl.trim());
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return RecipeImageFetchResult.invalidUrl(detail: imageUrl);
    }
    try {
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return RecipeImageFetchResult.httpStatus(response.statusCode);
      }
      return RecipeImageFetchResult.ok(
        response.bodyBytes,
        statusCode: response.statusCode,
      );
    } on TimeoutException catch (e) {
      return RecipeImageFetchResult.offline(detail: 'timeout: $e');
    } on SocketException catch (e) {
      return RecipeImageFetchResult.offline(detail: 'socket: ${e.message}');
    } on http.ClientException catch (e) {
      return RecipeImageFetchResult.offline(detail: 'client: ${e.message}');
    } catch (e) {
      // 任何未预期异常都归为「网络不可用」：图片永远不该阻断 UI。
      return RecipeImageFetchResult.offline(detail: '$e');
    }
  }
}