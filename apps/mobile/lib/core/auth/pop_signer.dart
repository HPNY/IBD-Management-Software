import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// S5-1d / S5-1g：App 端 PoP（持有证明）签名与 nonce 管理。
///
/// 协议（与 services/api/src/auth/device-pop.ts 一致）：
/// - 会话三元组：devicePubKey（Ed25519 裸 32 字节 standard base64）、
///   popNonce、popSignature（对 UTF-8 `${appUserId}|${nonce}` 的 Ed25519 签名，
///   standard base64）。
/// - 请求级头 `X-PoP: <nonce>.<signatureBase64>`，签名原文
///   `${METHOD}|<pathname>|<nonce>`（METHOD 大写，pathname 不含 query/hash）。
/// - 密钥按 appUserId 持久保存：同一 appUserId 重启后读回同一把密钥，
///   避免服务端登记表因换钥返回 409。
///
/// 默认存储是 [FlutterSecureKeyValueStore]（flutter_secure_storage）；纯 Dart
/// 单测可注入 [MemoryKeyValueStore]，不触碰 platform channel。

const String _popPrivateKeyPrefix = 'ibd_pop_priv_v1_';
const String _popSessionNoncePrefix = 'ibd_pop_session_nonce_v1_';
const int _ed25519SeedLength = 32;
const int _popNonceBytes = 16;

/// 私钥 seed 的存储 key：`ibd_pop_priv_v1_<appUserId>`。
String popPrivateKeyStorageKey(String appUserId) =>
    '$_popPrivateKeyPrefix$appUserId';

/// 上一次服务端响应返回的会话 nonce 的存储 key（独立于私钥）。
String popSessionNonceStorageKey(String appUserId) =>
    '$_popSessionNoncePrefix$appUserId';

/// Key/value 抽象：生产走 flutter_secure_storage，测试用内存实现。
abstract class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// 内存实现（纯 Dart 单测；也便于模拟「重启」：拷贝 [values] 到新实例）。
class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, String>? initial])
      : values = <String, String>{...?initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

/// 生产实现：Keystore/Keychain（与 TokenStore 相同的存储选项）。
class FlutterSecureKeyValueStore implements KeyValueStore {
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
      : _storage = storage ?? _defaultStorage;

  static const FlutterSecureStorage _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

KeyValueStore? _defaultPopStore;

/// 默认存储：懒加载单例。未触碰 secure storage 前不会创建/调用 platform channel。
KeyValueStore get defaultPopKeyValueStore =>
    _defaultPopStore ??= FlutterSecureKeyValueStore();

/// 仅测试用：替换默认存储（传 null 恢复默认）。生产代码不要调用。
void overrideDefaultPopKeyValueStoreForTesting(KeyValueStore? store) {
  _defaultPopStore = store;
}

final Ed25519 _ed25519 = Ed25519();

/// 服务端下发的会话 nonce 形态：8–128 字符 `[A-Za-z0-9_-]`。
final RegExp _popNoncePattern = RegExp(r'^[A-Za-z0-9_-]{8,128}$');

/// 校验 nonce 是否符合约定字符集/长度（客户端生成 22 字符，服务端 nonce 同形）。
bool isValidPopNonce(String nonce) => _popNoncePattern.hasMatch(nonce);

/// 生成一次性随机 nonce：16 字节 `Random.secure()` → base64url 无填充（22 字符）。
String generatePopNonce() {
  final random = Random.secure();
  final bytes = Uint8List(_popNonceBytes);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// 会话换发被签原文：`${appUserId}|${nonce}`。
String sessionSignPayload(String appUserId, String nonce) =>
    '$appUserId|$nonce';

/// 受保护请求被签原文：`${METHOD}|${pathname}|${nonce}`（METHOD 大写）。
String requestSignPayload(String method, String path, String nonce) =>
    '${method.toUpperCase()}|$path|$nonce';

/// 一把绑定到 appUserId 的 Ed25519 设备密钥。
///
/// 通过 [loadOrCreatePopSigner] 获取（带进程内单飞缓存，避免并发首次加载
/// 各生成一把钥）；[PopSigner.fromSeed] 用于固定向量/恢复 seed。
class PopSigner {
  PopSigner._(this.appUserId, this._keyPair, this._publicKeyBytes);

  final String appUserId;
  final SimpleKeyPair _keyPair;
  final Uint8List _publicKeyBytes;

  /// 从固定 32 字节 seed 构造（测试向量/导入用；不读写存储）。
  static Future<PopSigner> fromSeed(String appUserId, List<int> seed) async {
    if (appUserId.isEmpty) {
      throw ArgumentError.value(appUserId, 'appUserId', 'must not be empty');
    }
    if (seed.length != _ed25519SeedLength) {
      throw ArgumentError.value(
          seed.length, 'seed.length', 'Ed25519 seed must be 32 bytes');
    }
    final keyPair = await _ed25519.newKeyPairFromSeed(seed);
    final publicKey = await keyPair.extractPublicKey();
    final bytes = Uint8List.fromList(publicKey.bytes);
    if (bytes.length != 32) {
      throw StateError('unexpected Ed25519 public key length ${bytes.length}');
    }
    return PopSigner._(appUserId, keyPair, bytes);
  }

  /// 读取已有 seed 或生成并持久化新 seed（不做单飞缓存；一般用顶层
  /// [loadOrCreatePopSigner]）。seed 以 raw 32 字节 standard base64 保存。
  static Future<PopSigner> loadOrCreate(
    String appUserId, {
    KeyValueStore? store,
  }) async {
    if (appUserId.isEmpty) {
      throw ArgumentError.value(appUserId, 'appUserId', 'must not be empty');
    }
    if (appUserId.contains('/') || appUserId.contains('\\')) {
      throw ArgumentError.value(
          appUserId, 'appUserId', 'has invalid characters');
    }
    final kv = store ?? defaultPopKeyValueStore;
    final key = popPrivateKeyStorageKey(appUserId);
    final existing = await kv.read(key);
    if (existing != null && existing.isNotEmpty) {
      final List<int> seed;
      try {
        seed = base64Decode(existing);
      } catch (_) {
        throw StateError(
            'stored PoP private key for $appUserId is not valid base64');
      }
      if (seed.length != _ed25519SeedLength) {
        throw StateError(
            'stored PoP private key for $appUserId has invalid length');
      }
      return PopSigner.fromSeed(appUserId, seed);
    }
    final random = Random.secure();
    final seed = Uint8List(_ed25519SeedLength);
    for (var i = 0; i < seed.length; i++) {
      seed[i] = random.nextInt(256);
    }
    final signer = await PopSigner.fromSeed(appUserId, seed);
    // 先落盘再返回：避免调用方拿未持久化的密钥去换会话（重启即 409）。
    await kv.write(key, base64Encode(seed));
    return signer;
  }

  /// 裸 32 字节公钥的 standard base64（44 字符，带 `=` 填充，无换行）。
  Future<String> publicKeyB64() async => base64Encode(_publicKeyBytes);

  /// 同步形态（仅内存中的已加载公钥）。
  String get publicKeyBase64 => base64Encode(_publicKeyBytes);

  /// 裸 32 字节公钥副本。
  Uint8List get publicKeyBytes => Uint8List.fromList(_publicKeyBytes);

  /// 对 UTF-8 文本 `data` 做 Ed25519 签名，返回 standard base64（88 字符）。
  Future<String> sign(String data) async {
    final signature = await _ed25519.sign(
      utf8.encode(data),
      keyPair: _keyPair,
    );
    return base64Encode(signature.bytes);
  }

  /// 本次请求使用的新随机 nonce（每次调用都重新生成，绝不复用）。
  Future<String> nextNonce() async => generatePopNonce();
}

final Expando<Map<String, Future<PopSigner>>> _popSignerCache =
    Expando<Map<String, Future<PopSigner>>>('ibd_pop_signers');

/// 读取/创建 appUserId 对应的设备密钥（带进程内单飞缓存）。
///
/// 缓存按 [store] 实例 + appUserId 隔离：同一 appUserId 后续调用得到同一把钥；
/// 同进程并发调用共享同一个 Future，不会各生成一把互相覆盖。加载失败不缓存。
Future<PopSigner> loadOrCreatePopSigner(
  String appUserId, {
  KeyValueStore? store,
}) {
  final kv = store ?? defaultPopKeyValueStore;
  final cache = _popSignerCache[kv] ??= <String, Future<PopSigner>>{};
  final cached = cache[appUserId];
  if (cached != null) return cached;
  final future = PopSigner.loadOrCreate(appUserId, store: kv);
  cache[appUserId] = future;
  future.then<void>((_) {}, onError: (Object _) {
    if (identical(cache[appUserId], future)) cache.remove(appUserId);
  });
  return future;
}

// ---------------------------------------------------------------------------
// 会话 nonce 一次性管理
// ---------------------------------------------------------------------------

/// 一次会话 nonce 租约：非旧值或随机生成；[fromServer] 表示取自上次响应保存值。
class PopSessionNonce {
  const PopSessionNonce(this.nonce, {required this.fromServer});

  final String nonce;
  final bool fromServer;
}

Future<PopSessionNonce> _takeSessionNonceLease(
  String appUserId,
  KeyValueStore store,
) async {
  final key = popSessionNonceStorageKey(appUserId);
  final stored = await store.read(key);
  if (stored != null) {
    // 取用即清除：无论后续成功与否，这个 nonce 不再用于第二次签名。
    await store.delete(key);
    if (stored.isNotEmpty && isValidPopNonce(stored)) {
      return PopSessionNonce(stored, fromServer: true);
    }
  }
  return PopSessionNonce(generatePopNonce(), fromServer: false);
}

/// 取本次会话应签的 nonce：优先上一次响应保存值（用一次即清除），否则新随机。
Future<String> takeSessionNonce(String appUserId,
    {KeyValueStore? store}) async {
  final kv = store ?? defaultPopKeyValueStore;
  final lease = await _takeSessionNonceLease(appUserId, kv);
  return lease.nonce;
}

/// 记住服务端响应返回的「下一次会话 nonce」。非法/空值不保存（返回 false）。
Future<bool> rememberServerNonce(
  String appUserId,
  String nonce, {
  KeyValueStore? store,
}) async {
  if (!isValidPopNonce(nonce)) return false;
  final kv = store ?? defaultPopKeyValueStore;
  await kv.write(popSessionNonceStorageKey(appUserId), nonce);
  return true;
}

/// 清除为 appUserId 保存的会话 nonce（请求失败/401 时调用）。
Future<void> clearSessionNonce(String appUserId, {KeyValueStore? store}) async {
  final kv = store ?? defaultPopKeyValueStore;
  await kv.delete(popSessionNonceStorageKey(appUserId));
}

Future<void> _saveResponseNonce(
  String appUserId,
  KeyValueStore store,
  http.Response res,
) async {
  if (res.statusCode < 200 || res.statusCode >= 300) return;
  try {
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    if (json is Map<String, dynamic>) {
      final nonce = json['nonce'];
      if (nonce is String) {
        await rememberServerNonce(appUserId, nonce, store: store);
      }
    }
  } catch (_) {
    // 响应体不是 JSON 或缺 nonce：不影响既有解析路径，下次直接用新随机。
  }
}

/// 发送「会话签发」请求并自动注入 PoP 三元组。
///
/// [body] 为原请求体（如 `{'appUserId': appUserId}`）；[post] 负责按 body 发 POST。
/// 流程：
/// 1. 取会话 nonce（上次响应的保存值，取后即清除；没有则新随机）并签名；
/// 2. 若首次用的是保存的旧 nonce 且服务端 401（可能已过期/被消费），
///    清除并以全新随机 nonce 重签重试**一次**；其它 401 不重试；
/// 3. 2xx 响应里带合法 `nonce` 时保存，供下一次会话使用。
/// 请求抛网络异常时旧 nonce 已消费，下次调用自动用新随机。
Future<http.Response> postWithPopSession({
  required String appUserId,
  required Future<http.Response> Function(Map<String, dynamic> body) post,
  Map<String, dynamic> body = const <String, dynamic>{},
  KeyValueStore? store,
}) async {
  final kv = store ?? defaultPopKeyValueStore;
  final signer = await loadOrCreatePopSigner(appUserId, store: kv);
  final devicePubKey = await signer.publicKeyB64();

  Future<http.Response> attempt(String nonce) async {
    final signature = await signer.sign(sessionSignPayload(appUserId, nonce));
    return post(<String, dynamic>{
      ...body,
      'devicePubKey': devicePubKey,
      'popNonce': nonce,
      'popSignature': signature,
    });
  }

  final lease = await _takeSessionNonceLease(appUserId, kv);
  http.Response res;
  try {
    res = await attempt(lease.nonce);
  } catch (_) {
    // 请求失败：旧 nonce 已被消费，确保不残留。
    await clearSessionNonce(appUserId, store: kv);
    rethrow;
  }
  if (res.statusCode == 401 && lease.fromServer) {
    // 保存的旧 nonce 被拒：换全新随机 nonce 重签，仅重试一次。
    await clearSessionNonce(appUserId, store: kv);
    try {
      res = await attempt(generatePopNonce());
    } catch (_) {
      await clearSessionNonce(appUserId, store: kv);
      rethrow;
    }
  }
  await _saveResponseNonce(appUserId, kv, res);
  return res;
}

// ---------------------------------------------------------------------------
// 受保护请求 X-PoP
// ---------------------------------------------------------------------------

/// 一次请求的 X-PoP 证明：头值 `<nonce>.<signatureBase64>`。
class PopRequestProof {
  const PopRequestProof({required this.nonce, required this.signature});

  final String nonce;
  final String signature;

  String get headerValue => '$nonce.$signature';
  Map<String, String> get headers => <String, String>{'X-PoP': headerValue};
}

/// 为一次 HTTP 请求生成全新 nonce 的 X-PoP 证明。
///
/// [pathname] 必须是请求 Uri 的 path（不含 query/hash），例如 `/api/v1/sync/data`。
Future<PopRequestProof> createRequestProof(
  PopSigner signer,
  String method,
  String pathname,
) async {
  final nonce = await signer.nextNonce();
  final signature =
      await signer.sign(requestSignPayload(method, pathname, nonce));
  return PopRequestProof(nonce: nonce, signature: signature);
}

/// 统一入口：按 appUserId 取/建设备密钥，为受保护请求生成 `X-PoP` 头。
///
/// 每次调用新 nonce（不复用）；`pathname` 传请求 Uri 的 `.path`（无 query）。
Future<Map<String, String>> popRequestHeaders({
  required String appUserId,
  required String method,
  required String pathname,
  KeyValueStore? store,
}) async {
  final signer = await loadOrCreatePopSigner(appUserId, store: store);
  final proof = await createRequestProof(signer, method, pathname);
  return proof.headers;
}
