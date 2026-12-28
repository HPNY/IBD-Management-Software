// S5-1d / S5-1g App 端 PoP 纯 Dart 自测：不依赖 platform channel（KeyValueStore 用内存实现）。
//
// 覆盖：RFC 8032 固定向量、密钥生成/持久化/并发单飞、nonce 一次性与轮换、
// 4 个会话调用点三元组注入（AuthSession.mintParseSession / SyncApi.parseSession /
// SyncApi.syncSession / PushApi.pushSession）、401 旧 nonce 重签一次、
// IbdApiClient / SyncApi / PushApi 受保护请求 X-PoP、刷新后重签。
// 末尾一条用例打印 POP_INTEROP_VECTOR（供 Node crypto.verify 跨端验签）。

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ibd_mobile/core/api/api_config.dart';
import 'package:ibd_mobile/core/api/ibd_api_client.dart';
import 'package:ibd_mobile/core/api/push_api.dart';
import 'package:ibd_mobile/core/api/sync_api.dart';
import 'package:ibd_mobile/core/auth/auth_session.dart';
import 'package:ibd_mobile/core/auth/pop_signer.dart';
import 'package:ibd_mobile/core/auth/token_store.dart';

const String _rfcSeed1 =
    '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60';
const String _rfcPub1 =
    'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
const String _rfcSig1 =
    'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555f'
    'b8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b';

const String _rfcSeed2 =
    '4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb';
const String _rfcPub2 =
    '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c';
const String _rfcSig2 =
    '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da'
    '085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00';

final Ed25519 _ed25519 = Ed25519();
final RegExp _nonceRe = RegExp(r'^[A-Za-z0-9_-]{8,128}$');
final RegExp _b64StdRe = RegExp(r'^[A-Za-z0-9+/]+={0,2}$');

List<int> _hex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

Future<bool> _verify(String pubB64, String message, String sigB64) async {
  try {
    final signature = Signature(
      base64Decode(sigB64),
      publicKey: SimplePublicKey(
        base64Decode(pubB64),
        type: KeyPairType.ed25519,
      ),
    );
    return await _ed25519.verify(utf8.encode(message), signature: signature);
  } catch (_) {
    return false;
  }
}

String _sessionJson(
  String appUserId, {
  String nonce = 'ServerNextNonce_000001',
  String accessToken = 'tok-1',
  String scope = 'parse_session',
}) =>
    jsonEncode({
      'accessToken': accessToken,
      'expiresIn': '30m',
      'tokenType': 'Bearer',
      'scope': scope,
      'appUserId': appUserId,
      'nonce': nonce,
    });

/// 断言会话 body 的三元组：字段齐全、公钥 32 字节 base64、nonce 合法、
/// 签名对 `${appUserId}|${popNonce}` 验签通过。返回 popNonce。
Future<String> _expectSessionTriple(
  Map<String, dynamic> body,
  String appUserId,
) async {
  expect(body['appUserId'], appUserId);
  final pub = body['devicePubKey'] as String;
  final nonce = body['popNonce'] as String;
  final sig = body['popSignature'] as String;
  expect(base64Decode(pub).length, 32);
  expect(pub.length, 44);
  expect(pub.endsWith('='), true);
  expect(_nonceRe.hasMatch(nonce), true);
  expect(base64Decode(sig).length, 64);
  expect(await _verify(pub, sessionSignPayload(appUserId, nonce), sig), true);
  return nonce;
}

/// 解析并验证请求头 `X-PoP: <nonce>.<signature>` 对 `METHOD|pathname|nonce` 的签名。
Future<String> _expectXPop(
  http.Request req,
  String expectedPubB64,
  String expectedMethod,
  String expectedPath,
) async {
  expect(req.method, expectedMethod);
  expect(req.url.path, expectedPath);
  final header = req.headers['x-pop'];
  expect(header, isNotNull,
      reason: 'missing X-PoP for ${req.method} ${req.url}');
  final dot = header!.indexOf('.');
  expect(dot, 22, reason: 'nonce prefix must be 22 chars: $header');
  final nonce = header.substring(0, dot);
  final sig = header.substring(dot + 1);
  expect(_nonceRe.hasMatch(nonce), true);
  expect(_b64StdRe.hasMatch(sig), true);
  expect(base64Decode(sig).length, 64);
  expect(req.headers['authorization'], startsWith('Bearer '));
  expect(
    await _verify(expectedPubB64,
        requestSignPayload(expectedMethod, expectedPath, nonce), sig),
    true,
    reason: 'X-PoP signature must cover $expectedMethod|$expectedPath|$nonce',
  );
  return nonce;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RFC 8032 固定向量（Ed25519 确定性签名）', () {
    test('TEST 1：空消息', () async {
      final signer = await PopSigner.fromSeed('rfc1', _hex(_rfcSeed1));
      expect(await signer.publicKeyB64(), base64Encode(_hex(_rfcPub1)));
      expect(base64Encode(_hex(_rfcPub1)).length, 44);
      expect(await signer.sign(''), base64Encode(_hex(_rfcSig1)));
      expect(
          await _verify(
              base64Encode(_hex(_rfcPub1)), '', base64Encode(_hex(_rfcSig1))),
          true);
    });

    test('TEST 2：单字节消息 0x72（UTF-8 "r"）', () async {
      final signer = await PopSigner.fromSeed('rfc2', _hex(_rfcSeed2));
      expect(await signer.publicKeyB64(), base64Encode(_hex(_rfcPub2)));
      expect(await signer.sign('r'), base64Encode(_hex(_rfcSig2)));
    });

    test('同一 seed 两次实例、两次签名结果一致（确定性）', () async {
      final a = await PopSigner.fromSeed('same', _hex(_rfcSeed1));
      final b = await PopSigner.fromSeed('other-label', _hex(_rfcSeed1));
      expect(await a.publicKeyB64(), await b.publicKeyB64());
      expect(await a.sign('hello'), await a.sign('hello'));
      expect(await a.sign('hello'), await b.sign('hello'));
    });
  });

  group('密钥生成 / 签名 / 验签负例', () {
    test('生成密钥对：裸公钥 32 字节→44 字符；签名 64 字节→88 字符；验签', () async {
      final store = MemoryKeyValueStore();
      final signer =
          await loadOrCreatePopSigner('app-user-keygen-1', store: store);
      final pub = await signer.publicKeyB64();
      expect(pub.length, 44);
      expect(base64Decode(pub).length, 32);
      expect(pub.endsWith('='), true);
      expect(pub.contains('\n'), false);
      expect(_b64StdRe.hasMatch(pub), true);

      const message = 'app-user-keygen-1|SomeNonce_abcdefghijk';
      final sig = await signer.sign(message);
      expect(sig.length, 88);
      expect(base64Decode(sig).length, 64);
      expect(_b64StdRe.hasMatch(sig), true);
      expect(sig.endsWith('=='), true);
      expect(await _verify(pub, message, sig), true);

      // 篡改消息 → 验签失败。
      expect(await _verify(pub, message, sig), true);
      expect(await _verify(pub, '$message!', sig), false);
      expect(await _verify(pub, 'tampered', sig), false);
      // 篡改签名字节 → 验签失败。
      final tampered = base64Decode(sig);
      tampered[0] ^= 0x01;
      expect(await _verify(pub, message, base64Encode(tampered)), false);
      // 换 seed（另一把密钥）验签失败。
      final other =
          await loadOrCreatePopSigner('app-user-keygen-2', store: store);
      final otherPub = await other.publicKeyB64();
      expect(otherPub, isNot(pub));
      expect(await _verify(otherPub, message, sig), false);
      // 非 ASCII UTF-8 消息也可验签。
      const utf8Message = '患者|nonce-测试✓';
      final utf8Sig = await signer.sign(utf8Message);
      expect(await _verify(pub, utf8Message, utf8Sig), true);
    });
  });

  group('持久化（同一 appUserId 同一把钥）', () {
    test('两次 loadOrCreate 同公钥；模拟重启（新 store 同数据）仍同公钥', () async {
      final store = MemoryKeyValueStore();
      final first =
          await loadOrCreatePopSigner('app-user-persist-1', store: store);
      final second =
          await loadOrCreatePopSigner('app-user-persist-1', store: store);
      expect(await second.publicKeyB64(), await first.publicKeyB64());
      expect(identical(first, second), true, reason: '进程内应命中单飞缓存');

      // 模拟 App 重启：内存内容不变，新的 KeyValueStore 实例/新的缓存。
      final restartedStore =
          MemoryKeyValueStore(Map<String, String>.of(store.values));
      final reloaded = await loadOrCreatePopSigner('app-user-persist-1',
          store: restartedStore);
      expect(identical(reloaded, first), false);
      expect(await reloaded.publicKeyB64(), await first.publicKeyB64());
      expect(await reloaded.sign('same-message'),
          await first.sign('same-message'));
    });

    test(
        '存储 key 为 ibd_pop_priv_v1_<appUserId>，内容为 32 字节 seed 的 standard base64',
        () async {
      final store = MemoryKeyValueStore();
      final signer =
          await loadOrCreatePopSigner('app-user-persist-2', store: store);
      const key = 'ibd_pop_priv_v1_app-user-persist-2';
      expect(popPrivateKeyStorageKey('app-user-persist-2'), key);
      final stored = store.values[key];
      expect(stored, isNotNull);
      expect(stored!.length, 44);
      expect(RegExp(r'^[A-Za-z0-9+/]{43}=$').hasMatch(stored), true);
      expect(base64Encode(base64Decode(stored)), stored);
      final seed = base64Decode(stored);
      expect(seed.length, 32);
      // 存储的值就是能还原出同一公钥的 seed（base64，不是明文/乱码）。
      final fromStored = await PopSigner.fromSeed('app-user-persist-2', seed);
      expect(await fromStored.publicKeyB64(), await signer.publicKeyB64());
      // 明文消息不出现在存储值里。
      expect(stored.contains('app-user-persist-2'), false);
    });

    test('不同 appUserId 用不同密钥与不同存储 key', () async {
      final store = MemoryKeyValueStore();
      final a = await loadOrCreatePopSigner('app-user-a', store: store);
      final b = await loadOrCreatePopSigner('app-user-b', store: store);
      expect(await a.publicKeyB64(), isNot(await b.publicKeyB64()));
      expect(store.values.containsKey('ibd_pop_priv_v1_app-user-a'), true);
      expect(store.values.containsKey('ibd_pop_priv_v1_app-user-b'), true);
      expect(store.values['ibd_pop_priv_v1_app-user-a'],
          isNot(store.values['ibd_pop_priv_v1_app-user-b']));
    });

    test('并发首次加载单飞：同一 appUserId 只得一把钥', () async {
      final store = MemoryKeyValueStore();
      final results = await Future.wait([
        loadOrCreatePopSigner('app-user-race', store: store),
        loadOrCreatePopSigner('app-user-race', store: store),
        loadOrCreatePopSigner('app-user-race', store: store),
      ]);
      final pub = await results[0].publicKeyB64();
      expect(await results[1].publicKeyB64(), pub);
      expect(await results[2].publicKeyB64(), pub);
      expect(store.values.keys.where((k) => k.startsWith('ibd_pop_priv_v1_')),
          ['ibd_pop_priv_v1_app-user-race']);
      final restarted =
          MemoryKeyValueStore(Map<String, String>.of(store.values));
      expect(
          await (await loadOrCreatePopSigner('app-user-race', store: restarted))
              .publicKeyB64(),
          pub);
    });

    test('损坏的已存 seed 报错而不静默换钥（避免 409）', () async {
      final store = MemoryKeyValueStore(
          {'ibd_pop_priv_v1_app-user-corrupt': 'not-base64!!'});
      await expectLater(
        loadOrCreatePopSigner('app-user-corrupt', store: store),
        throwsA(isA<StateError>()),
      );
      final store2 = MemoryKeyValueStore({
        'ibd_pop_priv_v1_app-user-short': base64Encode([1, 2, 3])
      });
      await expectLater(
        loadOrCreatePopSigner('app-user-short', store: store2),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('nonce 生成与会话 nonce 一次性管理', () {
    test('generatePopNonce：22 字符 [A-Za-z0-9_-]，两次不同', () async {
      final a = generatePopNonce();
      final b = generatePopNonce();
      expect(a.length, 22);
      expect(b.length, 22);
      expect(_nonceRe.hasMatch(a), true);
      expect(_nonceRe.hasMatch(b), true);
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(a), true);
      expect(a.contains('='), false);
      expect(a, isNot(b));
      final seen = <String>{for (var i = 0; i < 100; i++) generatePopNonce()};
      expect(seen.length, 100);
      final signer = await PopSigner.fromSeed('nonce-test', _hex(_rfcSeed1));
      final n1 = await signer.nextNonce();
      final n2 = await signer.nextNonce();
      expect(_nonceRe.hasMatch(n1), true);
      expect(n1, isNot(n2));
    });

    test('签名原文格式：会话 appUserId|nonce，请求 METHOD|pathname|nonce', () {
      expect(sessionSignPayload('u-1', 'n-1'), 'u-1|n-1');
      expect(
          requestSignPayload('get', '/api/v1/labs', 'n'), 'GET|/api/v1/labs|n');
      expect(requestSignPayload('Delete', '/api/v1/sync/ciphertexts', 'x'),
          'DELETE|/api/v1/sync/ciphertexts|x');
    });

    test('takeSessionNonce：优先保存值且取用即清除；无保存/清除后为新随机', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-user-nonce-1';
      final key = popSessionNonceStorageKey(uid);
      expect(key, 'ibd_pop_session_nonce_v1_app-user-nonce-1');
      final fresh1 = await takeSessionNonce(uid, store: store);
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(fresh1), true);
      expect(store.values.containsKey(key), false);
      final fresh2 = await takeSessionNonce(uid, store: store);
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(fresh2), true);
      expect(fresh2, isNot(fresh1));

      const serverNonce = 'ServerNonce_FromResp_01';
      expect(await rememberServerNonce(uid, serverNonce, store: store), true);
      expect(store.values[key], serverNonce);
      expect(await takeSessionNonce(uid, store: store), serverNonce);
      expect(store.values.containsKey(key), false, reason: '取用后必须立即清除');
      final afterConsume = await takeSessionNonce(uid, store: store);
      expect(afterConsume, isNot(serverNonce));
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(afterConsume), true);

      // 失败/401 清空路径。
      await rememberServerNonce(uid, 'ServerNonce_ToBeCleared1', store: store);
      await clearSessionNonce(uid, store: store);
      expect(store.values.containsKey(key), false);
      final afterClear = await takeSessionNonce(uid, store: store);
      expect(afterClear, isNot('ServerNonce_ToBeCleared1'));

      // 非法保存值不写入；无效已存值被清除并回落新随机。
      expect(await rememberServerNonce(uid, 'bad nonce!', store: store), false);
      expect(store.values.containsKey(key), false);
      store.values[key] = 'bad nonce!';
      final randomAfterBad = await takeSessionNonce(uid, store: store);
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(randomAfterBad), true);
      expect(store.values.containsKey(key), false);
    });
  });

  group('会话注入：AuthSession.mintParseSession', () {
    test('body 含三字段且验签通过；响应 nonce 被保存并在下一次使用', () async {
      final store = MemoryKeyValueStore();
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/api/v1/auth/parse-session');
        expect(req.headers['content-type'], startsWith('application/json'));
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          _sessionJson('app-session-1',
              nonce: 'ServerNonce_AfterFirst1', scope: 'parse_session'),
          200,
        );
      });

      final session = await AuthSession.mintParseSession(
        'app-session-1',
        popStore: store,
        client: client,
      );
      expect(bodies.length, 1);
      final first = bodies.single;
      final nonce1 = await _expectSessionTriple(first, 'app-session-1');
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(nonce1), true);
      expect(nonce1, isNot('ServerNonce_AfterFirst1'));
      expect(session.accessToken, 'tok-1');
      expect(session.tokens?.userId, 'app-session-1');
      expect(session.isLoggedIn, true);
      final pub = first['devicePubKey'] as String;
      expect(store.values[popSessionNonceStorageKey('app-session-1')],
          'ServerNonce_AfterFirst1');

      final bodies2 = <Map<String, dynamic>>[];
      final client2 = MockClient((req) async {
        bodies2.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          _sessionJson('app-session-1', nonce: 'ServerNonce_AfterSecond2'),
          200,
        );
      });
      await AuthSession.mintParseSession('app-session-1',
          popStore: store, client: client2);
      expect(bodies2.length, 1);
      final second = bodies2.single;
      expect(second['popNonce'], 'ServerNonce_AfterFirst1',
          reason: '第二次会话优先使用上一次响应保存的 nonce');
      expect(second['devicePubKey'], pub, reason: '同一 appUserId 必须复用同一把设备密钥');
      expect(
          await _verify(pub, 'app-session-1|ServerNonce_AfterFirst1',
              second['popSignature'] as String),
          true);
      expect(store.values[popSessionNonceStorageKey('app-session-1')],
          'ServerNonce_AfterSecond2');
      // 响应里的 nonce 与被签的 nonce 不同（服务端下发的是下一次可用值）。
      expect(nonce1, isNot(second['popNonce']));
    });

    test('保存的旧 nonce 被 401 拒绝 → 清除并用全新随机 nonce 重签，仅重试一次', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-session-replay-1';
      const oldNonce = 'OldServerNonce_000000001';
      expect(await rememberServerNonce(uid, oldNonce, store: store), true);
      final bodies = <Map<String, dynamic>>[];
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        if (calls == 1) {
          return http.Response(
              '{"message":"invalid device proof-of-possession"}', 401);
        }
        return http.Response(
            _sessionJson(uid, nonce: 'ServerNonce_AfterRetry01'), 200);
      });
      final session = await AuthSession.mintParseSession(uid,
          popStore: store, client: client);
      expect(calls, 2);
      expect(bodies.length, 2);
      expect(bodies[0]['popNonce'], oldNonce);
      expect(bodies[1]['popNonce'], isNot(oldNonce));
      expect(
          RegExp(r'^[A-Za-z0-9_-]{22}$')
              .hasMatch(bodies[1]['popNonce'] as String),
          true);
      expect(bodies[1]['popNonce'], isNot('ServerNonce_AfterRetry01'));
      // 两次都带完整三元组且签名各自匹配自己的 nonce、同一把钥。
      expect(await _expectSessionTriple(bodies[0], uid), oldNonce);
      final retriedNonce = await _expectSessionTriple(bodies[1], uid);
      expect(bodies[1]['devicePubKey'], bodies[0]['devicePubKey']);
      expect(retriedNonce, bodies[1]['popNonce']);
      expect(session.accessToken, 'tok-1');
      expect(store.values[popSessionNonceStorageKey(uid)],
          'ServerNonce_AfterRetry01');
    });

    test('首次即新随机 nonce 的 401 不重试；失败不保存 nonce', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-session-fresh-401';
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(
            '{"message":"invalid device proof-of-possession"}', 401);
      });
      await expectLater(
        AuthSession.mintParseSession(uid, popStore: store, client: client),
        throwsA(isA<Exception>()),
      );
      expect(calls, 1, reason: '非保存旧 nonce 的 401 不得重试');
      expect(store.values.containsKey(popSessionNonceStorageKey(uid)), false);
    });

    test('保存的旧 nonce 重试后仍 401：总共只尝试 2 次并清空 nonce', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-session-retry-401';
      await rememberServerNonce(uid, 'OldServerNonce_000000003', store: store);
      var calls = 0;
      final nonces = <String>[];
      final client = MockClient((req) async {
        calls++;
        nonces.add((jsonDecode(req.body) as Map<String, dynamic>)['popNonce']
            as String);
        return http.Response('{}', 401);
      });
      await expectLater(
        AuthSession.mintParseSession(uid, popStore: store, client: client),
        throwsA(isA<Exception>()),
      );
      expect(calls, 2);
      expect(nonces[0], 'OldServerNonce_000000003');
      expect(nonces[1], isNot(nonces[0]));
      expect(store.values.containsKey(popSessionNonceStorageKey(uid)), false);
    });

    test('网络异常：已消费的旧 nonce 不残留，下次调用用新随机', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-session-netfail-1';
      await rememberServerNonce(uid, 'OldServerNonce_000000004', store: store);
      var calls = 0;
      final used = <String>[];
      final client = MockClient((req) async {
        calls++;
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        used.add(body['popNonce'] as String);
        await _expectSessionTriple(body, uid);
        throw http.ClientException('network down');
      });
      await expectLater(
        AuthSession.mintParseSession(uid, popStore: store, client: client),
        throwsA(isA<http.ClientException>()),
      );
      expect(calls, 1);
      expect(used.single, 'OldServerNonce_000000004');
      expect(store.values.containsKey(popSessionNonceStorageKey(uid)), false);
      final next = await takeSessionNonce(uid, store: store);
      expect(next, isNot('OldServerNonce_000000004'));
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(next), true);
    });

    test('响应无 nonce / 非 JSON 时仍保留原有 accessToken 解析路径', () async {
      final store = MemoryKeyValueStore();
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({'accessToken': 'tok-no-nonce', 'refreshToken': 'r'}),
          200,
        );
      });
      final session = await AuthSession.mintParseSession('app-session-no-nonce',
          popStore: store, client: client);
      expect(session.accessToken, 'tok-no-nonce');
      expect(
          store.values
              .containsKey(popSessionNonceStorageKey('app-session-no-nonce')),
          false);
    });
  });

  group('会话注入：SyncApi.parseSession / syncSession', () {
    test('parseSession 与 syncSession 的 body 均含三元组；nonce 轮换并保存响应 nonce',
        () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-sync-session-1';
      final bodies = <Map<String, dynamic>>[];
      final paths = <String>[];
      final responses = <String>[
        'ServerNonce_ParseSession1',
        'ServerNonce_SyncSession01',
      ];
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        paths.add(req.url.path);
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
            _sessionJson(uid, nonce: responses.removeAt(0)), 200);
      });
      final api = SyncApi(ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client, popStore: store);
      final parseJson = await api.parseSession(uid);
      expect(parseJson['accessToken'], 'tok-1');
      expect(parseJson['nonce'], 'ServerNonce_ParseSession1');
      final syncJson = await SyncApi(
              ApiConfig(baseUrl: 'http://localhost:3000'),
              client: client,
              popStore: store)
          .syncSession(uid);
      expect(syncJson['tokenType'], 'Bearer');
      expect(
          paths, ['/api/v1/auth/parse-session', '/api/v1/auth/sync-session']);
      expect(bodies.length, 2);
      final nonceA = await _expectSessionTriple(bodies[0], uid);
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(nonceA), true);
      expect(bodies[1]['popNonce'], 'ServerNonce_ParseSession1');
      expect(bodies[1]['devicePubKey'], bodies[0]['devicePubKey']);
      expect(
          await _verify(
              bodies[1]['devicePubKey'] as String,
              sessionSignPayload(uid, 'ServerNonce_ParseSession1'),
              bodies[1]['popSignature'] as String),
          true);
      expect(store.values[popSessionNonceStorageKey(uid)],
          'ServerNonce_SyncSession01');
    });

    test('parseSession 保存的旧 nonce 401 → 重签重试一次（SyncApi 路径）', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-sync-replay-1';
      await rememberServerNonce(uid, 'OldSyncNonce_00000000001', store: store);
      final bodies = <Map<String, dynamic>>[];
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        if (calls == 1) return http.Response('{}', 401);
        return http.Response(
            _sessionJson(uid, nonce: 'ServerNonce_SyncRetry0001'), 200);
      });
      final api = SyncApi(ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client, popStore: store);
      final json = await api.parseSession(uid);
      expect(json['accessToken'], 'tok-1');
      expect(calls, 2);
      expect(bodies[0]['popNonce'], 'OldSyncNonce_00000000001');
      expect(bodies[1]['popNonce'], isNot(bodies[0]['popNonce']));
      await _expectSessionTriple(bodies[1], uid);
      expect(store.values[popSessionNonceStorageKey(uid)],
          'ServerNonce_SyncRetry0001');
    });
  });

  group('会话注入：PushApi.pushSession', () {
    test('push-session body 含三元组；顺序调用时使用上次响应 nonce', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-push-session-1';
      final bodies = <Map<String, dynamic>>[];
      final paths = <String>[];
      final nonces = <String>[
        'ServerNonce_PushSession001',
        'ServerNonce_PushSession002',
      ];
      final client = MockClient((req) async {
        paths.add(req.url.path);
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          _sessionJson(uid, nonce: nonces.removeAt(0), scope: 'push_register'),
          200,
        );
      });
      final api = PushApi(ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client, popStore: store);
      final first = await api.pushSession(uid);
      expect(first['accessToken'], 'tok-1');
      expect(first['scope'], 'push_register');
      final second = await api.pushSession(uid);
      expect(second['accessToken'], 'tok-1');
      expect(paths, ['/api/v1/auth/push-session', '/api/v1/auth/push-session']);
      final nonceFirst = await _expectSessionTriple(bodies[0], uid);
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(nonceFirst), true);
      expect(bodies[1]['popNonce'], 'ServerNonce_PushSession001');
      expect(bodies[1]['devicePubKey'], bodies[0]['devicePubKey']);
      expect(
          await _verify(
              bodies[1]['devicePubKey'] as String,
              '$uid|ServerNonce_PushSession001',
              bodies[1]['popSignature'] as String),
          true);
      expect(store.values[popSessionNonceStorageKey(uid)],
          'ServerNonce_PushSession002');
    });

    test('pushSession 响应 401（新随机 nonce）抛出且仅请求一次', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-push-401-1';
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response('{}', 401);
      });
      final api = PushApi(ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client, popStore: store);
      await expectLater(api.pushSession(uid), throwsA(isA<Exception>()));
      expect(calls, 1);
    });
  });

  group('请求级 X-PoP：纯函数与 IbdApiClient', () {
    test('createRequestProof：头值 nonce.sig；载荷绑定 METHOD|pathname|nonce',
        () async {
      final signer =
          await PopSigner.fromSeed('app-req-pure-1', _hex(_rfcSeed1));
      final pub = await signer.publicKeyB64();
      final proof =
          await createRequestProof(signer, 'get', '/api/v1/sync/ciphertexts');
      expect(RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(proof.nonce), true);
      expect(proof.headerValue, '${proof.nonce}.${proof.signature}');
      expect(proof.headers, {'X-PoP': proof.headerValue});
      expect(requestSignPayload('get', '/api/v1/sync/ciphertexts', proof.nonce),
          'GET|/api/v1/sync/ciphertexts|${proof.nonce}');
      expect(
          await _verify(pub, 'GET|/api/v1/sync/ciphertexts|${proof.nonce}',
              proof.signature),
          true);
      // 换方法/换路径/换 nonce 均验签失败。
      expect(
          await _verify(pub, 'POST|/api/v1/sync/ciphertexts|${proof.nonce}',
              proof.signature),
          false);
      expect(
          await _verify(pub, 'GET|/api/v1/sync/ciphertext|${proof.nonce}',
              proof.signature),
          false);
      expect(
          await _verify(
              pub, 'GET|/api/v1/sync/ciphertexts|othernonce', proof.signature),
          false);
      final proof2 =
          await createRequestProof(signer, 'get', '/api/v1/sync/ciphertexts');
      expect(proof2.nonce, isNot(proof.nonce), reason: '每次请求新 nonce');
    });

    test('popRequestHeaders：按 appUserId 取/建持久化密钥并返回 X-PoP', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-req-helper-1';
      final headers = await popRequestHeaders(
        appUserId: uid,
        method: 'GET',
        pathname: '/api/v1/labs',
        store: store,
      );
      expect(headers.keys, ['X-PoP']);
      final signer = await loadOrCreatePopSigner(uid, store: store);
      final pub = await signer.publicKeyB64();
      final h = headers['X-PoP']!;
      final dot = h.indexOf('.');
      final nonce = h.substring(0, dot);
      final sig = h.substring(dot + 1);
      expect(await _verify(pub, 'GET|/api/v1/labs|$nonce', sig), true);
      final headers2 = await popRequestHeaders(
        appUserId: uid,
        method: 'GET',
        pathname: '/api/v1/labs',
        store: store,
      );
      final h2 = headers2['X-PoP']!;
      expect(h2.substring(0, h2.indexOf('.')), isNot(nonce),
          reason: '不同请求不得复用 nonce');
    });

    test('IbdApiClient：POST/GET/PATCH/DELETE 均附带 X-PoP；query 不参与签名；每次新 nonce',
        () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-api-client-1';
      const token = 'session-jwt-with-pop';
      final signer = await loadOrCreatePopSigner(uid, store: store);
      final pub = await signer.publicKeyB64();
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.method == 'DELETE') return http.Response('', 204);
        if (req.url.path == '/api/v1/medications/timeline') {
          return http.Response('{}', 200);
        }
        return http.Response('{}', 200);
      });
      final session =
          AuthSession.parseSession(token, uid, popStore: store, client: client);
      final api = IbdApiClient(
          ApiConfig(baseUrl: 'http://localhost:3000'), session,
          client: client);
      await api.createMedication({'drugKey': 'mesalazine'}); // POST
      await api.medicationTimeline(); // GET
      await api.updateMedication('med-1', {'dose': '2g'}); // PATCH
      await api.deleteObject('obj/with?weird#frag'); // DELETE + query
      expect(requests.map((r) => r.method).toList(),
          ['POST', 'GET', 'PATCH', 'DELETE']);
      final expectedPaths = [
        '/api/v1/medications',
        '/api/v1/medications/timeline',
        '/api/v1/medications/med-1',
        '/api/v1/files/object',
      ];
      final nonces = <String>[];
      for (var i = 0; i < requests.length; i++) {
        final req = requests[i];
        expect(req.headers['authorization'], 'Bearer $token');
        final nonce = await _expectXPop(req, pub, req.method, expectedPaths[i]);
        nonces.add(nonce);
      }
      expect(nonces.toSet().length, requests.length, reason: '每个请求都必须用新 nonce');
      // DELETE 的 query 不参与签名：签名仅覆盖 uri.path。
      expect(requests[3].url.query, contains('objectKey='));
      expect(requests[3].url.query.contains('weird'), true);
      // POST 仍保留 content-type: application/json。
      expect(requests[0].headers['content-type'], 'application/json');
      // 签名用的是同一把持久化密钥（A）——重启/新建 session 后读回同钥。
      final restarted = MemoryKeyValueStore(Map.of(store.values));
      final again = await loadOrCreatePopSigner(uid, store: restarted);
      expect(await again.publicKeyB64(), pub);
      api.dispose();
    });

    test('带 accessToken=空 的会话：不带 Authorization 也不带 X-PoP，不生成密钥', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        return http.Response('{}', 200);
      });
      final session = AuthSession.parseSession('', 'app-api-anon-1',
          popStore: store, client: client);
      final api = IbdApiClient(
          ApiConfig(baseUrl: 'http://localhost:3000'), session,
          client: client);
      await api.medicationTimeline();
      expect(requests.length, 1);
      expect(requests.single.headers.containsKey('authorization'), false);
      expect(requests.single.headers.containsKey('x-pop'), false);
      expect(store.values.isEmpty, true, reason: '无 token 不应为匿名请求创建/注册密钥');
      api.dispose();
    });

    test('无 token 的 AuthSession：authHeadersFor 返回空；authHeaders 旧形态仍只有 Bearer',
        () async {
      final store = MemoryKeyValueStore();
      final emptySession = AuthSession.parseSession('', 'app-api-none-1',
          popStore: store,
          client: MockClient((req) async => http.Response('{}', 200)));
      expect(await emptySession.authHeadersFor('GET', '/api/v1/labs'), isEmpty);
      final idleSession = AuthSession(ApiConfig.dev(), TokenStore(),
          popStore: store,
          client: MockClient((req) async => http.Response('{}', 200)));
      expect(await idleSession.authHeadersFor('GET', '/api/v1/labs'), isEmpty);
      expect(store.values.isEmpty, true);
      final withToken = AuthSession.parseSession('t-1', 'app-api-none-2',
          popStore: store,
          client: MockClient((req) async => http.Response('{}', 200)));
      expect(withToken.authHeaders(), {'authorization': 'Bearer t-1'});
    });

    test('401 → tryRefresh 成功 → 重新签名（新 nonce、新 token）', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-api-refresh-1';
      final signer = await loadOrCreatePopSigner(uid, store: store);
      final pub = await signer.publicKeyB64();
      final requests = <http.Request>[];
      var labsCalls = 0;
      final client = MockClient((req) async {
        requests.add(req);
        if (req.url.path == '/api/v1/auth/refresh') {
          return http.Response(
            jsonEncode({
              'accessToken': 'tok-refreshed',
              'refreshToken': 'refresh-2',
              'user': {'id': uid, 'phone': '13800000000'},
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/labs') {
          labsCalls++;
          if (labsCalls == 1) {
            return http.Response('{"message":"expired"}', 401);
          }
          return http.Response('[]', 200);
        }
        return http.Response('{}', 404);
      });
      final session = AuthSession.parseSession('tok-old', uid,
          popStore: store, client: client, tokenStore: _MemoryTokenStore());
      final api = IbdApiClient(
          ApiConfig(baseUrl: 'http://localhost:3000'), session,
          client: client);
      final labs = await api.listLabs();
      expect(labs, isEmpty);
      expect(session.accessToken, 'tok-refreshed');
      final labsReqs =
          requests.where((r) => r.url.path == '/api/v1/labs').toList();
      expect(labsReqs.length, 2);
      final refreshReqs =
          requests.where((r) => r.url.path == '/api/v1/auth/refresh').toList();
      expect(refreshReqs.length, 1);
      expect(refreshReqs.single.headers.containsKey('x-pop'), false,
          reason: 'refresh 不是带 Bearer 的受保护业务请求，不签 X-PoP');
      expect(refreshReqs.single.headers.containsKey('authorization'), false);
      expect(labsReqs[0].headers['authorization'], 'Bearer tok-old');
      expect(labsReqs[1].headers['authorization'], 'Bearer tok-refreshed');
      final nonce1 = await _expectXPop(labsReqs[0], pub, 'GET', '/api/v1/labs');
      final nonce2 = await _expectXPop(labsReqs[1], pub, 'GET', '/api/v1/labs');
      expect(nonce2, isNot(nonce1), reason: '刷新后的重试必须重新生成 nonce/签名');
      api.dispose();
    });

    test('401 → refresh 失败时保持原有错误语义：返回 401 不额外重签', () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-api-refresh-fail';
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.url.path == '/api/v1/auth/refresh') {
          return http.Response('{"message":"refresh revoked"}', 401);
        }
        return http.Response('{"message":"unauthorized"}', 401);
      });
      final session = AuthSession.parseSession('tok-old', uid,
          popStore: store, client: client, tokenStore: _MemoryTokenStore());
      final api = IbdApiClient(
          ApiConfig(baseUrl: 'http://localhost:3000'), session,
          client: client);
      await expectLater(
        api.listLabs(),
        throwsA(isA<IbdApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)),
      );
      expect(requests.where((r) => r.url.path == '/api/v1/labs').length, 1);
      expect(requests.where((r) => r.url.path == '/api/v1/auth/refresh').length,
          1);
      expect(session.isLoggedIn, false);
      api.dispose();
    });
  });

  group('请求级 X-PoP：SyncApi / PushApi 受保护请求', () {
    test('SyncApi.putCipher / listCipher / wipe：三方法均带 X-PoP，GET query 不参与签名',
        () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-sync-protected-1';
      const token = 'sync-session-jwt';
      final signer = await loadOrCreatePopSigner(uid, store: store);
      final pub = await signer.publicKeyB64();
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.method == 'GET') return http.Response('[]', 200);
        return http.Response('{}', 200);
      });
      final config = ApiConfig(baseUrl: 'http://localhost:3000');
      final api = SyncApi(config, client: client, popStore: store);
      await api.putCipher(
        token: token,
        appUserId: uid,
        dataType: 'full',
        cipher: 'Y2lwaGVy',
        nonce: 'bm9uY2U=',
        mac: 'bWFj',
        salt: 'c2FsdA==',
        clientUpdatedAt: '2026-12-23T00:00:00.000Z',
        version: 7,
      );
      final list = await api.listCipher(token: token, appUserId: uid);
      expect(list, isEmpty);
      await api.wipe(token: token, appUserId: uid);
      expect(requests.map((r) => r.method).toList(), ['POST', 'GET', 'DELETE']);
      expect(requests[0].url.path, '/api/v1/sync/ciphertext');
      expect(requests[1].url.path, '/api/v1/sync/ciphertexts');
      expect(requests[1].url.queryParameters['appUserId'], uid);
      expect(requests[2].url.path, '/api/v1/sync/ciphertexts');
      expect(requests[2].url.queryParameters['appUserId'], uid);
      expect(requests[0].headers['content-type'], 'application/json');
      final body = jsonDecode(requests[0].body) as Map<String, dynamic>;
      expect(body['appUserId'], uid);
      expect(body['dataType'], 'full');
      expect(body['kdfSalt'], 'c2FsdA==');
      expect(body['version'], 7);
      final nonces = <String>[];
      for (final req in requests) {
        expect(req.headers['authorization'], 'Bearer $token');
        nonces.add(await _expectXPop(req, pub, req.method, req.url.path));
      }
      expect(nonces.toSet().length, 3, reason: '每个受保护请求新 nonce');
    });

    test('PushApi.registerDevice / unregisterDevice / notifyGeneric：均带 X-PoP',
        () async {
      final store = MemoryKeyValueStore();
      const uid = 'app-push-protected-1';
      const token = 'push-session-jwt';
      final signer = await loadOrCreatePopSigner(uid, store: store);
      final pub = await signer.publicKeyB64();
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.method == 'DELETE') return http.Response('', 200);
        if (req.url.path == '/api/v1/push/notify') {
          return http.Response('{"dryRun":true}', 200);
        }
        return http.Response('{}', 200);
      });
      final api = PushApi(ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client, popStore: store);
      await api.registerDevice(
          token: 'fcm-token-1',
          appUserId: uid,
          accessToken: token,
          platform: 'android');
      await api.unregisterDevice(
          appUserId: uid, accessToken: token, token: 'fcm-token-1');
      final notify = await api.notifyGeneric(
          appUserId: uid, accessToken: token, kind: 'system');
      expect(notify['dryRun'], true);
      expect(
          requests.map((r) => r.method).toList(), ['POST', 'DELETE', 'POST']);
      expect(requests[0].url.path, '/api/v1/push/devices');
      expect(requests[1].url.path, '/api/v1/push/devices');
      expect(requests[1].url.queryParameters['appUserId'], uid);
      expect(requests[1].url.queryParameters['token'], 'fcm-token-1');
      expect(requests[2].url.path, '/api/v1/push/notify');
      expect(requests[0].headers['content-type'], 'application/json');
      expect(requests[1].headers['content-type'], 'application/json');
      final registerBody = jsonDecode(requests[0].body) as Map<String, dynamic>;
      expect(registerBody['token'], 'fcm-token-1');
      expect(registerBody['platform'], 'android');
      final unregisterBody =
          jsonDecode(requests[1].body) as Map<String, dynamic>;
      expect(unregisterBody['appUserId'], uid);
      expect(unregisterBody['token'], 'fcm-token-1');
      final nonces = <String>[];
      for (final req in requests) {
        expect(req.headers['authorization'], 'Bearer $token');
        nonces.add(await _expectXPop(req, pub, req.method, req.url.path));
      }
      expect(nonces.toSet().length, 3, reason: '每个受保护请求新 nonce');
    });

    test('SyncApi.token 为空时不带 Authorization/X-PoP', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        return http.Response('[]', 200);
      });
      final api = SyncApi(ApiConfig(baseUrl: 'http://localhost:3000'),
          client: client, popStore: store);
      await api.listCipher(token: '', appUserId: 'app-sync-empty-token');
      expect(requests.single.headers.containsKey('authorization'), false);
      expect(requests.single.headers.containsKey('x-pop'), false);
      expect(store.values.isEmpty, true);
    });
  });

  group('跨端互验输出（供 Node crypto.verify）', () {
    test('打印 POP_INTEROP_VECTOR：RFC 向量 + 会话签名 + 请求签名', () async {
      final signer =
          await PopSigner.fromSeed('pop-interop-user', _hex(_rfcSeed1));
      final pub = await signer.publicKeyB64();
      final rfc2 = await PopSigner.fromSeed('rfc2', _hex(_rfcSeed2));
      const nonce = 'AAAAAAAAAAAAAAAAAAAAAA'; // 22 字符，固定用于可复现的互验向量
      final sessionMsg = sessionSignPayload('pop-interop-user', nonce);
      final requestMsg =
          requestSignPayload('GET', '/api/v1/sync/ciphertexts', nonce);
      final vectors = <Map<String, String>>[
        {
          'name': 'rfc8032-test1-empty',
          'pub': pub,
          'message': '',
          'signature': await signer.sign(''),
        },
        {
          'name': 'rfc8032-test2-r',
          'pub': await rfc2.publicKeyB64(),
          'message': 'r',
          'signature': await rfc2.sign('r'),
        },
        {
          'name': 'session-pop-interop-user',
          'pub': pub,
          'message': sessionMsg,
          'signature': await signer.sign(sessionMsg),
        },
        {
          'name': 'request-GET-sync-ciphertexts',
          'pub': pub,
          'message': requestMsg,
          'signature': await signer.sign(requestMsg),
        },
      ];
      for (final v in vectors) {
        expect(await _verify(v['pub']!, v['message']!, v['signature']!), true,
            reason: 'local verify failed for ${v['name']}');
      }
      // ignore: avoid_print
      print('POP_INTEROP_VECTOR=${jsonEncode(vectors)}');
    });
  });
}

/// 刷新/登出路径的内存 TokenStore：不触碰 flutter_secure_storage platform channel。
class _MemoryTokenStore extends TokenStore {
  AuthTokens? saved;

  @override
  Future<AuthTokens?> load() async => saved;

  @override
  Future<void> save(AuthTokens tokens) async {
    saved = tokens;
  }

  @override
  Future<void> clear() async {
    saved = null;
  }
}
