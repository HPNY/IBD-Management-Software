// M-27.8「内容与存储」页的测试。
//
// 评审 S2：本页是需求 6.2 的署名载体 + 需求 5.1 的版本查看 / 图片缓存清理 /
// 损坏修复入口，此前**全仓库零测试**，导致 S1（修复失败却提示成功）无人拦截。

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_repository.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:ibd_mobile/core/recipe/recipe_library.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_file_system.dart';
import 'package:ibd_mobile/core/recipe/recipe_manifest.dart';
import 'package:ibd_mobile/features/recipe/recipe_about_page.dart';

import 'recipe_image_cache/harness.dart';

const RecipeContentLoadResult _corrupted = RecipeContentLoadResult(
  status: RecipeContentStatus.corrupted,
  errorCode: RecipeContentErrorCode.repairFailed,
  message: '内置内容包无法通过校验',
);

const RecipeContentLoadResult _ready = RecipeContentLoadResult(
  status: RecipeContentStatus.ready,
  bundleVersion: '2026.12.28',
  recipeCount: 535,
);

/// 可控的加载器替身：只关心 repair 的返回值与 lastResult。
class _StubLoader extends RecipeContentLoader {
  _StubLoader({required this.repairResult, this.current});

  final RecipeContentLoadResult repairResult;
  final RecipeContentLoadResult? current;
  int repairCalls = 0;

  @override
  RecipeContentLoadResult? get lastResult => current;

  @override
  RecipeContentStatus get status =>
      current?.status ?? RecipeContentStatus.notInstalled;

  @override
  Future<RecipeContentLoadResult> repair() async {
    repairCalls++;
    return repairResult;
  }
}

RecipeBundleManifest _manifest() => RecipeBundleManifest.parse(
  utf8.encode(
    jsonEncode(<String, Object?>{
      'version': '2026.12.28',
      'checksum': 'a' * 64,
      'checksum_covers': <String>[
        'recipes.json',
        'labels.json',
        'nutrients_zh.json',
      ],
      'recipe_count': 535,
      'label_count': 53,
      'label_category_count': 6,
      'nutrient_count': 27,
      'min_app_version': '0.3.0',
      'published_at': '2026-12-28',
      'content_mode': 'full',
      'source_name': '测试来源',
      'provider': '测试提供方',
    }),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeImageCacheHarness harness;

  setUp(() {
    harness = RecipeImageCacheHarness();
  });

  tearDown(() {
    // 单例被替换过，必须还原，否则污染同进程的其他测试。
    RecipeLibrary.instance.useLoader(RecipeContentLoader());
  });

  Future<void> pump(
    WidgetTester tester, {
    RecipeContentLoadResult? current,
    RecipeContentLoadResult repairResult = _ready,
    bool withManifest = true,
    _StubLoader? stub,
    RecipeDistributions? distributions,
  }) async {
    final loader = stub ??
        _StubLoader(repairResult: repairResult, current: current);
    RecipeLibrary.instance.useLoader(loader);

    await tester.pumpWidget(
      MaterialApp(
        home: RecipeAboutPage(
          loadManifest: withManifest
              ? () async => _manifest()
              : () async => null,
          loadDistributions: () async =>
              distributions ?? const RecipeDistributions(),
          imageCache: harness.cache,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('读 manifest 展示版本、食谱数、标签数、来源与提供方', (tester) async {
    await pump(tester);

    expect(find.text('2026.12.28'), findsOneWidget);
    expect(find.text('535 道'), findsOneWidget);
    expect(find.text('53 项 / 6 类'), findsOneWidget);
    expect(find.text('测试来源'), findsOneWidget);
    expect(find.text('测试提供方'), findsOneWidget);
  });

  testWidgets('manifest 读不到时不崩，字段回落「未知」', (tester) async {
    await pump(tester, withManifest: false);

    expect(find.text('未知'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('需求 6.2：展示来源分布与提供方分布', (tester) async {
    await pump(
      tester,
      distributions: const RecipeDistributions(
        sources: <RecipeSourceCount>[
          RecipeSourceCount(name: 'EDAMAM', count: 430),
          RecipeSourceCount(name: 'MODULIFE', count: 87),
          RecipeSourceCount(name: kRecipeUnknownSourceLabel, count: 8),
        ],
        providers: <RecipeSourceCount>[
          RecipeSourceCount(name: 'Nestle', count: 527),
          RecipeSourceCount(name: 'Foundation', count: 8),
        ],
      ),
    );

    expect(find.textContaining('EDAMAM 430'), findsOneWidget);
    expect(find.textContaining('MODULIFE 87'), findsOneWidget);
    expect(find.textContaining('来源待补充 8'), findsOneWidget);
    expect(find.textContaining('Nestle 527'), findsOneWidget);
    expect(find.textContaining('合计 525 道'), findsOneWidget);
  });

  testWidgets('内容包损坏时给修复入口，修复成功后提示成功', (tester) async {
    final stub = _StubLoader(repairResult: _ready, current: _corrupted);
    await pump(tester, stub: stub);

    expect(find.text('内容包校验未通过，当前不可读。'), findsOneWidget);
    await tester.tap(find.text('重新导入内置内容包'));
    await tester.pumpAndSettle();

    expect(stub.repairCalls, 1);
    expect(find.text('已重新导入内置内容包'), findsOneWidget);
    expect(find.textContaining('修复未成功'), findsNothing);
  });

  // 评审 S1 回归：修复失败时**绝不能**提示成功。
  testWidgets('修复失败时提示失败原因，不得提示「已重新导入」', (tester) async {
    final stub = _StubLoader(repairResult: _corrupted, current: _corrupted);
    await pump(tester, stub: stub);

    await tester.tap(find.text('重新导入内置内容包'));
    await tester.pumpAndSettle();

    expect(stub.repairCalls, 1);
    expect(find.textContaining('修复未成功'), findsOneWidget);
    expect(find.textContaining('content_repair_failed'), findsOneWidget);
    expect(find.text('已重新导入内置内容包'), findsNothing);
  });

  testWidgets('清理图片缓存成功时提示释放的体积', (tester) async {
    const url = 'https://example.com/a.jpg';
    harness.seedImage(url, 2048);
    await pump(tester);

    await tester.tap(find.text('清理图片缓存'));
    await tester.pumpAndSettle();

    expect(find.textContaining('已清理'), findsOneWidget);
    expect(find.textContaining('未能删除'), findsNothing);
  });

  testWidgets('部分文件删不掉时如实说明，不谎称「已清理」', (tester) async {
    harness.seedImage('https://example.com/a.jpg', 2048);
    harness.seedImage('https://example.com/b.jpg', 4096);
    harness.fs.deleteError = const RecipeImageStorageException('disk error');
    await pump(tester);

    await tester.tap(find.text('清理图片缓存'));
    await tester.pumpAndSettle();

    expect(find.textContaining('未能删除'), findsOneWidget);
    expect(find.textContaining('已清理'), findsNothing);
  });
}
