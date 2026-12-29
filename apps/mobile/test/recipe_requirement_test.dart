// 需求符合性回归：本轮逐条比对后修掉的 4 项行为（5.1 图片重试/存储提示、
// 5.1 更新提示、5.6 打开原文链接）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe/recipe_update.dart';
import 'package:ibd_mobile/core/recipe_query/recipe_models.dart';
import 'package:ibd_mobile/features/recipe/recipe_detail_page.dart';
import 'package:ibd_mobile/features/recipe/recipe_widgets.dart';

import 'recipe_image_cache/harness.dart';

RecipeDetail _detail() => const RecipeDetail(
      id: '938169178',
      nameZh: '番茄炒蛋',
      nameEn: '',
      labelIds: <String>['is_lunch'],
      sourceUrl: 'https://example.org/gutfriendlyrecipes-list/recipe/938169178/x',
      servings: 2,
      totalMinutes: 15,
      sourceName: 'MODULIFE',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.1 图片失败 → 占位图 + 重试', () {
    testWidgets('失败后出现重试入口，点按会重新尝试下载', (tester) async {
      final harness = RecipeImageCacheHarness();
      const url = 'https://example.com/a.jpg';
      // 两次都失败：第一次用于触发占位图，重试再失败一次。
      harness.fetcher.enqueue(url, Exception('offline'));
      harness.fetcher.enqueue(url, Exception('offline'));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecipeImage(imageUrl: url, cache: harness.cache),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 占位图 + 重试入口都在，且不抛异常。
      expect(find.byIcon(Icons.restaurant_menu_rounded), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('图片加载失败，点按重试'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();

      // 重试确实又走了一次下载（队列里第二条被消费）。
      expect(harness.fetcher.queues[url], isEmpty);
    });

    testWidgets('成功时不显示重试入口', (tester) async {
      final harness = RecipeImageCacheHarness();
      const url = 'https://example.com/ok.jpg';
      // 必须大于 1 KB 下限，否则会被判「内容过小」而走失败分支。
      harness.fetcher.enqueue(url, List<int>.filled(2048, 7));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecipeImage(imageUrl: url, cache: harness.cache),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.refresh_rounded), findsNothing);
    });
  });

  group('5.1 有新内容包时提示更新', () {
    test('比当前版本新才提示；不新不提示', () {
      const current = '2026.12.28';
      expect(
        isRecipeUpdateNewer(
          const RecipeBundleUpdate(version: '2026.12.29', sizeBytes: 2048),
          current,
        ),
        isTrue,
      );
      expect(
        isRecipeUpdateNewer(
          const RecipeBundleUpdate(version: '2026.12.28', sizeBytes: 2048),
          current,
        ),
        isFalse,
      );
      expect(
        isRecipeUpdateNewer(
          const RecipeBundleUpdate(version: '2026.12.27', sizeBytes: 2048),
          current,
        ),
        isFalse,
      );
    });

    test('默认检查器不凭空报更新（本项目无内容分发服务端）', () async {
      const checker = NoopRecipeUpdateChecker();
      expect(await checker.check('2026.12.28'), isNull);
    });

    test('体积文案人类可读', () {
      expect(
        const RecipeBundleUpdate(version: 'x', sizeBytes: 500).sizeLabel,
        '500 B',
      );
      expect(
        const RecipeBundleUpdate(version: 'x', sizeBytes: 2048).sizeLabel,
        '2 KB',
      );
      expect(
        const RecipeBundleUpdate(
          version: 'x',
          sizeBytes: 2 * 1024 * 1024,
        ).sizeLabel,
        '2.0 MB',
      );
    });
  });

  group('5.6 点「查看官网原文」要打开链接', () {
    testWidgets('调用注入的 opener，且 URL 的 id 与 slug 正确', (tester) async {
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: RecipeDetailPage(
            recipeId: '938169178',
            onOpenLink: (url) async => opened = url,
            loadDetail: (_) async => RecipeDetailData(
              detail: _detail(),
              labelBook: RecipeLabelBook.fromBundle(
                const <String, dynamic>{
                  'categories': <Object>[],
                  'labels': <Object>[],
                },
              ),
              nutrientBook: RecipeNutrientBook.fromBundle(
                const <String, dynamic>{'items': <Object>[]},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('查看官网原文'));
      await tester.pumpAndSettle();

      expect(opened, isNotNull);
      final uri = Uri.parse(opened!);
      // 需求 5.6 验收：id 与 slug 必须正确。
      expect(uri.pathSegments, contains('938169178'));
      expect(opened, contains('gutfriendlyrecipes-list/recipe/938169178'));
    });
  });
}
