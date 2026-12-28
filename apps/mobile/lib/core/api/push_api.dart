import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/pop_signer.dart';
import 'api_config.dart';

/// 设备令牌注册/注销（只绑 appUserId，无登录墙）。
class PushApi {
  /// [client] / [popStore] 仅供测试注入（MockClient / MemoryKeyValueStore）；
  /// 不传时与旧行为一致：每次调用临时 http.Client，PoP 存储走 secure storage。
  PushApi(this.config, {http.Client? client, KeyValueStore? popStore})
      : _client = client,
        _popStore = popStore;

  final ApiConfig config;
  final http.Client? _client;
  final KeyValueStore? _popStore;

  Future<http.Response> _run(
    Future<http.Response> Function(http.Client client) fn,
  ) async {
    final c = _client ?? http.Client();
    try {
      return await fn(c);
    } finally {
      if (_client == null) c.close();
    }
  }

  /// S5-1d：push-session body 注入 PoP 三元组；一次性会话 nonce 由
  /// [postWithPopSession] 管理（取后即清、旧 nonce 401 重试一次、记住响应 nonce）。
  Future<Map<String, dynamic>> pushSession(String appUserId) async {
    final res = await postWithPopSession(
      appUserId: appUserId,
      store: _popStore,
      body: {'appUserId': appUserId},
      post: (body) => _run((c) => c.post(
            config.uri('/api/v1/auth/push-session'),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode(body),
          )),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('push-session ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// S5-1g：受保护请求的鉴权头。带 accessToken 时统一附带 X-PoP（每次新 nonce，
  /// 签名 `METHOD|pathname|nonce`，pathname 取请求 Uri.path 不含 query）。
  Future<Map<String, String>> _authHeaders({
    required String accessToken,
    required String appUserId,
    required String method,
    required Uri uri,
    Map<String, String>? extra,
  }) async {
    final headers = <String, String>{...?extra};
    if (accessToken.isNotEmpty) {
      headers['authorization'] = 'Bearer $accessToken';
      headers.addAll(await popRequestHeaders(
        appUserId: appUserId,
        method: method,
        pathname: uri.path,
        store: _popStore,
      ));
    }
    return headers;
  }

  Future<Map<String, dynamic>> registerDevice({
    required String token,
    required String appUserId,
    required String accessToken,
    String platform = 'android',
  }) async {
    final uri = config.uri('/api/v1/push/devices');
    final headers = await _authHeaders(
      accessToken: accessToken,
      appUserId: appUserId,
      method: 'POST',
      uri: uri,
      extra: const {'content-type': 'application/json'},
    );
    final res = await _run((c) => c.post(
          uri,
          headers: headers,
          body: jsonEncode({
            'appUserId': appUserId,
            'token': token,
            'platform': platform,
          }),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('push register ${res.statusCode} ${res.body}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// [token] 为空则注销该 appUserId 下全部令牌。
  Future<void> unregisterDevice({
    required String appUserId,
    required String accessToken,
    String? token,
  }) async {
    final query = {
      'appUserId': appUserId,
      if (token != null && token.isNotEmpty) 'token': token,
    };
    final uri = config.uri('/api/v1/push/devices', query);
    final headers = await _authHeaders(
      accessToken: accessToken,
      appUserId: appUserId,
      method: 'DELETE',
      uri: uri,
      extra: const {'content-type': 'application/json'},
    );
    final res = await _run((c) => c.delete(
          uri,
          headers: headers,
          body: jsonEncode(query),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('push unregister ${res.statusCode}');
    }
  }

  /// 测试：请求服务端发一条通用提醒（服务端未配 FCM 时 dry-run）。
  Future<Map<String, dynamic>> notifyGeneric({
    required String appUserId,
    required String accessToken,
    String kind = 'system',
  }) async {
    final uri = config.uri('/api/v1/push/notify');
    final headers = await _authHeaders(
      accessToken: accessToken,
      appUserId: appUserId,
      method: 'POST',
      uri: uri,
      extra: const {'content-type': 'application/json'},
    );
    final res = await _run((c) => c.post(
          uri,
          headers: headers,
          body: jsonEncode({'appUserId': appUserId, 'kind': kind}),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('push notify ${res.statusCode} ${res.body}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }
}
