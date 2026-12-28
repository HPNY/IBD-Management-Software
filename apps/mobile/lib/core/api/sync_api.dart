import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/pop_signer.dart';
import 'api_config.dart';

/// 服务端 PoP 异钥冲突（409 ConflictException）的固定文案。
/// 见 services/api/src/auth/auth.service.ts issueScopedSession：同一 appUserId
/// 已登记其他设备公钥时返回。恢复路径只认这一精确文案，不按裸 409 降级。
const String popKeyConflictMessage =
    'device key already registered for this appUserId; re-bind from the old device';

/// 是否为「服务端明确返回的 PoP 异钥 409」。非 409、非 JSON、文案不精确一致
/// 都返回 false（调用方按原错误处理，不降级）。
bool isPopKeyConflictResponse(http.Response response) {
  if (response.statusCode != 409) return false;
  try {
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map && body['message'] == popKeyConflictMessage;
  } catch (_) {
    return false;
  }
}

class _RestoreSession {
  const _RestoreSession(this.session, {required this.usedLegacyProtocol});

  final Map<String, dynamic> session;
  final bool usedLegacyProtocol;
}

class SyncApi {
  /// [client] / [popStore] 仅供测试注入（MockClient / MemoryKeyValueStore）；
  /// 不传时与旧行为一致：每次调用临时 http.Client，PoP 存储走 secure storage。
  SyncApi(this.config, {http.Client? client, KeyValueStore? popStore})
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

  /// 会话请求统一的 content-type。
  static const _jsonHeaders = {'content-type': 'application/json'};

  Future<http.Response> _postSession(
    String path,
    Map<String, dynamic> body,
  ) {
    return _run((c) => c.post(
          config.uri(path),
          headers: _jsonHeaders,
          body: jsonEncode(body),
        ));
  }

  /// S5-1d：body 注入 PoP 三元组；一次性会话 nonce 由 [postWithPopSession] 管理。
  Future<Map<String, dynamic>> parseSession(String appUserId) async {
    final res = await postWithPopSession(
      appUserId: appUserId,
      store: _popStore,
      body: {'appUserId': appUserId},
      post: (body) => _postSession('/api/v1/auth/parse-session', body),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('parse-session ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// S5-1d：body 注入 PoP 三元组；一次性会话 nonce 由 [postWithPopSession] 管理。
  Future<Map<String, dynamic>> syncSession(String appUserId) async {
    final res = await postWithPopSession(
      appUserId: appUserId,
      store: _popStore,
      body: {'appUserId': appUserId},
      post: (body) => _postSession('/api/v1/auth/sync-session', body),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('sync-session ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// [pop-restore] 云端恢复专用：以用户输入的旧 appUserId 申请同步会话。
  /// 首次始终带 PoP 三元组（[postWithPopSession]）。只有服务端明确返回 PoP 异钥
  /// 409 时，才按旧协议重试一次（body 仅 appUserId，不带三元组）。其他状态码、
  /// 其他 409 文案、网络异常都不降级；REQUIRE_POP=true 时旧协议重试仍会被拒。
  Future<_RestoreSession> _syncSessionForRestore(String appUserId) async {
    final res = await postWithPopSession(
      appUserId: appUserId,
      store: _popStore,
      body: {'appUserId': appUserId},
      post: (body) => _postSession('/api/v1/auth/sync-session', body),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final session =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      return _RestoreSession(session, usedLegacyProtocol: false);
    }
    if (!isPopKeyConflictResponse(res)) {
      throw Exception('sync-session ${res.statusCode}');
    }
    // 只此一次 legacy 重试：无 devicePubKey / popNonce / popSignature。
    final legacyRes = await _postSession(
      '/api/v1/auth/sync-session',
      {'appUserId': appUserId},
    );
    if (legacyRes.statusCode < 200 || legacyRes.statusCode >= 300) {
      throw Exception('sync-session ${legacyRes.statusCode}');
    }
    final session =
        jsonDecode(utf8.decode(legacyRes.bodyBytes)) as Map<String, dynamic>;
    // 旧协议会话响应同样是服务端下发的新 nonce：记住供下一次 PoP 会话使用。
    final nonce = session['nonce'];
    if (nonce is String) {
      await rememberServerNonce(appUserId, nonce, store: _popStore);
    }
    return _RestoreSession(session, usedLegacyProtocol: true);
  }

  /// S5-1g：受保护请求的鉴权头。带 token 时统一附带 X-PoP（每次新 nonce，
  /// 签名 `METHOD|pathname|nonce`，pathname 取请求 Uri.path 不含 query）。
  /// 仅恢复路径在 legacy 降级会话后传 `attachPopProof: false`：该 token 不含
  /// popKeyHash，按旧协议只带 Bearer，不生成也不附 X-PoP。
  Future<Map<String, String>> _authHeaders({
    required String token,
    required String appUserId,
    required String method,
    required Uri uri,
    Map<String, String>? extra,
    bool attachPopProof = true,
  }) async {
    final headers = <String, String>{...?extra};
    if (token.isNotEmpty) {
      headers['authorization'] = 'Bearer $token';
      if (attachPopProof) {
        headers.addAll(await popRequestHeaders(
          appUserId: appUserId,
          method: method,
          pathname: uri.path,
          store: _popStore,
        ));
      }
    }
    return headers;
  }

  Future<void> putCipher({
    required String token,
    required String appUserId,
    required String dataType,
    required String cipher,
    required String nonce,
    String? mac,

    /// H2：base64 PBKDF2 盐（随快照保存，换机后可解密）
    String? salt,
    required String clientUpdatedAt,
    int? version,
  }) async {
    final uri = config.uri('/api/v1/sync/ciphertext');
    final headers = await _authHeaders(
      token: token,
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
            'dataType': dataType,
            'cipher': cipher,
            'nonce': nonce,
            if (mac != null) 'mac': mac,
            if (salt != null) 'kdfSalt': salt,
            'clientUpdatedAt': clientUpdatedAt,
            if (version != null) 'version': version,
          }),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('sync put ${res.statusCode} ${res.body}');
    }
  }

  Future<List<dynamic>> listCipher({
    required String token,
    required String appUserId,
  }) async {
    return _listCipher(
      token: token,
      appUserId: appUserId,
      attachPopProof: true,
    );
  }

  /// [pop-restore] 仅用于设置页「从云端恢复（换机）」读取快照列表。
  ///
  /// 第一次始终按 PoP 协议申请会话并读取快照。只有服务端明确返回 PoP 异钥 409
  /// 时，才重试一次不带 PoP 三元组的旧协议会话；此时拿到的 token 没有
  /// popKeyHash，后续取快照只带 Bearer、不附 X-PoP（即使本机有 signer）。
  /// 首次 PoP 成功（含当前身份）时，读取快照仍照常附 X-PoP。其它错误一律不
  /// 降级。REQUIRE_POP=true 时旧协议重试仍会被服务端拒绝，本方法不绕过强制。
  Future<List<dynamic>> listCipherForRestore({
    required String appUserId,
  }) async {
    final restored = await _syncSessionForRestore(appUserId);
    final token = restored.session['accessToken'] as String;
    return _listCipher(
      token: token,
      appUserId: appUserId,
      attachPopProof: !restored.usedLegacyProtocol,
    );
  }

  Future<List<dynamic>> _listCipher({
    required String token,
    required String appUserId,
    required bool attachPopProof,
  }) async {
    final uri =
        config.uri('/api/v1/sync/ciphertexts', {'appUserId': appUserId});
    final headers = await _authHeaders(
      token: token,
      appUserId: appUserId,
      method: 'GET',
      uri: uri,
      attachPopProof: attachPopProof,
    );
    final res = await _run((c) => c.get(uri, headers: headers));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('sync list ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
  }

  Future<void> wipe({
    required String token,
    required String appUserId,
  }) async {
    final uri =
        config.uri('/api/v1/sync/ciphertexts', {'appUserId': appUserId});
    final headers = await _authHeaders(
      token: token,
      appUserId: appUserId,
      method: 'DELETE',
      uri: uri,
    );
    final res = await _run((c) => c.delete(uri, headers: headers));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('sync wipe ${res.statusCode}');
    }
  }
}
