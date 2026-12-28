import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ibd_mobile/core/db/local_db.dart';

/// 仓库里**真实**的内容包目录（`flutter test` 的工作目录就是 `apps/mobile`）。
const String kRealRecipeAssetDir = 'assets/recipe';

/// 真实内容包夹具：把 `apps/mobile/assets/recipe/` 复制到临时目录，
/// 用例直接在副本上「改坏一个字节」，不碰仓库文件。
///
/// 不用精简夹具：只有真实数据（535 道 / 53 标签 / 27 营养）才能暴露
/// 空串、null、单位占位符、冲突角标这类真实形态的问题。
class RecipeContentFixture {
  RecipeContentFixture._(this.root);

  /// 临时目录绝对路径。
  final String root;

  static Future<RecipeContentFixture> create({String name = 'recipe_pack'}) async {
    final dir = Directory.systemTemp.createTempSync('ibders_$name');
    final source = Directory(kRealRecipeAssetDir);
    if (!source.existsSync()) {
      throw StateError(
          '找不到真实内容包：${source.absolute.path}（工作目录应为 apps/mobile）');
    }
    for (final entity in source.listSync()) {
      if (entity is File) {
        entity.copySync(p.join(dir.path, p.basename(entity.path)));
      }
    }
    return RecipeContentFixture._(dir.path);
  }

  File file(String name) => File(p.join(root, name));

  /// 读回的原始字节（用于独立比对，不复用被测代码）。
  Uint8List bytes(String name) => file(name).readAsBytesSync();

  Map<String, dynamic> manifest() =>
      jsonDecode(file('manifest.json').readAsStringSync())
          as Map<String, dynamic>;

  List<dynamic> recipes() =>
      jsonDecode(file('recipes.json').readAsStringSync()) as List<dynamic>;

  /// 把文件里**一个字节**翻转（长度不变）：校验和必然不符。
  ///
  /// 返回被改的位置，便于断言「确实只改了一个字节」。
  int corruptOneByte(String name, {int offset = 1000}) {
    final data = file(name).readAsBytesSync();
    final at = offset < data.length ? offset : data.length ~/ 2;
    data[at] = data[at] ^ 0x01;
    file(name).writeAsBytesSync(data);
    return at;
  }

  /// 改 manifest 的字段（manifest 不在 checksum 覆盖范围内，改了不影响校验和）。
  void editManifest(void Function(Map<String, dynamic> manifest) mutate) {
    final json = manifest();
    mutate(json);
    file('manifest.json').writeAsStringSync(jsonEncode(json));
  }

  /// 用仓库里的真实文件覆盖回去（等价于「重装 / 修复成功」）。
  void restoreFromRepo() {
    for (final entity in Directory(kRealRecipeAssetDir).listSync()) {
      if (entity is File) {
        entity.copySync(p.join(root, p.basename(entity.path)));
      }
    }
  }

  Future<void> dispose() async {
    final dir = Directory(root);
    if (dir.existsSync()) await dir.delete(recursive: true);
  }
}

/// 打开一个临时 ffi 库：内容表由被测代码自己建
/// （[LocalDb.ensureRecipeContentTables]），与生产一致开启外键。
Future<Database> openContentTestDb(String name) async {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;
  final path = p.join(
    await factory.getDatabasesPath(),
    'ibders_${name}_${DateTime.now().microsecondsSinceEpoch}.db',
  );
  await factory.deleteDatabase(path);
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    ),
  );
}

/// 库里的全部表名（排除 sqflite 自带元数据表）。
Future<Set<String>> tableNames(Database db) async {
  final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'");
  return rows
      .map((row) => '${row['name']}')
      .where((name) => !name.startsWith('sqlite_') && name != 'android_metadata')
      .toSet();
}

/// 库里的全部索引名。
Future<Set<String>> indexNames(Database db) async {
  final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index'");
  return rows.map((row) => '${row['name']}').toSet();
}

/// 单表行数。
Future<int> rowCount(Database db, String table) async {
  final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
  return (rows.first['c'] as num?)?.toInt() ?? 0;
}

/// 任何可能表达「用户数据」的表名（需求明确禁止收藏 / 最近查看 / 筛选历史）。
final RegExp kUserDataTablePattern = RegExp(
  r'favorite|favourite|bookmark|recent|history|user_|user$|filter_history|collection',
  caseSensitive: false,
);
