// [pop-restore] 跨设备云恢复：PoP 异钥 409 的受限旧协议降级回归测试。
//
// 约束：仅恢复路径、仅服务端明确的 PoP 异钥 409、仅重试一次 legacy 会话；
// 其他错误/网络异常不降级；正常 syncSession/同步请求继续带 PoP。
// 全部用 MockClient + MemoryKeyValueStore，不触真实网络或平台存储。

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ibd_mobile/core/api/api_config.dart';
import 'package:ibd_mobile/core/api/sync_api.dart';
import 'package:ibd_mobile/core/auth/auth_session.dart';
import 'package:ibd_mobile/core/auth/pop_signer.dart';
import 'package:ibd_mobile/core/auth/token_store.dart';
import 'package:ibd_mobile/core/backup/backup_service.dart';
import 'package:ibd_mobile/core/diagnostics/diagnostics_prefs.dart';
import 'package:ibd_mobile/core/i18n/app_locale.dart';
import 'package:ibd_mobile/core/identity/local_identity.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/features/settings/settings_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _sourceId = 'legacy-source-device-app-user-id';
const String _syncSessionPath = '/api/v1/auth/sync-session';
const String _listCipherPath = '/api/v1/sync/ciphertexts';
const List<String> _tripletFields = <String>[
  'devicePubKey',
  'popNonce',
  'popSignature',
];

final Ed25519 _ed25519 = Ed25519();
final RegExp _nonceRe = RegExp(r'^[A-Za-z0-9_-]{8,128}$');

Map<String, dynamic> _sessionMap(
  String appUserId, {
  required String accessToken,
  String nonce = 'ServerNextNonce_000001',
}) =>
    {
      'accessToken': accessToken,
      'expiresIn': 900,
      'tokenType': 'Bearer',
      'scope': 'sync_session',
      'appUserId': appUserId,
      'nonce': nonce,
    };

http.Response _jsonResponse(int statusCode, Object? body) => http.Response(
      jsonEncode(body),
      statusCode,
      headers: const {'content-type': 'application/json'},
    );

http.Response _conflictResponse() => _jsonResponse(409, {
      'statusCode': 409,
      'message': popKeyConflictMessage,
      'error': 'Conflict',
    });

Map<String, dynamic> _snapshot() => {
      'id': 'cipher-row-1',
      'appUserId': _sourceId,
      'dataType': 'full',
      'cipher': 'c25hcC1jaXBoZXI=',
      'nonce': 'c25hcC1ub25jZQ==',
      'mac': 'c25hcC1tYWM=',
      'kdfSalt': 'c25hcC1zYWx0',
      'clientUpdatedAt': '2026-12-23T10:00:00.000Z',
    };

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

/// 断言会话请求的三元组字段齐全且签名覆盖 `appUserId|popNonce`。
Future<String> _expectSessionTriplet(
  http.Request request,
  String expectedAppUserId,
) async {
  expect(request.method, 'POST');
  expect(request.url.path, _syncSessionPath);
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  expect(body['appUserId'], expectedAppUserId);
  for (final field in _tripletFields) {
    expect(body[field], isA<String>(), reason: 'missing $field');
  }
  final pub = body['devicePubKey'] as String;
  final nonce = body['popNonce'] as String;
  final sig = body['popSignature'] as String;
  expect(base64Decode(pub).length, 32);
  expect(pub.length, 44);
  expect(_nonceRe.hasMatch(nonce), isTrue);
  expect(base64Decode(sig).length, 64);
  expect(
    await _verify(pub, '$expectedAppUserId|$nonce', sig),
    isTrue,
    reason: 'session popSignature must cover appUserId|popNonce',
  );
  return nonce;
}

/// 断言 `X-PoP: <nonce>.<sig>` 存在且签名覆盖 `METHOD|path|nonce`。
Future<String> _expectXPop(
  http.Request request,
  String pubB64,
  String method,
  String path,
) async {
  expect(request.method, method);
  expect(request.url.path, path);
  final header = request.headers['x-pop'];
  expect(header, isNotNull,
      reason: 'missing X-PoP on ${request.method} ${request.url}');
  final dot = header!.indexOf('.');
  expect(dot, 22, reason: 'nonce prefix should be 22 chars: $header');
  final nonce = header.substring(0, dot);
  final sig = header.substring(dot + 1);
  expect(_nonceRe.hasMatch(nonce), isTrue);
  expect(base64Decode(sig).length, 64);
  expect(
    await _verify(pubB64, '$method|$path|$nonce', sig),
    isTrue,
    reason: 'X-PoP signature must cover $method|$path|$nonce',
  );
  return nonce;
}

Future<Object?> _errorOf(Future<Object?> Function() action) async {
  try {
    await action();
    return null;
  } catch (e) {
    return e;
  }
}

class _FakeBackupService extends BackupService {
  _FakeBackupService(super.appUserId);

  int restoreCalls = 0;
  String? restoredPassphrase;
  String? restoredCipher;
  String? restoredNonce;
  String? restoredMac;
  String? restoredSalt;
  String? restoredSourceAppUserId;

  @override
  Future<String?> loadPassphrase() async => 'widget-test-passphrase';

  @override
  Future<int> restoreFromCloud({
    required String passphrase,
    required String cipher,
    required String nonce,
    required String mac,
    String? salt,
    String? sourceAppUserId,
  }) async {
    restoreCalls++;
    restoredPassphrase = passphrase;
    restoredCipher = cipher;
    restoredNonce = nonce;
    restoredMac = mac;
    restoredSalt = salt;
    restoredSourceAppUserId = sourceAppUserId;
    return 7;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('服务端 PoP 异钥 409 精确识别', () {
    test('只认 409 + JSON message 精确等于服务端异钥冲突文案', () {
      expect(isPopKeyConflictResponse(_conflictResponse()), isTrue);

      // 状态码不是 409：即使文案相同也不认。
      expect(
        isPopKeyConflictResponse(_jsonResponse(200, {
          'message': popKeyConflictMessage,
        })),
        isFalse,
      );
      // 409 但文案不同（例如其它业务冲突）。
      expect(
        isPopKeyConflictResponse(_jsonResponse(409, {
          'statusCode': 409,
          'message': 'appUserId conflict for another reason',
          'error': 'Conflict',
        })),
        isFalse,
      );
      // 文案必须精确一致：前后缀、大小写变化都不降级。
      expect(
        isPopKeyConflictResponse(_jsonResponse(409, {
          'message': '$popKeyConflictMessage.',
        })),
        isFalse,
      );
      // 非 JSON / JSON 非对象 / message 非字符串。
      expect(isPopKeyConflictResponse(http.Response('Conflict', 409)), isFalse);
      expect(
          isPopKeyConflictResponse(http.Response('{bad json', 409)), isFalse);
      expect(
        isPopKeyConflictResponse(_jsonResponse(409, [popKeyConflictMessage])),
        isFalse,
      );
      expect(
        isPopKeyConflictResponse(_jsonResponse(409, {
          'message': [popKeyConflictMessage],
        })),
        isFalse,
      );
    });
  });

  group('恢复专用 legacy 回退（SyncApi.listCipherForRestore）', () {
    test('异钥 409 → legacy 重试成功 → 取快照不附 X-PoP；旧协议响应 nonce 被记住', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final snapshot = _snapshot();
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST' && request.url.path == _syncSessionPath) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body.containsKey('devicePubKey')) {
            return _conflictResponse();
          }
          return _jsonResponse(
            200,
            _sessionMap(
              _sourceId,
              accessToken: 'legacy-access-token',
              nonce: 'LegacyNextNonce_0001',
            ),
          );
        }
        if (request.method == 'GET' && request.url.path == _listCipherPath) {
          return _jsonResponse(200, [snapshot]);
        }
        fail('unexpected ${request.method} ${request.url}');
      });
      final api = SyncApi(
        ApiConfig.dev(),
        client: client,
        popStore: store,
      );

      final list = await api.listCipherForRestore(appUserId: _sourceId);

      expect(list, hasLength(1));
      expect(Map<String, dynamic>.from(list.single as Map), snapshot);
      expect(requests, hasLength(3));

      // 1) 首次仍按正常 PoP 协议：带合法三元组，无 Authorization / X-PoP。
      final first = requests[0];
      expect(first.headers['authorization'], isNull);
      expect(first.headers['x-pop'], isNull);
      await _expectSessionTriplet(first, _sourceId);

      // 2) 仅一次旧协议重试：body 只有 appUserId，不带三元组，不附鉴权头。
      final legacy = requests[1];
      expect(legacy.method, 'POST');
      expect(legacy.url.path, _syncSessionPath);
      final legacyBody = jsonDecode(legacy.body) as Map<String, dynamic>;
      expect(legacyBody, {'appUserId': _sourceId});
      for (final field in _tripletFields) {
        expect(legacyBody.containsKey(field), isFalse);
      }
      expect(legacy.headers['authorization'], isNull);
      expect(legacy.headers['x-pop'], isNull);

      // 3) legacy token 读取快照：只带 Bearer，不附 X-PoP（即使本机有 signer）。
      final listRequest = requests[2];
      expect(
          listRequest.headers['authorization'], 'Bearer legacy-access-token');
      expect(listRequest.headers['x-pop'], isNull);
      expect(listRequest.url.queryParameters, {'appUserId': _sourceId});
      // 本机确实仍保留源身份的 signer，排除“因为没有 signer 才没签”的假通过。
      final signer = await loadOrCreatePopSigner(_sourceId, store: store);
      expect((await signer.publicKeyB64()).length, 44);

      // 旧协议会话响应返回的新 nonce 供下一次 PoP 会话使用；取用后清除。
      expect(
        store.values[popSessionNonceStorageKey(_sourceId)],
        'LegacyNextNonce_0001',
      );
      expect(
        await takeSessionNonce(_sourceId, store: store),
        'LegacyNextNonce_0001',
      );
      expect(
        store.values.containsKey(popSessionNonceStorageKey(_sourceId)),
        isFalse,
      );
    });

    test('首次 PoP 成功（当前身份/未冲突）→ 取快照仍附 X-PoP，不走 legacy', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final snapshot = _snapshot();
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST' && request.url.path == _syncSessionPath) {
          return _jsonResponse(
            200,
            _sessionMap(
              _sourceId,
              accessToken: 'pop-access-token',
              nonce: 'PopNextNonce_000001',
            ),
          );
        }
        if (request.method == 'GET' && request.url.path == _listCipherPath) {
          return _jsonResponse(200, [snapshot]);
        }
        fail('unexpected ${request.method} ${request.url}');
      });
      final api = SyncApi(
        ApiConfig.dev(),
        client: client,
        popStore: store,
      );

      final list = await api.listCipherForRestore(appUserId: _sourceId);

      expect(list, hasLength(1));
      expect(requests, hasLength(2));
      await _expectSessionTriplet(requests[0], _sourceId);
      final pub = (jsonDecode(requests[0].body)
          as Map<String, dynamic>)['devicePubKey'] as String;
      final listRequest = requests[1];
      expect(listRequest.headers['authorization'], 'Bearer pop-access-token');
      await _expectXPop(listRequest, pub, 'GET', _listCipherPath);
      expect(
        store.values[popSessionNonceStorageKey(_sourceId)],
        'PopNextNonce_000001',
      );
    });

    test('正常 SyncApi.syncSession 遇到异钥 409 不降级、不 legacy 重试', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return _conflictResponse();
      });
      final api = SyncApi(
        ApiConfig.dev(),
        client: client,
        popStore: store,
      );

      final error = await _errorOf(() => api.syncSession(_sourceId));

      expect(error, isA<Exception>());
      expect(error.toString(), contains('sync-session 409'));
      expect(requests, hasLength(1),
          reason: 'normal syncSession must never fall back');
      await _expectSessionTriplet(requests.single, _sourceId);
      expect(requests.single.headers['x-pop'], isNull);
    });

    for (final status in <int>[400, 401, 403, 404, 500, 503]) {
      test('首次 HTTP $status 不降级重试：仅一次带三元组的 PoP 请求并原样报错', () async {
        final store = MemoryKeyValueStore();
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return _jsonResponse(status, {
            'statusCode': status,
            'message': 'backend rejected with $status',
            'error': 'TestError',
          });
        });
        final api = SyncApi(
          ApiConfig.dev(),
          client: client,
          popStore: store,
        );

        final error = await _errorOf(
          () => api.listCipherForRestore(appUserId: _sourceId),
        );

        expect(error, isA<Exception>());
        expect(error.toString(), contains('sync-session $status'));
        expect(requests, hasLength(1),
            reason: 'must not retry or downgrade on HTTP $status');
        await _expectSessionTriplet(requests.single, _sourceId);
      });
    }

    test('409 但非异钥冲突文案（含非 JSON）不降级', () async {
      final variants = <http.Response>[
        _jsonResponse(409, {
          'statusCode': 409,
          'message': 'appUserId conflict for another reason',
          'error': 'Conflict',
        }),
        _jsonResponse(409, {
          'statusCode': 409,
          'message': '$popKeyConflictMessage (extra detail)',
          'error': 'Conflict',
        }),
        http.Response('Conflict', 409),
        http.Response('{bad json', 409),
      ];
      for (var i = 0; i < variants.length; i++) {
        final store = MemoryKeyValueStore();
        final requests = <http.Request>[];
        final client = MockClient((request) async {
          requests.add(request);
          return variants[i];
        });
        final api = SyncApi(
          ApiConfig.dev(),
          client: client,
          popStore: store,
        );

        final error = await _errorOf(
          () => api.listCipherForRestore(appUserId: _sourceId),
        );

        expect(error, isA<Exception>(), reason: 'variant $i');
        expect(error.toString(), contains('sync-session 409'));
        expect(requests, hasLength(1), reason: 'variant $i must not downgrade');
        await _expectSessionTriplet(requests.single, _sourceId);
      }
    });

    test('网络异常原样抛出，不降级、不再发 legacy 请求', () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        throw http.ClientException('network down', request.url);
      });
      final api = SyncApi(
        ApiConfig.dev(),
        client: client,
        popStore: store,
      );

      final error = await _errorOf(
        () => api.listCipherForRestore(appUserId: _sourceId),
      );

      expect(error, isA<http.ClientException>());
      expect(error.toString(), contains('network down'));
      expect(requests, hasLength(1));
      await _expectSessionTriplet(requests.single, _sourceId);
    });

    test('异钥 409 后 legacy 重试仍 401（REQUIRE_POP=true 场景）→ 失败且只试一次，不取快照',
        () async {
      final store = MemoryKeyValueStore();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body.containsKey('devicePubKey')) {
          return _conflictResponse();
        }
        // 模拟 REQUIRE_POP=true：旧协议无 PoP 三元组被拒。
        return _jsonResponse(401, {
          'statusCode': 401,
          'message': 'device proof-of-possession required',
          'error': 'Unauthorized',
        });
      });
      final api = SyncApi(
        ApiConfig.dev(),
        client: client,
        popStore: store,
      );

      final error = await _errorOf(
        () => api.listCipherForRestore(appUserId: _sourceId),
      );

      expect(error, isA<Exception>());
      expect(error.toString(), contains('sync-session 401'));
      expect(requests, hasLength(2),
          reason: 'one PoP attempt + exactly one legacy retry');
      await _expectSessionTriplet(requests[0], _sourceId);
      expect(
        jsonDecode(requests[1].body),
        {'appUserId': _sourceId},
      );
      expect(
        requests.where((r) => r.url.path == _listCipherPath),
        isEmpty,
        reason: 'must not request snapshots without a session token',
      );
    });
  });

  group('设置页「从云端恢复（换机）」端到端（widget + MockClient + fake BackupService）', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('首次异钥 409 → legacy 会话 → 不附 X-PoP 取快照 → 确认后恢复并显示成功',
        (tester) async {
      final requests = <http.Request>[];
      final snapshot = _snapshot();
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST' && request.url.path == _syncSessionPath) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body.containsKey('devicePubKey')) {
            return _conflictResponse();
          }
          return _jsonResponse(
            200,
            _sessionMap(
              _sourceId,
              accessToken: 'legacy-access-token',
              nonce: 'LegacyNextNonce_0002',
            ),
          );
        }
        if (request.method == 'GET' && request.url.path == _listCipherPath) {
          return _jsonResponse(200, [snapshot]);
        }
        fail('unexpected ${request.method} ${request.url}');
      });
      final api = SyncApi(
        ApiConfig.dev(),
        client: client,
        popStore: MemoryKeyValueStore(),
      );

      final identity = LocalIdentity();
      await identity.load();
      expect(identity.uuid, isNot(_sourceId));
      final auth = AuthSession(ApiConfig.dev(), TokenStore());
      final a11y = AccessibilityPrefs();
      await a11y.load();
      final locale = AppLocale();
      await locale.load();
      final diag = DiagnosticsPrefs();
      await diag.load();
      final backup = _FakeBackupService(identity.uuid);

      tester.view.physicalSize = const Size(390, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalIdentity>.value(value: identity),
            ChangeNotifierProvider<AuthSession>.value(value: auth),
            ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
            ChangeNotifierProvider<AppLocale>.value(value: locale),
            ChangeNotifierProvider<DiagnosticsPrefs>.value(value: diag),
          ],
          child: MaterialApp(
            home: SettingsPage(
              embedded: true,
              restoreSyncApi: api,
              backupService: backup,
            ),
          ),
        ),
      );
      // 设置页有异步初始化；沿用现有 settings 测试的固定 pump（不用 pumpAndSettle）。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      final restoreButton = find.widgetWithText(FilledButton, '从云端恢复（换机）');
      expect(restoreButton, findsOneWidget);
      await tester.ensureVisible(restoreButton);
      await tester.tap(restoreButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 输入原设备（旧身份）应用标识。
      expect(find.byType(AlertDialog), findsOneWidget);
      final sourceField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(sourceField, _sourceId);
      await tester.tap(find.widgetWithText(FilledButton, '查询快照'));
      // 网络/签名是异步链路：多 pump 几轮，但不用 pumpAndSettle。
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 取到快照后弹出确认框；此时还没调用解密导入。
      expect(find.text('确认恢复？'), findsOneWidget);
      expect(backup.restoreCalls, 0);
      await tester.tap(find.widgetWithText(FilledButton, '恢复'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(backup.restoreCalls, 1);
      expect(backup.restoredPassphrase, 'widget-test-passphrase');
      expect(backup.restoredCipher, snapshot['cipher']);
      expect(backup.restoredNonce, snapshot['nonce']);
      expect(backup.restoredMac, snapshot['mac']);
      expect(backup.restoredSalt, snapshot['kdfSalt']);
      expect(backup.restoredSourceAppUserId, _sourceId);
      expect(find.text('已从云端恢复 7 条记录（重复项已跳过）'), findsOneWidget);

      // 抓到的真实 UI 请求序列：正常 PoP → legacy → 恢复取快照（无 X-PoP）。
      expect(requests, hasLength(3));
      await _expectSessionTriplet(requests[0], _sourceId);
      final legacy = requests[1];
      expect(legacy.method, 'POST');
      expect(legacy.url.path, _syncSessionPath);
      expect(jsonDecode(legacy.body), {'appUserId': _sourceId});
      expect(legacy.headers['authorization'], isNull);
      expect(legacy.headers['x-pop'], isNull);
      final listRequest = requests[2];
      expect(listRequest.method, 'GET');
      expect(listRequest.url.path, _listCipherPath);
      expect(listRequest.url.queryParameters, {'appUserId': _sourceId});
      expect(
          listRequest.headers['authorization'], 'Bearer legacy-access-token');
      expect(listRequest.headers['x-pop'], isNull);

      // 卸载，避免页面 pending timer 影响测试。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
