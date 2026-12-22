/// 待办仓储（V13-37）：命中落库、完成留痕、按事件去重。
library;

import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../db/local_db.dart';
import '../rules/warning_rules.dart';
import 'todo.dart';

/// 页面依赖的最小接口：测试可注入内存实现，避免真实数据库。
abstract class TodoStore {
  Future<TodoSyncResult> syncHits(Iterable<WarningHit> hits);

  Future<List<TodoItem>> list({TodoStatus? status});

  Future<int> countPending();

  Future<void> complete(String id, {String? note});

  Future<void> reopen(String id);

  Future<int> clearCompleted();
}

class TodoRepository implements TodoStore {
  TodoRepository({Database? database}) : _database = database;

  static const String table = 'todos';

  final Database? _database;

  Future<Database> get _db async {
    final injected = _database;
    if (injected != null) return injected;
    return LocalDb.instance.database;
  }

  /// 把当前命中同步成待办：新事件新增，已存在的事件只更新文案与级别，
  /// 不动完成状态（用户已完成的老事件不会因为文案微调而「复活」）。
  @override
  Future<TodoSyncResult> syncHits(Iterable<WarningHit> hits) async {
    final db = await _db;
    var created = 0;
    var updated = 0;
    await db.transaction((txn) async {
      for (final hit in hits) {
        final draft = todoDraftFromHit(hit);
        final existing = await txn.query(
          table,
          where: 'dedupe_key = ?',
          whereArgs: [draft.dedupeKey],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert(table, {
            'id': const Uuid().v4(),
            'rule_code': hit.rule.code,
            'dedupe_key': draft.dedupeKey,
            'title': draft.title,
            'detail': draft.detail,
            'evidence': draft.evidence,
            'level': draft.level,
            'status': todoStatusCode(TodoStatus.pending),
            'created_at': DateTime.now().toIso8601String(),
          });
          created++;
        } else {
          await txn.update(
            table,
            {
              'title': draft.title,
              'detail': draft.detail,
              'evidence': draft.evidence,
              'level': draft.level,
            },
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
          updated++;
        }
      }
    });
    return TodoSyncResult(created: created, updated: updated);
  }

  /// 按状态列出待办（默认全部，未完成在前、创建时间倒序）。
  @override
  Future<List<TodoItem>> list({TodoStatus? status}) async {
    final db = await _db;
    final rows = await db.query(
      table,
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : [todoStatusCode(status)],
      orderBy:
          'CASE status WHEN \'pending\' THEN 0 ELSE 1 END, created_at DESC',
    );
    return rows.map(TodoItem.fromRow).toList();
  }

  Future<TodoItem?> byId(String id) async {
    final db = await _db;
    final rows =
        await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return TodoItem.fromRow(rows.first);
  }

  @override
  Future<int> countPending() async {
    final db = await _db;
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM $table WHERE status = \'pending\'');
    if (rows.isEmpty) return 0;
    final n = rows.first['n'];
    return n is int ? n : int.tryParse('$n') ?? 0;
  }

  /// 完成留痕：写完成时间与备注（可选），幂等。
  @override
  Future<void> complete(String id, {String? note}) async {
    final db = await _db;
    await db.update(
      table,
      {
        'status': todoStatusCode(TodoStatus.done),
        'completed_at': DateTime.now().toIso8601String(),
        'note':
            note == null ? null : (note.trim().isEmpty ? null : note.trim()),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 重新打开：清完成时间，保留备注。
  @override
  Future<void> reopen(String id) async {
    final db = await _db;
    await db.update(
      table,
      {'status': todoStatusCode(TodoStatus.pending), 'completed_at': null},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 只删已完成项（清空界面用，不动未完成待办）。
  @override
  Future<int> clearCompleted() async {
    final db = await _db;
    return db.delete(
      table,
      where: 'status = ?',
      whereArgs: [todoStatusCode(TodoStatus.done)],
    );
  }
}
