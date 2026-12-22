/// 待办中心页面（V13-37）：规则命中 → 待办项，可完成留痕，按事件去重。
library;

import 'package:flutter/material.dart';

import '../../core/rules/warning_rules.dart';
import '../../core/todo/todo.dart';
import '../../core/todo/todo_repository.dart';
import '../../core/ui/state_views.dart';

class TodoPage extends StatefulWidget {
  const TodoPage({super.key, this.loader, this.store});

  /// 测试可注入，避免 widget 测试里打开真实数据库。
  final Future<WarningInputs> Function()? loader;
  final TodoStore? store;

  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  late final TodoStore _store = widget.store ?? TodoRepository();
  List<TodoItem> _pending = const [];
  List<TodoItem> _done = const [];
  bool _loading = true;
  String? _error;
  int _created = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inputs = widget.loader != null
          ? await widget.loader!()
          : await loadWarningInputs();
      final hits = evaluateWarningRules(inputs);
      final result = await _store.syncHits(hits);
      final pending = await _store.list(status: TodoStatus.pending);
      final done = await _store.list(status: TodoStatus.done);
      if (!mounted) return;
      setState(() {
        _pending = pending;
        _done = done;
        _created = result.created;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        // P1-5：错误文案经 ibdErrorMessage 单点转换。
        _error = ibdErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _complete(TodoItem item) async {
    final ctrl = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('完成待办：${item.title}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.detail),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                hintText: '例如：已复诊 / 已在门诊完成',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '完成后会留下时间；同一事件下次命中不会再生成新待办。',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('标记完成'),
          ),
        ],
      ),
    );
    if (note == null) return;
    await _store.complete(item.id, note: note);
    await _load();
  }

  Future<void> _reopen(TodoItem item) async {
    await _store.reopen(item.id);
    await _load();
  }

  Future<void> _clearDone() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空已完成'),
        content: const Text('只删除已完成的待办，未完成的会保留。删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.clearCompleted();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('待办中心'),
        actions: [
          if (_done.isNotEmpty)
            IconButton(
              tooltip: '清空已完成',
              onPressed: _loading ? null : _clearDone,
              icon: const Icon(Icons.cleaning_services_outlined),
            ),
          IconButton(
            tooltip: '重新评估',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                // P1-5：读取失败时顶部显示行内错误条 + 重试。
                if (_error != null)
                  IbdInlineError(message: _error!, onRetry: _load),
                Card(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '待办 ${_pending.length} 条 · 已完成 ${_done.length} 条',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _created > 0
                              ? '本次同步新增 $_created 条（同一事件不会重复生成）。'
                              : '规则命中会自动生成待办；同一事件重复触发不重复生成。',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (_error == null && _pending.isEmpty && _done.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Center(
                        child: Text(
                          '暂无待办。规则命中后会自动出现在这里。',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
                if (_pending.isNotEmpty) ...[
                  const _SectionTitle('待办'),
                  for (final item in _pending)
                    _TodoCard(
                      item: item,
                      onPrimary: () => _complete(item),
                      primaryLabel: '完成',
                    ),
                ],
                if (_done.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const _SectionTitle('已完成'),
                  for (final item in _done)
                    _TodoCard(
                      item: item,
                      onPrimary: () => _reopen(item),
                      primaryLabel: '重新打开',
                    ),
                ],
                const SizedBox(height: 18),
                const Text(
                  '待办只提示、不给诊疗建议；完成后保留时间，便于复诊时回顾。',
                  style: TextStyle(fontSize: 12, height: 1.5),
                ),
              ],
            ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      );
}

class _TodoCard extends StatelessWidget {
  const _TodoCard({
    required this.item,
    required this.onPrimary,
    required this.primaryLabel,
  });

  final TodoItem item;
  final VoidCallback onPrimary;
  final String primaryLabel;

  @override
  Widget build(BuildContext context) {
    final color = switch (item.level) {
      'alert' => const Color(0xFFDC2626),
      'watch' => const Color(0xFFD97706),
      _ => const Color(0xFF0F766E),
    };
    final done = item.isDone;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  done
                      ? Icons.check_circle_outline
                      : Icons.radio_button_unchecked,
                  size: 18,
                  color: done ? const Color(0xFF0F766E) : color,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      decoration: done
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    todoLevelLabel(item.level),
                    style: TextStyle(
                      fontSize: 11,
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (item.detail.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(item.detail),
            ],
            if (item.evidence.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '依据：${item.evidence}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            if (done && item.completedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                '完成于 ${item.completedAt!.replaceFirst('T', ' ').split('.').first}',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            if (done && (item.note ?? '').isNotEmpty) ...[
              const SizedBox(height: 2),
              Text('备注：${item.note}', style: const TextStyle(fontSize: 12)),
            ],
            Align(
              alignment: Alignment.centerRight,
              child:
                  TextButton(onPressed: onPrimary, child: Text(primaryLabel)),
            ),
          ],
        ),
      ),
    );
  }
}
