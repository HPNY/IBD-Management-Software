import 'package:flutter/material.dart';

import '../../core/parse/parse_review.dart';

/// V13-15：解析待核对队列（PRD §2.1.6.1）。
///
/// 用途：解析失败或「一个指标都没解析出」的报告集中列在这里，人工补齐后
/// 标记为已修正并移出待核对；同一文件重复失败只累加失败次数，不新增行。
class ParseReviewPage extends StatefulWidget {
  const ParseReviewPage({super.key, this.repo});

  /// 测试可注入；默认读本机库。
  final ParseReviewQueueRepository? repo;

  @override
  State<ParseReviewPage> createState() => _ParseReviewPageState();
}

class _ParseReviewPageState extends State<ParseReviewPage> {
  late final ParseReviewQueueRepository _repo =
      widget.repo ?? ParseReviewQueueRepository();

  ParseReviewStatus? _filter;
  List<ParseReviewEntry> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final list = await _repo.list(status: _filter);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _entries = const [];
        _loading = false;
      });
    }
  }

  Future<void> _markFixed(ParseReviewEntry e) async {
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('标记已人工修正'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('文件：${e.fileName}', style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              const Text(
                '确认已在检验录入页手工补齐这份报告的指标？备注只作记录，不影响判定。',
                style: TextStyle(fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  hintText: '例如：已在录入页手工补录 7 项',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('标记已修正'),
            ),
          ],
        );
      },
    );
    if (note == null) return;
    await _repo.markManualFixed(e.id, note: note.isEmpty ? null : note);
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已移出待核对：${e.fileName}')),
    );
  }

  Future<void> _reopen(ParseReviewEntry e) async {
    await _repo.reopen(e.id);
    await _reload();
  }

  Future<void> _remove(ParseReviewEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条核对记录？'),
        content: Text('仅删除待核对记录「${e.fileName}」，不影响已保存的检验数据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _repo.remove(e.id);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('解析待核对'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: _reload,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '解析失败或未解析出任何指标的报告会出现在这里。'
              '补齐后标记「已人工修正」，同一文件重复失败只累加次数、不重复占行。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('全部'),
                  selected: _filter == null,
                  onSelected: (_) {
                    setState(() {
                      _filter = null;
                      _loading = true;
                    });
                    _reload();
                  },
                ),
                const SizedBox(width: 8),
                for (final s in ParseReviewStatus.values) ...[
                  FilterChip(
                    label: Text(s.label),
                    selected: _filter == s,
                    onSelected: (_) {
                      setState(() {
                        _filter = s;
                        _loading = true;
                      });
                      _reload();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            '暂无待核对记录。\n解析失败或未解析出指标时会自动记录在这里。',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _entries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _EntryCard(
                          entry: _entries[i],
                          onFixed: () => _markFixed(_entries[i]),
                          onReopen: () => _reopen(_entries[i]),
                          onRemove: () => _remove(_entries[i]),
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.onFixed,
    required this.onReopen,
    required this.onRemove,
  });

  final ParseReviewEntry entry;
  final VoidCallback onFixed;
  final VoidCallback onReopen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pending = entry.isPending;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.fileName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: pending
                        ? scheme.errorContainer
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    entry.status.label,
                    style: TextStyle(
                      fontSize: 11,
                      color: pending
                          ? scheme.onErrorContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '缺失：${entry.missingLabel}',
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            if ((entry.reason ?? '').isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                '原因：${entry.reason}',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 2),
            Text(
              '加入：${_formatDate(entry.addedAt)} · 失败 ${entry.failCount} 次',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            if ((entry.note ?? '').isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                '备注：${entry.note}',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                if (pending)
                  TextButton.icon(
                    onPressed: onFixed,
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('标记已人工修正'),
                  ),
                if (!pending)
                  TextButton.icon(
                    onPressed: onReopen,
                    icon: const Icon(Icons.replay, size: 18),
                    label: const Text('重新打开'),
                  ),
                TextButton.icon(
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('删除记录'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}
