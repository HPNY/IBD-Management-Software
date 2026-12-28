// 卡片密度的响应式判定（不硬约束「一屏几条」，按实际尺寸自适应）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/recipe_query/recipe_query.dart';
import 'package:ibd_mobile/features/recipe/recipe_widgets.dart';

RecipeQueryDoc _doc() => const RecipeQueryDoc(
      id: '1',
      nameZh: '番茄炒蛋',
      nameEn: '',
      labelIds: <String>['is_lunch', 'is_gluten_free', 'is_vegan', 'is_soup'],
      ingredientsZh: <String>['番茄 2 个'],
      servings: 2,
      totalMinutes: 15,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('recipeCardDensity', () {
    Future<RecipeCardDensity> densityOf(
      WidgetTester tester, {
      required double width,
      double textScale = 1.0,
      bool forceCompact = false,
    }) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var result = RecipeCardDensity.normal;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: Size(width, 1200),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Builder(
            builder: (context) {
              result = recipeCardDensity(
                context,
                forceCompact: forceCompact,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('窄屏（<360）→ compact', (tester) async {
      expect(
        await densityOf(tester, width: 320),
        RecipeCardDensity.compact,
      );
    });

    testWidgets('常规宽度 → normal', (tester) async {
      expect(
        await densityOf(tester, width: 390),
        RecipeCardDensity.normal,
      );
    });

    testWidgets('宽屏（>=720）→ wide', (tester) async {
      expect(
        await densityOf(tester, width: 800),
        RecipeCardDensity.wide,
      );
    });

    testWidgets('字号放大（>=1.3）→ compact，优先于宽度', (tester) async {
      expect(
        await densityOf(tester, width: 900, textScale: 1.4),
        RecipeCardDensity.compact,
      );
    });

    testWidgets('应用大字体开关强制 compact', (tester) async {
      expect(
        await densityOf(tester, width: 900, forceCompact: true),
        RecipeCardDensity.compact,
      );
    });
  });

  group('卡片按密度降级', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required double width,
    }) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: <Widget>[
                RecipeCard(doc: _doc(), onTap: () {}),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('窄屏：隐藏份数与标签数，只留名称与时长', (tester) async {
      await pumpCard(tester, width: 320);

      expect(find.text('番茄炒蛋'), findsOneWidget);
      expect(find.textContaining('15 分钟'), findsOneWidget);
      expect(find.textContaining('份'), findsNothing);
      expect(find.textContaining('个标签'), findsNothing);
    });

    testWidgets('常规宽度：显示份数与标签数', (tester) async {
      await pumpCard(tester, width: 390);

      expect(find.textContaining('2 份'), findsOneWidget);
      expect(find.textContaining('4 个标签'), findsOneWidget);
    });

    testWidgets('宽屏：标签展示数比常规多一个', (tester) async {
      await pumpCard(tester, width: 800);

      // 常规最多 3 个标签 → 第 4 个折叠成 +1；宽屏最多 4 个 → 不折叠。
      expect(find.text('+1'), findsNothing);
    });
  });
}
