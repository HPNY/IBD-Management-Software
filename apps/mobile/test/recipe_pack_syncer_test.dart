// M-28 内容包同步验收：版本比较、SHA-256 校验、条数校验、失败回退、404、min_app_version。
//
// 测试数据口径（本项目明文教训，见 M27 契约 §10.11）：**只用真实内容包字节**。
// 每个用例都从仓库里真实的 `assets/recipe/`（535 道 / 53 标签 / 27 营养）取文件，
// checksum 也按契约 §2 用真实字节重算，不自填假哈希——假哈希会让「真实缺陷不显形」。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/api/api_config.dart';
import 'package:ibd_mobile/core/api/ibd_api_client.dart';
import 'package:ibd_mobile/core/auth/auth_session.dart';
import 'package:ibd_mobile/core/auth/token_store.dart';
import 'package:ibd_mobile/core/recipe/recipe_asset_source.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:ibd_mobile/core/recipe/recipe_library.dart';
import 'package:ibd_mobile/core/recipe/recipe_pack_syncer.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'recipe_support/content_fixture.dart';

/// 按内容包契约 §2 造一份「服务端发布包」。
///
/// checksum 一律用**真实字节**算：`sha256(recipes.json ++ labels.json ++ nutrients_zh.json)`。
class _PackBuilder {
  _PackBuilder(this.fixture);

  final RecipeContentFixture fixture;

  String version = '2026.12.29';
  String? minAppVersion = '0.3.0';

  /// 覆盖 `manifest.recipe_count`（造「声明条数与实际不符」）。
  int? declaredRecipeCount;

  /// 把 checksum 换成另一个合法但错误的 64 位 hex。
  bool breakChecksum = false;

  /// 可选体积字段（契约未定义，服务端可能给）。
  int? declaredSizeBytes;

  Map<String, Uint8List> build() {
    final recipes = fixture.bytes(kRecipeRecipesFile);
    final labels = fixture.bytes(kRecipeLabelsFile);
    final nutrients = fixture.bytes(kRecipeNutrientsFile);

    final joined = BytesBuilder()
      ..add(recipes)
      ..add(labels)
      ..add(nutrients);
    final checksum =
        breakChecksum ? '0' * 64 : sha256.convert(joined.toBytes()).toString();

    final manifest = <String, Object?>{
      'version': version,
      'checksum': checksum,
      'checksum_algorithm': 'sha256',
      'checksum_covers': <String>[
        kRecipeRecipesFile,
        kRecipeLabelsFile,
        kRecipeNutrientsFile,
      ],
      'recipe_count': declaredRecipeCount ??
          (jsonDecode(utf8.decode(recipes)) as List).length,
      'label_count': 53,
      'label_category_count': 6,
      'nutrient_count': 27,
      'min_app_version': minAppVersion,
      'published_at': '2026-12-29',
      'content_mode': 'full',
      'source_name': '测试来源',
      if (declaredSizeBytes != null) 'size_bytes': declaredSizeBytes,
    };

    return <String, Uint8List>{
      kRecipeManifestFile:
          Uint8List.fromList(utf8.encode(jsonEncode(manifest))),
      kRecipeRecipesFile: recipes,
      kRecipeLabelsFile: labels,
      kRecipeNutrientsFile: nutrients,
    };
  }
}

/// 远端替身：按**真实字节**回包，并记录被请求过哪些文件。
class _FakeRemote implements RecipePackRemote {
  _FakeRemote(this.files);

  Map<String, Uint8List> files;

  /// 404 `no_release`：服务端还没发布过任何版本。
  bool noRelease = false;

  /// 清单请求抛异常（离线 / 500）。
  Object? failManifest;

  /// 文件下载抛异常。
  Object? failOnFile;

  int manifestCalls = 0;
  final List<String> fileCalls = <String>[];

  @override
  Future<Uint8List?> fetchManifest() async {
    manifestCalls++;
    final error = failManifest;
    if (error != null) throw error;
    if (noRelease) return null;
    return files[kRecipeManifestFile];
  }

  @override
  Future<Uint8List> fetchFile(String fileName) async {
    fileCalls.add(fileName);
    final error = failOnFile;
    if (error != null) throw error;
    final bytes = files[fileName];
    if (bytes == null) throw StateError('远端没有 $fileName');
    return bytes;
  }
}

/// 读写会抛异常的版本记录（模拟 SharedPreferences 不可用）。
class _BrokenVersionStore implements RecipePackVersionStore {
  @override
  Future<String?> read() async => throw StateError('prefs unavailable');

  @override
  Future<void> write(String version) async =>
      throw StateError('prefs unavailable');

  @override
  Future<void> clear() async => throw StateError('prefs unavailable');
}

/// 内存版版本记录（生产用 SharedPreferences）。
class _MemoryVersionStore implements RecipePackVersionStore {
  String? version;
  int writes = 0;

  @override
  Future<String?> read() async => version;

  @override
  Future<void> write(String value) async {
    version = value;
    writes++;
  }

  @override
  Future<void> clear() async => version = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeContentFixture fixture;
  late Directory packRoot;
  late _MemoryVersionStore store;

  setUp(() async {
    fixture = await RecipeContentFixture.create(name: 'recipe_pack_sync');
    packRoot = Directory.systemTemp.createTempSync('ibders_pack_root');
    store = _MemoryVersionStore();
  });

  tearDown(() async {
    await fixture.dispose();
    if (packRoot.existsSync()) await packRoot.delete(recursive: true);
    // 单例被改过必须还原，否则污染同进程的其他测试。
    RecipeLibrary.instance.useLoader(RecipeContentLoader());
    RecipeLibrary.instance.packSyncer = null;
    RecipeLibrary.instance.updateChecker = null;
  });

  RecipePackSyncer syncerFor(_FakeRemote remote) => RecipePackSyncer(
        remote: remote,
        packRoot: packRoot.path,
        versionStore: store,
      );

  group('版本与来源选择', () {
    test('服务端版本不新于本地已同步版本：跳过下载，直接复用本地副本', () async {
      final files = _PackBuilder(fixture).build();
      final remote = _FakeRemote(files);
      final localDir = p.join(packRoot.path, '2026.12.29');
      Directory(localDir).createSync(recursive: true);
      for (final entry in files.entries) {
        File(p.join(localDir, entry.key)).writeAsBytesSync(entry.value);
      }
      store.version = '2026.12.29';

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.upToDate);
      expect(result.packDirectory, localDir);
      expect(remote.fileCalls, isEmpty, reason: '版本没变就不该再下 2 MB');
      expect(store.writes, 0);
    });

    test('本地副本缺文件：不能复用，必须重新下载', () async {
      final files = _PackBuilder(fixture).build();
      final remote = _FakeRemote(files);
      final localDir = p.join(packRoot.path, '2026.12.29');
      Directory(localDir).createSync(recursive: true);
      // 只放 manifest，内容文件缺失（模拟被清理 / 落盘中断）。
      File(p.join(localDir, kRecipeManifestFile))
          .writeAsBytesSync(files[kRecipeManifestFile]!);
      store.version = '2026.12.29';

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.updated);
      expect(remote.fileCalls.length, 3);
      expect(File(p.join(localDir, kRecipeRecipesFile)).existsSync(), isTrue);
    });

    test('服务端版本比本地旧（发布回滚）：保留本地更新的副本', () async {
      final files = (_PackBuilder(fixture)..version = '2026.12.20').build();
      final remote = _FakeRemote(files);
      final localDir = p.join(packRoot.path, '2026.12.29');
      Directory(localDir).createSync(recursive: true);
      for (final entry
          in (_PackBuilder(fixture)..version = '2026.12.29').build().entries) {
        File(p.join(localDir, entry.key)).writeAsBytesSync(entry.value);
      }
      store.version = '2026.12.29';

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.upToDate);
      expect(result.packDirectory, localDir);
      expect(remote.fileCalls, isEmpty);
    });

    test('min_app_version 高于当前 App：跳过下载，保留旧内容', () async {
      final files = (_PackBuilder(fixture)..minAppVersion = '9.9.9').build();
      final remote = _FakeRemote(files);
      store.version = '2026.12.20';

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.minAppVersionTooHigh);
      expect(result.packDirectory, isNull);
      expect(remote.fileCalls, isEmpty);
      expect(store.version, '2026.12.20');
    });

    test('服务端还没有发布版本（404）：静默视为无更新', () async {
      final remote = _FakeRemote(_PackBuilder(fixture).build())
        ..noRelease = true;

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.noRelease);
      expect(result.packDirectory, isNull);
      expect(remote.fileCalls, isEmpty);
      expect(store.writes, 0);
    });
  });

  group('下载与校验', () {
    test('新版本：下载三文件 + manifest，落盘字节与远端逐字节一致', () async {
      final files = _PackBuilder(fixture).build();
      final remote = _FakeRemote(files);

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.updated);
      expect(result.version, '2026.12.29');
      final dir = result.packDirectory!;
      expect(dir, p.join(packRoot.path, '2026.12.29'));
      for (final name in kRecipePackRequiredFiles) {
        final file = File(p.join(dir, name));
        expect(file.existsSync(), isTrue, reason: name);
        expect(file.readAsBytesSync(), files[name], reason: name);
      }
      expect(store.version, '2026.12.29');
      expect(store.writes, 1, reason: '只有校验通过才记录版本');
    });

    test('checksum 用真实字节独立复算：与 manifest.checksum 一致', () async {
      final files = _PackBuilder(fixture).build();
      final result =
          await syncerFor(_FakeRemote(files)).sync(currentVersion: '0.3.0');

      final dir = result.packDirectory!;
      final manifest = jsonDecode(
        utf8.decode(File(p.join(dir, kRecipeManifestFile)).readAsBytesSync()),
      ) as Map<String, dynamic>;
      final covers =
          (manifest['checksum_covers'] as List).map((e) => '$e').toList();
      expect(covers, <String>[
        kRecipeRecipesFile,
        kRecipeLabelsFile,
        kRecipeNutrientsFile
      ]);

      // 独立复算（不复用被测实现）：按 covers 顺序拼接落盘字节后取 SHA-256。
      final builder = BytesBuilder();
      for (final name in covers) {
        builder.add(File(p.join(dir, name)).readAsBytesSync());
      }
      expect(
          sha256.convert(builder.toBytes()).toString(), manifest['checksum']);

      // 且与加载器用的是同一个实现（同步时算的哈希 == 加载时算的哈希）。
      expect(await RecipeAssetSource.directory(dir).sha256Of(covers),
          manifest['checksum']);
    });

    test('SHA-256 不符：删目录重试一次，仍失败则放弃，旧版本记录不动', () async {
      final files = (_PackBuilder(fixture)..breakChecksum = true).build();
      final remote = _FakeRemote(files);
      store.version = '2026.12.20';

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.failed);
      expect(result.packDirectory, isNull);
      expect(remote.fileCalls.length, 2 * 3, reason: '两次尝试 × 三份内容文件');
      expect(store.version, '2026.12.20', reason: '失败不得推进已同步版本');
      expect(store.writes, 0);
      expect(
          Directory(p.join(packRoot.path, '2026.12.29')).existsSync(), isFalse,
          reason: '坏目录必须删掉，否则下次启动会被当成已同步');
    });

    test('recipe_count 与实际条数不符：即使 checksum 正确也判损坏', () async {
      // checksum 是**正确的**（按真实字节算），只有声明条数是错的——
      // 这条用例证明条数校验独立于 checksum，不是被 checksum 顺带挡住。
      final files = (_PackBuilder(fixture)..declaredRecipeCount = 534).build();
      final remote = _FakeRemote(files);

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.failed);
      expect(result.detail, contains('recipe_count'));
      expect(result.packDirectory, isNull);
      expect(remote.fileCalls.length, 2 * 3);
    });

    test('下载抛异常：静默返回失败，不抛给调用方，旧内容不受影响', () async {
      const oldVersion = '2026.12.20';
      final oldDir = p.join(packRoot.path, oldVersion);
      Directory(oldDir).createSync(recursive: true);
      for (final entry
          in (_PackBuilder(fixture)..version = oldVersion).build().entries) {
        File(p.join(oldDir, entry.key)).writeAsBytesSync(entry.value);
      }
      store.version = oldVersion;

      final remote = _FakeRemote(_PackBuilder(fixture).build())
        ..failOnFile = const SocketException('network down');

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.failed);
      expect(result.packDirectory, isNull);
      expect(result.detail, contains('network down'));
      expect(store.version, oldVersion);
      expect(Directory(oldDir).existsSync(), isTrue, reason: '旧版本副本必须原样保留');
    });

    test('清单请求抛异常：静默返回失败', () async {
      final remote = _FakeRemote(_PackBuilder(fixture).build())
        ..failManifest = const SocketException('offline');

      final result = await syncerFor(remote).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.failed);
      expect(result.packDirectory, isNull);
      expect(remote.fileCalls, isEmpty);
    });

    test('本机版本记录读写失败：不抛异常，也不因此放弃内容更新', () async {
      final files = _PackBuilder(fixture).build();
      final remote = _FakeRemote(files);
      final syncer = RecipePackSyncer(
        remote: remote,
        packRoot: packRoot.path,
        versionStore: _BrokenVersionStore(),
      );

      final result = await syncer.sync(currentVersion: '0.3.0');

      // 读不到旧版本 → 当作「没有本地副本」重新下载；写不进去 → 下次启动再下一次。
      // 两者都不该让整个同步失败：内容已经校验通过并落盘了。
      expect(result.status, RecipePackSyncStatus.updated);
      expect(result.packDirectory, isNotNull);
      expect(remote.fileCalls.length, 3);
      expect(
        File(p.join(result.packDirectory!, kRecipeRecipesFile)).existsSync(),
        isTrue,
      );
    });

    test('清单不合法（checksum 不是 64 位 hex）：静默返回失败', () async {
      final files = _PackBuilder(fixture).build();
      final manifest = jsonDecode(utf8.decode(files[kRecipeManifestFile]!))
          as Map<String, dynamic>;
      manifest['checksum'] = 'not-a-hash';
      files[kRecipeManifestFile] =
          Uint8List.fromList(utf8.encode(jsonEncode(manifest)));

      final result =
          await syncerFor(_FakeRemote(files)).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.failed);
      expect(result.message, contains('清单不合法'));
    });
  });

  group('与既有加载管线对接', () {
    test('同步得到的目录可直接被加载器消费：真实 535 道全部导入', () async {
      final files = _PackBuilder(fixture).build();
      final result =
          await syncerFor(_FakeRemote(files)).sync(currentVersion: '0.3.0');

      final db = await openContentTestDb('recipe_pack_syncer');
      addTearDown(() async {
        await db.close();
        await databaseFactoryFfi.deleteDatabase(db.path);
      });

      final loader = RecipeContentLoader(
        database: db,
        source: RecipeAssetSource.directory(result.packDirectory!),
      );
      final loaded = await loader.load();

      expect(loaded.status, RecipeContentStatus.ready);
      expect(loaded.errorCode, RecipeContentErrorCode.none);
      expect(loaded.recipeCount, 535);
      expect(loaded.bundleVersion, '2026.12.29');
      expect(await rowCount(db, 'label'), 53);
      expect(await rowCount(db, 'label_category'), 6);
      expect(await rowCount(db, 'nutrients_zh'), 27);
      // 真实数据的 content_version 仍是内置包的 2026.12.28：只告警，不阻断。
      expect(
        loaded.warnings.any((w) => w.contains('content_version')),
        isTrue,
      );
    });

    test('RecipeLibrary：换源到同步目录后重新导入，仍 ready 且版本正确', () async {
      final files = _PackBuilder(fixture).build();
      final db = await openContentTestDb('recipe_pack_library');
      addTearDown(() async {
        await db.close();
        await databaseFactoryFfi.deleteDatabase(db.path);
      });

      // 首启：先用内置种子包（这里用真实内容包目录等价替代 assets 来源）。
      RecipeLibrary.instance.useLoader(RecipeContentLoader(
        database: db,
        source: RecipeAssetSource.directory(fixture.root),
      ));
      final seeded = await RecipeLibrary.instance.bootstrap();
      expect(seeded.status, RecipeContentStatus.ready);
      expect(RecipeLibrary.instance.packDirectory, fixture.root);

      RecipeLibrary.instance.packSyncer = syncerFor(_FakeRemote(files));
      final result = await RecipeLibrary.instance.syncPack(
        currentVersion: '0.3.0',
      );

      expect(result.status, RecipePackSyncStatus.updated);
      expect(RecipeLibrary.instance.packDirectory, result.packDirectory);
      expect(RecipeLibrary.instance.status, RecipeContentStatus.ready);
      expect(RecipeLibrary.instance.lastResult!.bundleVersion, '2026.12.29');
      expect(await rowCount(db, 'recipe'), 535);
    });

    test('下载包损坏时自愈回落到内置种子包（seedSource）', () async {
      final brokenDir =
          Directory.systemTemp.createTempSync('ibders_broken_pack');
      addTearDown(() => brokenDir.deleteSync(recursive: true));
      for (final entry
          in (_PackBuilder(fixture)..breakChecksum = true).build().entries) {
        File(p.join(brokenDir.path, entry.key)).writeAsBytesSync(entry.value);
      }

      final db = await openContentTestDb('recipe_pack_seed_fallback');
      addTearDown(() async {
        await db.close();
        await databaseFactoryFfi.deleteDatabase(db.path);
      });

      final loader = RecipeContentLoader(
        database: db,
        source: RecipeAssetSource.directory(brokenDir.path),
        seedSource: RecipeAssetSource.directory(fixture.root),
      );
      final result = await loader.repair();

      expect(result.status, RecipeContentStatus.ready);
      expect(result.repaired, isTrue);
      expect(result.repairAttempts, 2, reason: '第 1 次读坏掉的下载包，第 2 次回落到内置种子包');
      expect(result.bundleVersion, fixture.manifest()['version']);
    });
  });

  group('RecipePackUpdateChecker（关于页「检查更新」）', () {
    test('服务端有更新时报告版本；体积未知时为 0（不编造）', () async {
      final checker = RecipePackUpdateChecker(
        _FakeRemote(_PackBuilder(fixture).build()),
      );

      final update = await checker.check('0.3.0');

      expect(update, isNotNull);
      expect(update!.version, '2026.12.29');
      expect(update.sizeBytes, 0);
    });

    test('manifest 带 size_bytes 时用它', () async {
      final checker = RecipePackUpdateChecker(_FakeRemote(
        (_PackBuilder(fixture)..declaredSizeBytes = 2048).build(),
      ));

      expect((await checker.check('0.3.0'))!.sizeBytes, 2048);
    });

    test('404 / 检查失败 / min_app_version 不满足 → 都返回 null', () async {
      final noRelease = _FakeRemote(_PackBuilder(fixture).build())
        ..noRelease = true;
      expect(await RecipePackUpdateChecker(noRelease).check('0.3.0'), isNull);

      final offline = _FakeRemote(_PackBuilder(fixture).build())
        ..failManifest = const SocketException('offline');
      expect(await RecipePackUpdateChecker(offline).check('0.3.0'), isNull);

      final tooNew = _FakeRemote(
        (_PackBuilder(fixture)..minAppVersion = '9.9.9').build(),
      );
      expect(await RecipePackUpdateChecker(tooNew).check('0.3.0'), isNull);
    });
  });

  // ---------------------------------------------------------------- 真实 HTTP
  //
  // 上面各组用的是远端替身。这一组走**真实 socket**：`IbdApiClient` 新加的两个
  // 读取方法、`IbdRecipePackRemote` 的扩展名映射、404 语义，只有真发一次请求才测得到。
  group('真实 HTTP 通路（IbdApiClient + IbdRecipePackRemote）', () {
    late HttpServer server;
    late HttpOverrides? originalOverrides;
    late Map<String, List<int>> bodies;
    late List<String> requestedPaths;
    late List<String?> authHeaders;
    late IbdApiClient api;

    setUp(() async {
      // flutter_test 的 binding 默认把所有 HTTP 请求拦成 400（装了 HttpOverrides）。
      // 这里要验证的正是真实通路，必须放行。
      originalOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      bodies = <String, List<int>>{};
      requestedPaths = <String>[];
      authHeaders = <String?>[];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.path;
        requestedPaths.add(path);
        authHeaders.add(request.headers.value(HttpHeaders.authorizationHeader));
        final body = bodies[path];
        if (body == null) {
          // 契约 §4.3：没有发布版本 → 404 `no_release`。
          request.response.statusCode = 404;
          request.response.write('{"code":"no_release"}');
        } else {
          request.response.add(body);
        }
        await request.response.close();
      });
      final config = ApiConfig(baseUrl: 'http://127.0.0.1:${server.port}');
      api = IbdApiClient(config, AuthSession(config, TokenStore()));
    });

    tearDown(() async {
      api.dispose();
      await server.close(force: true);
      HttpOverrides.global = originalOverrides;
    });

    test('路径与契约 §4.3 一致；公开接口不带 Authorization；404 → null', () async {
      final files = _PackBuilder(fixture).build();
      bodies['/api/v1/recipe-content/pack/manifest'] =
          files[kRecipeManifestFile]!;

      final manifest = await api.recipePackManifest();

      // 字节原样返回：校验和算的是字节，经 body 解码再编码可能改变非 ASCII 表示。
      expect(manifest, files[kRecipeManifestFile]);
      expect(requestedPaths, <String>[
        '/api/v1/recipe-content/pack/manifest',
      ]);
      expect(authHeaders, <String?>[null], reason: '公开接口不该带鉴权头');

      // 服务端还没发布过任何版本：null，不是异常。
      bodies.clear();
      expect(await api.recipePackManifest(), isNull);
    });

    test('IbdRecipePackRemote 把 recipes.json 映射为 /files/recipes（不带扩展名）',
        () async {
      final files = _PackBuilder(fixture).build();
      bodies['/api/v1/recipe-content/pack/files/recipes'] =
          files[kRecipeRecipesFile]!;
      bodies['/api/v1/recipe-content/pack/files/labels'] =
          files[kRecipeLabelsFile]!;
      bodies['/api/v1/recipe-content/pack/files/nutrients_zh'] =
          files[kRecipeNutrientsFile]!;

      final remote = IbdRecipePackRemote(api);

      expect(await remote.fetchFile(kRecipeRecipesFile),
          files[kRecipeRecipesFile]);
      expect(
          await remote.fetchFile(kRecipeLabelsFile), files[kRecipeLabelsFile]);
      expect(await remote.fetchFile(kRecipeNutrientsFile),
          files[kRecipeNutrientsFile]);
      expect(requestedPaths, <String>[
        '/api/v1/recipe-content/pack/files/recipes',
        '/api/v1/recipe-content/pack/files/labels',
        '/api/v1/recipe-content/pack/files/nutrients_zh',
      ]);
    });

    test('端到端：真实 HTTP 下载 → 校验 → 落盘，字节与源一致', () async {
      final files = _PackBuilder(fixture).build();
      bodies['/api/v1/recipe-content/pack/manifest'] =
          files[kRecipeManifestFile]!;
      bodies['/api/v1/recipe-content/pack/files/recipes'] =
          files[kRecipeRecipesFile]!;
      bodies['/api/v1/recipe-content/pack/files/labels'] =
          files[kRecipeLabelsFile]!;
      bodies['/api/v1/recipe-content/pack/files/nutrients_zh'] =
          files[kRecipeNutrientsFile]!;

      final result = await RecipePackSyncer(
        remote: IbdRecipePackRemote(api),
        packRoot: packRoot.path,
        versionStore: store,
      ).sync(currentVersion: '0.3.0');

      expect(result.status, RecipePackSyncStatus.updated);
      final dir = result.packDirectory!;
      for (final name in kRecipePackRequiredFiles) {
        expect(File(p.join(dir, name)).readAsBytesSync(), files[name],
            reason: name);
      }
      // 4 次请求：manifest + 三份内容文件，没有多余往返。
      expect(requestedPaths.length, 4);
    });
  });
}
