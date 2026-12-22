import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/rules/warning_rules.dart';
import 'package:ibd_mobile/core/todo/todo.dart';
import 'package:ibd_mobile/core/todo/todo_repository.dart';
import 'package:ibd_mobile/features/todo/todo_page.dart';

class _FakeTodoStore implements TodoStore {
  final List<TodoItem> items = [];
  var syncCalls = 0;

  @override
  Future<TodoSyncResult> syncHits(Iterable<WarningHit> hits) async {
    syncCalls++;
    var created = 0;
    for (final hit in hits) {
      final draft = todoDraftFromHit(hit);
      final index = items.indexWhere((i) => i.dedupeKey == draft.dedupeKey);
      if (index < 0) {
        items.add(
          TodoItem(
            id: 't${items.length + 1}',
            ruleCode: hit.rule.code,
            dedupeKey: draft.dedupeKey,
            title: draft.title,
            detail: draft.detail,
            evidence: draft.evidence,
            level: draft.level,
            createdAt: '2026-12-21T09:00:00.000',
          ),
        );
        created++;
      } else {
        items[index] = TodoItem(
          id: items[index].id,
          ruleCode: items[index].ruleCode,
          dedupeKey: items[index].dedupeKey,
          title: draft.title,
          detail: draft.detail,
          evidence: draft.evidence,
          level: draft.level,
          status: items[index].status,
          note: items[index].note,
          createdAt: items[index].createdAt,
          completedAt: items[index].completedAt,
        );
      }
    }
    return TodoSyncResult(created: created);
  }

  @override
  Future<List<TodoItem>> list({TodoStatus? status}) async =>
      items.where((i) => status == null || i.status == status).toList();

  @override
  Future<int> countPending() async =>
      items.where((i) => i.status == TodoStatus.pending).length;

  @override
  Future<void> complete(String id, {String? note}) async {
    final index = items.indexWhere((i) => i.id == id);
    if (index < 0) return;
    final old = items[index];
    items[index] = TodoItem(
      id: old.id,
      ruleCode: old.ruleCode,
      dedupeKey: old.dedupeKey,
      title: old.title,
      detail: old.detail,
      evidence: old.evidence,
      level: old.level,
      status: TodoStatus.done,
      note: note,
      createdAt: old.createdAt,
      completedAt: '2026-12-21T10:00:00.000',
    );
  }

  @override
  Future<void> reopen(String id) async {
    final index = items.indexWhere((i) => i.id == id);
    if (index < 0) return;
    final old = items[index];
    items[index] = TodoItem(
      id: old.id,
      ruleCode: old.ruleCode,
      dedupeKey: old.dedupeKey,
      title: old.title,
      detail: old.detail,
      evidence: old.evidence,
      level: old.level,
      status: TodoStatus.pending,
      note: old.note,
      createdAt: old.createdAt,
    );
  }

  @override
  Future<int> clearCompleted() async {
    final before = items.length;
    items.removeWhere((i) => i.isDone);
    return before - items.length;
  }
}

Future<WarningInputs> _inputs() async => const WarningInputs(
      labs: [
        {
          'name_norm': '淋巴细胞',
          'value': 0.9,
          'date': '2026-12-01',
          'flag': 'low',
        },
      ],
    );

void main() {
  testWidgets('待办页：命中生成待办，可完成并留痕', (tester) async {
    final store = _FakeTodoStore();
    await tester.pumpWidget(
      MaterialApp(
        home: TodoPage(loader: _inputs, store: store),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('1. 感染风险'), findsOneWidget);
    expect(find.textContaining('待办 1 条'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '已在门诊补打');
    await tester.tap(find.text('标记完成'));
    await tester.pumpAndSettle();

    expect(store.items.single.isDone, isTrue);
    expect(store.items.single.note, '已在门诊补打');
    expect(find.text('已完成'), findsOneWidget);
    expect(find.textContaining('待办 0 条'), findsOneWidget);
    expect(find.text('重新打开'), findsOneWidget);
  });

  testWidgets('待办页：同事件重复进入不重复生成', (tester) async {
    final store = _FakeTodoStore();
    await tester.pumpWidget(
      MaterialApp(home: TodoPage(loader: _inputs, store: store)),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('重新评估'));
    await tester.pumpAndSettle();
    expect(store.items.length, 1);
    expect(store.syncCalls, 2);
  });

  testWidgets('待办页：无命中时给中性空态', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TodoPage(
          loader: () async => const WarningInputs(),
          store: _FakeTodoStore(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('暂无待办'), findsOneWidget);
    expect(find.text('待办 0 条 · 已完成 0 条'), findsOneWidget);
  });
}
