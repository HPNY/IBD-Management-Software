// M-27 真机/模拟器端到端验证（需求 7.2 三条旅程）。
//
// 为什么需要它：`flutter test` 全部跑在 sqflite_common_ffi **明文**临时库上，
// 与生产的 **SQLCipher 加密库**不是同一条代码路径。本测试跑在真实 Android 运行时上，
// 用真实的 sqflite_sqlcipher 打开加密库、真实导入 535 道、真实查询。
//
// 运行：
//   flutter test integration_test/recipe_e2e_test.dart -d emulator-5554

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:integration_test/integration_test.dart';

import 'package:ibd_mobile/core/recipe/recipe_content_repository.dart';
import 'package:ibd_mobile/core/recipe/recipe_library.dart';
import 'package:ibd_mobile/core/recipe/images/recipe_image_cache_factory.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/features/recipe/recipe_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('V1 真实 SQLCipher：内容包导入 535 道并可读', (tester) async {
    final result = await RecipeLibrary.instance.bootstrap();

    // 真实加密库上必须就绪（不是 corrupted / notInstalled）。
    expect(result.isReady, isTrue,
        reason: '状态 ${result.status} / 错误码 ${result.errorCode.code}');
    expect(result.recipeCount, 535);

    final repository = RecipeContentRepository();
    final docs = await repository.loadRecipeQueryDocs();
    expect(docs.length, 535);

    final book = await repository.loadLabelBook();
    expect(book.categories, hasLength(6));
    expect(book.labels, hasLength(53));

    final nutrients = await repository.loadNutrientBook();
    expect(nutrients.items, hasLength(27));
    expect(nutrients.defaultItems, hasLength(12));
  });

  testWidgets('V2 断网浏览（旅程 1）：能取到全部食谱并可打开详情', (tester) async {
    await RecipeLibrary.instance.bootstrap();
    final repository = RecipeContentRepository();
    final docs = await repository.loadRecipeQueryDocs();

    // 抽 5 道（含首尾）验证详情可读、配料与步骤非空。
    final indexes = <int>[0, 1, 267, 533, 534];
    for (final index in indexes) {
      final detail = await repository.loadRecipeDetail(docs[index].id);
      expect(detail, isNotNull, reason: '第 $index 道读不到详情');
      expect(detail!.nameZh, isNotEmpty);
      expect(detail.ingredients, isNotEmpty);
      expect(detail.steps, isNotEmpty);
    }
  });

  testWidgets('V2 筛选（旅程 2）：发作期友好 + 汤 = 6，移除条件后变多', (tester) async {
    await RecipeLibrary.instance.bootstrap();
    final docs = await RecipeContentRepository().loadRecipeQueryDocs();

    final both = <String, Set<String>>{
      'advanced': <String>{'is_flare_friendly'},
      'course': <String>{'is_soup'},
    };
    expect(countRecipeFilter(docs, both), 6);

    final flareOnly = recipeFilterWithoutTag(both, 'course', 'is_soup');
    expect(countRecipeFilter(docs, flareOnly), 269);
    expect(countRecipeFilter(docs, both, globalOr: true), 275);
  });

  testWidgets('V2 搜索（旅程 3）：搜「鸡」143 条且能读到详情与原文链接', (tester) async {
    await RecipeLibrary.instance.bootstrap();
    final repository = RecipeContentRepository();
    final docs = await repository.loadRecipeQueryDocs();

    final hits = searchRecipes(docs, '鸡');
    expect(hits.length, 143);

    final annotated = hits.where((hit) => hit.ingredientOnly).toList();
    expect(annotated, isNotEmpty);
    expect(annotated.first.matchLabel, startsWith('匹配配料：'));

    final detail = await repository.loadRecipeDetail(annotated.first.doc.id);
    expect(detail?.sourceUrl, isNotNull);
    expect(detail!.sourceUrl, contains('/recipe/'));
  });

  testWidgets('V4 大字体：列表卡片降级（隐藏份数与标签数）', (tester) async {
    final a11y = AccessibilityPrefs();
    await a11y.load();
    await a11y.setLargeFont(true);
    await RecipeLibrary.instance.bootstrap();

    // 直接注入数据，避免依赖全局单飞状态，让断言确定。
    final repository = RecipeContentRepository();
    final docs = await repository.loadRecipeQueryDocs();
    final book = await repository.loadLabelBook();

    await tester.pumpWidget(
      ChangeNotifierProvider<AccessibilityPrefs>.value(
        value: a11y,
        child: MaterialApp(
          home: RecipePage(
            loadData: () async => RecipePageData(
              docs: docs,
              labelBook: book,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 需求 5.3 异常流：大字体隐藏份数与标签数，只留名称与时长。
    expect(find.textContaining('个标签'), findsNothing);
    expect(find.textContaining('分钟'), findsWidgets);
    expect(tester.takeException(), isNull);

    await a11y.setLargeFont(false);
  });

  testWidgets('V5 图片缓存：真实下载落盘，二次命中不再联网', (tester) async {
    await RecipeLibrary.instance.bootstrap();
    final cache = await createRecipeImageCache();
    await cache.clearCache();

    final docs = await RecipeContentRepository().loadRecipeQueryDocs();
    final url = docs.first.imageUrl;
    expect(url, isNotNull);

    final first = await cache.ensure(url);
    expect(first.isReady, isTrue,
        reason: '首次下载失败：${first.failure.name}');
    expect(first.fromCache, isFalse);

    final second = await cache.ensure(url);
    expect(second.isReady, isTrue);
    expect(second.fromCache, isTrue, reason: '二次应命中本地缓存');

    final stats = await cache.stats();
    expect(stats.fileCount, greaterThanOrEqualTo(1));
    expect(stats.totalBytes, greaterThan(1024));

    await cache.clearCache();
  });
  testWidgets('V6 原文链接：设备上能解析并打开外部浏览器', (tester) async {
    await RecipeLibrary.instance.bootstrap();
    final docs = await RecipeContentRepository().loadRecipeQueryDocs();
    final target = docs.firstWhere((doc) => doc.sourceUrl != null);
    final uri = Uri.parse(target.sourceUrl!);

    // 需求 5.6 验收：id 与 slug 必须正确。
    expect(uri.pathSegments, contains(target.id));
    expect(uri.host, 'www.crohnscolitisfoundation.org');

    // Android 11+ 需要 manifest 声明 <queries> 才能解析浏览器；
    // 缺声明时 canLaunchUrl 会返回 false（真机验证发现并已修）。
    expect(await canLaunchUrl(uri), isTrue,
        reason: '设备无法解析 https 链接：检查 AndroidManifest 的 <queries>');
  });
  testWidgets('V4 列表页在真实设备上渲染（535 道、无异常）', (tester) async {
    await RecipeLibrary.instance.bootstrap();

    await tester.pumpWidget(const MaterialApp(home: RecipePage()));
    await tester.pumpAndSettle(const Duration(seconds: 30));

    expect(find.text('食谱字典'), findsOneWidget);
    expect(find.textContaining('共 535 道'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
