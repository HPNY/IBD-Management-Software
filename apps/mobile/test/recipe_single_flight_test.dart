// 评审回归：内容包加载器的单飞语义。
//
// 来源：`recipe_about_page` 的「重新导入」按钮可被连点，且修复可能与启动校验撞车。
// 修复前 `repair()` 没有单飞，两个并发事务会同时删写同一批内容表。

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/recipe/recipe_asset_source.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_status.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'recipe_support/content_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeContentFixture fixture;
  late Database db;
  late RecipeContentLoader loader;

  setUp(() async {
    fixture = await RecipeContentFixture.create(name: 'recipe_single_flight');
    db = await openContentTestDb('recipe_single_flight');
    loader = RecipeContentLoader(
      database: db,
      source: RecipeAssetSource.directory(fixture.root),
    );
    addTearDown(() async {
      await db.close();
      await databaseFactoryFfi.deleteDatabase(db.path);
      await fixture.dispose();
    });
  });

  test('load 与 repair 并发：拿到同一个 Future（共用单飞槽）', () async {
    final loading = loader.load();
    final repairing = loader.repair();

    expect(identical(loading, repairing), isTrue,
        reason: 'repair 不应另起一次导入');

    final result = await loading;
    expect(result.status, RecipeContentStatus.ready);
    expect(result.recipeCount, 535);
  });

  test('连续两次 repair 并发：同样只跑一次', () async {
    final first = loader.repair();
    final second = loader.repair();

    expect(identical(first, second), isTrue);
    expect((await first).status, RecipeContentStatus.ready);
  });

  test('单飞槽在结束后释放：下一次调用是新的 Future', () async {
    await loader.load();

    final again = loader.repair();
    expect((await again).status, RecipeContentStatus.ready);

    // 再调一次应当重新执行（而不是复用已完成的 Future）。
    final third = loader.repair();
    expect(identical(again, third), isFalse);
    expect((await third).status, RecipeContentStatus.ready);
  });

  test('并发导入后内容不重复：recipe 仍是 535 行', () async {
    await Future.wait<void>(<Future<Object?>>[
      loader.load(),
      loader.repair(),
      loader.repair(),
    ]);

    expect(await rowCount(db, 'recipe'), 535);
    expect(await rowCount(db, 'label'), 53);
    expect(await rowCount(db, 'recipe_label'), greaterThan(0));
  });
}
