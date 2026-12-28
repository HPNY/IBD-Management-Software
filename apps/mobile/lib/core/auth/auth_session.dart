import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../api/api_config.dart';
import 'pop_signer.dart';
import 'token_store.dart';

class AuthSession extends ChangeNotifier {
  /// [popStore] 为 PoP 密钥/nonce 存储（默认 flutter_secure_storage；测试可注入
  /// [MemoryKeyValueStore]）；[client] 仅供测试注入 MockClient，传入后由调用方负责关闭。
  AuthSession(this._config, this._store,
      {KeyValueStore? popStore, http.Client? client})
      : _popStore = popStore,
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  /// 短时解析会话：仅内存 token，不持久化。
  factory AuthSession.parseSession(
    String accessToken,
    String appUserId, {
    KeyValueStore? popStore,
    http.Client? client,
    TokenStore? tokenStore,
  }) {
    final s = AuthSession(ApiConfig.dev(), tokenStore ?? TokenStore(),
        popStore: popStore, client: client);
    s._tokens = AuthTokens(
      accessToken: accessToken,
      refreshToken: '',
      userId: appUserId,
    );
    return s;
  }

  /// 匿名只读会话：真正向 API 换取短时 token。
  ///
  /// P0-1：此前多处用 `parseSession('', uuid)` 造了空 token 的假会话，
  /// 请求头变成 `Bearer `，接口恒 401。要么换真 token，要么隐藏入口。
  static Future<AuthSession> mintParseSession(
    String appUserId, {
    KeyValueStore? popStore,
    http.Client? client,
  }) async {
    final config = ApiConfig.dev();
    final httpClient = client ?? http.Client();
    final ownsClient = client == null;
    try {
      // S5-1d：会话请求注入 PoP 三元组（devicePubKey/popNonce/popSignature）；
      // 一次性 nonce 轮换、保存响应 nonce、旧 nonce 401 重试均在 helper 内。
      final res = await postWithPopSession(
        appUserId: appUserId,
        store: popStore,
        body: {'appUserId': appUserId},
        post: (body) => httpClient.post(
          config.uri('/api/v1/auth/parse-session'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode(body),
        ),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception(
          'parse-session failed: HTTP ${res.statusCode} '
          '${utf8.decode(res.bodyBytes, allowMalformed: true)}',
        );
      }
      final json =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final token = json['accessToken'] as String?;
      if (token == null || token.isEmpty) {
        throw Exception('parse-session returned empty token');
      }
      return AuthSession.parseSession(token, appUserId,
          popStore: popStore, client: client);
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  final ApiConfig _config;
  final TokenStore _store;
  final KeyValueStore? _popStore;
  final http.Client _client;
  final bool _ownsClient;

  AuthTokens? _tokens;
  AuthTokens? get tokens => _tokens;
  bool get isLoggedIn => _tokens != null;
  String? get accessToken => _tokens?.accessToken;

  Future<void> restore() async {
    _tokens = await _store.load();
    notifyListeners();
  }

  Future<void> login({
    required String phone,
    required String code,
    String? deviceId,
  }) async {
    final res = await _client.post(
      _config.uri('/api/v1/auth/login'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({
        'phone': phone,
        'code': code,
        if (deviceId != null) 'deviceId': deviceId,
      }),
    );
    _ensureOk(res, 'login');
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final user = json['user'] as Map<String, dynamic>;
    final next = AuthTokens(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      userId: user['id'] as String,
      phone: user['phone'] as String?,
    );
    await _store.save(next);
    _tokens = next;
    notifyListeners();
  }

  Future<bool> tryRefresh() async {
    final cur = _tokens;
    if (cur == null) return false;
    final res = await _client.post(
      _config.uri('/api/v1/auth/refresh'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'refreshToken': cur.refreshToken}),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      await logout();
      return false;
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final user = json['user'] as Map<String, dynamic>;
    final next = AuthTokens(
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      userId: user['id'] as String,
      phone: user['phone'] as String?,
    );
    await _store.save(next);
    _tokens = next;
    notifyListeners();
    return true;
  }

  Future<void> logout() async {
    final refresh = _tokens?.refreshToken;
    if (refresh != null) {
      try {
        await _client.post(
          _config.uri('/api/v1/auth/logout'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'refreshToken': refresh}),
        );
      } catch (_) {
        // ignore network errors on logout
      }
    }
    await _store.clear();
    _tokens = null;
    notifyListeners();
  }

  /// 仅 Bearer 的同步头（保留旧调用形态）。受保护请求请用 [authHeadersFor]，
  /// 它还会附带按本次请求新 nonce 签名的 `X-PoP`。
  Map<String, String> authHeaders([Map<String, String>? extra]) {
    final access = _tokens?.accessToken;
    return {
      if (access != null) 'authorization': 'Bearer $access',
      ...?extra,
    };
  }

  /// S5-1g：受保护请求的鉴权头。带 accessToken 时统一附带 `X-PoP`：
  /// 设备密钥按 token 归属的 appUserId（[AuthTokens.userId]）取用；
  /// 签名原文 `METHOD|pathname|nonce`，[pathname] 传 Uri.path（不含 query）。
  /// 每次调用（含 401 刷新后的重试）都生成新 nonce；没有 accessToken 时
  /// 返回空头，不生成 X-PoP。
  Future<Map<String, String>> authHeadersFor(
    String method,
    String pathname,
  ) async {
    final t = _tokens;
    final access = t?.accessToken;
    if (t == null || access == null || access.isEmpty) {
      return <String, String>{};
    }
    final headers = <String, String>{'authorization': 'Bearer $access'};
    headers.addAll(await popRequestHeaders(
      appUserId: t.userId,
      method: method,
      pathname: pathname,
      store: _popStore,
    ));
    return headers;
  }

  void _ensureOk(http.Response res, String op) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        '$op failed: HTTP ${res.statusCode} ${utf8.decode(res.bodyBytes, allowMalformed: true)}',
      );
    }
  }

  @override
  void dispose() {
    if (_ownsClient) _client.close();
    super.dispose();
  }
}
