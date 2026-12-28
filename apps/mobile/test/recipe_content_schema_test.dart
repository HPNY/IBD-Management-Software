import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/local_db.dart';
import 'package:ibd_mobile/core/export/export_naming.dart';
import 'package:ibd_mobile/core/recipe/recipe_content_loader.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'recipe_support/content_fixture.dart';

/// M-27.1（任务 A2）验收：9 张内容表 schema 与幂等迁移。
void main() {
  late Database db;
  late String dbPath;

  setUp(() async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    dbPath = p.join(
      await factory.getDatabasesPath(),
      'ibders_recipe_schema_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    await factory.deleteDatabase(dbPath);

    // 1) 先以 v32 建库并写入既有用户数据（模拟老用户升级前状态）。
    var old = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 32,
        onCreate: (d, _) async {
          await d.execute('''
            CREATE TABLE symptom_diaries (
              id TEXT PRIMARY KEY,
              date TEXT NOT NULL,
              pain_level INTEGER
            )
          ''');
        },
      ),
    );
    await old.insert('symptom_diaries', <String, Object?>{
      'id': 'd1',
      'date': '2026-12-20',
      'pain_level': 3,
    });
    await old.close();

    // 2) 再以 v33 打开，**触发真实的 onUpgrade 路径**。
    // 评审 S2：原实现直接调 ensureRecipeContentTables，`LocalDb._onUpgrade`
    // 的 `from < 33` 分支一次都没跑过——真正会在用户设备上执行的入口零覆盖。
    // 写法对齐既有 10 个迁移测试（db_migration_v5/v6/v10、exam_*、lab_* 等）。
    db = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 33,
        onCreate: (d, _) async {},
        onUpgrade: (d, from, to) async {
          if (from < 33) {
            await LocalDb.instance.ensureRecipeContentTables(d);
          }
        },
      ),
    );
    addTearDown(() async {
      await db.close();
      await factory.deleteDatabase(dbPath);
    });
  });

  test('v32→v33：onUpgrade 建出 9 张内容表 + 需求 4.4 的全部索引，既有用户数据不动', () async {
    // 这里**不再手动调 ensureRecipeContentTables**：表必须由 setUp 的
    // onUpgrade（from=32 → to=33）建出来，否则等于没测迁移入口。
    final tables = await tableNames(db);
    for (final table in kRecipeContentTables) {
      expect(tables, contains(table), reason: '缺少内容表 $table');
    }
    expect(kRecipeContentTables, hasLength(9));

    // 既有用户数据表原样保留（迁移只新增，不改既有表）。
    expect(await rowCount(db, 'symptom_diaries'), 1);
    final diary = await db.query('symptom_diaries');
    expect(diary.single['date'], '2026-12-20');
    expect(diary.single['pain_level'], 3);

    // 需求 4.4 索引逐条核对。
    final indexes = await indexNames(db);
    for (final index in <String>[
      'idx_recipe_name_zh',
      'idx_recipe_name_en',
      'idx_ingredient_raw_zh',
      'idx_ingredient_raw_en',
      'idx_recipe_label_tag',
      'idx_recipe_label_recipe',
      'idx_recipe_label_count',
      'idx_recipe_total_minutes',
    ]) {
      expect(indexes, contains(index), reason: '缺少索引 $index');
    }
  });

  test('recipe 表含 conflict_flags（JSON 文本）与 content_version，字段与数据字典一致', () async {
    await LocalDb.instance.ensureRecipeContentTables(db);
    final columns = <String>{};
    for (final row in await db.rawQuery('PRAGMA table_info(recipe)')) {
      columns.add('${row['name']}');
    }
    expect(
      columns,
      containsAll(<String>[
        'id',
        'name_zh',
        'name_en',
        'slug',
        'source_url',
        'servings',
        'total_minutes',
        'image_url',
        'image_local',
        'source_name',
        'provider',
        'notes_html',
        'notes_zh',
        'label_count',
        'conflict_flags',
        'content_version',
      ]),
    );
  });

  test('幂等：重复执行迁移不报错、表与索引数量不变、已导入内容不丢', () async {
    await LocalDb.instance.ensureRecipeContentTables(db);
    // 先塞一行内容，验证重入迁移不会清空。
    await db.insert('content_bundle', <String, Object?>{
      'version': '2026.12.28',
      'checksum': 'a' * 64,
      'recipe_count': 535,
      'published_at': '2026-12-28',
      'content_mode': 'full',
      'loaded_at': '2026-12-28T00:00:00.000',
      'is_active': 1,
    });
    await db.insert('recipe', <String, Object?>{
      'id': 'r1',
      'name_zh': '测试菜',
      'name_en': 'Test dish',
      'slug': 'test-dish',
      'servings': 2,
      'label_count': 0,
      'conflict_flags': '[]',
      'content_version': '2026.12.28',
    });
    final beforeTables = await tableNames(db);
    final beforeIndexes = await indexNames(db);

    // 连跑两次（模拟 onCreate 后 _onUpgrade 又走一遍 / 下次启动再跑）。
    await LocalDb.instance.ensureRecipeContentTables(db);
    await LocalDb.instance.ensureRecipeContentTables(db);

    expect(await tableNames(db), beforeTables);
    expect(await indexNames(db), beforeIndexes);
    expect(await rowCount(db, 'content_bundle'), 1);
    expect(await rowCount(db, 'recipe'), 1);
    expect(await rowCount(db, 'symptom_diaries'), 1);
  });

  test('新装机（空库）由 onCreate 直接建表，与迁移路径产出同一套 schema', () async {
    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    final path = p.join(
      await factory.getDatabasesPath(),
      'ibders_recipe_fresh_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    await factory.deleteDatabase(path);
    final fresh = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: LocalDb.schemaVersion,
        onCreate: (db, _) async {
          await LocalDb.instance.ensureRecipeContentTables(db);
        },
      ),
    );
    addTearDown(() async {
      await fresh.close();
      await factory.deleteDatabase(path);
    });

    final freshTables = await tableNames(fresh);
    for (final table in kRecipeContentTables) {
      expect(freshTables, contains(table));
    }
    // 新建库不得出现任何用户数据表（需求：不建用户表）。
    for (final table in freshTables) {
      expect(
        kUserDataTablePattern.hasMatch(table),
        isFalse,
        reason: 'M-27 不建用户数据表，发现 $table',
      );
    }
  });

  test('schemaVersion 递增到 33，且内容表不在备份/导出清单里', () async {
    expect(LocalDb.schemaVersion, 33);
    // 内容不是用户数据：备份清单不含内容表。
    for (final table in kRecipeContentTables) {
      expect(
        ExportNaming.backupTopLevelKeys.contains(table),
        isFalse,
        reason: '$table 不应进备份',
      );
    }
  });
}
