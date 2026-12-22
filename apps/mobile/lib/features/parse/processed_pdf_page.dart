import 'package:flutter/material.dart';

import '../../core/parse/processed_pdf.dart';

/// V13-16：已处理 PDF 清单（PRD §2.1.6.2）。
///
/// 「用完即删」只删云端原件，本清单保留「这份报告处理过没有、解析出了什么」，
/// 否则删掉原件之后就再也无法回答这个问题。按处理日期倒序分页。
class ProcessedPdfPage extends StatefulWidget {
  const ProcessedPdfPage({super.key, this.repo});

  final ProcessedPdfRepository? repo;

  @override
  State<ProcessedPdfPage> createState() => _ProcessedPdfPageState();
}

class _ProcessedPdfPageState extends State<ProcessedPdfPage> {
  static const int _pageSize = 20;

  late final ProcessedPdfRepository _repo =
      widget.repo ?? ProcessedPdfRepository();

  ProcessedPdfStatus? _status;
  final List<ProcessedPdfEntry> _entries = [];
  bool _loading = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _hasMore = true;
    });
    final rows = await _repo.list(
      status: _status,
      limit: _pageSize,
      offset: 0,
    );
    if (!mounted) return;
    setState(() {
      _entries
        ..clear()
        ..addAll(rows);
      _loading = false;
      _hasMore = rows.length >= _pageSize;
    });
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    setState(() => _loading = true);
    final rows = await _repo.list(
      status: _status,
      limit: _pageSize,
      offset: _entries.length,
    );
    if (!mounted) return;
    setState(() {
      _entries.addAll(rows);
      _loading = false;
      _hasMore = rows.length >= _pageSize;
    });
  }

  Future<void> _changeStatus(ProcessedPdfEntry e, ProcessedPdfStatus s) async {
    await _repo.markStatus(e.id, s);
    if (!mounted) return;
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已标记为「${s.label}」：${e.fileName}')),
    );
  }

  Future<void> _remove(ProcessedPdfEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条处理记录？'),
        content: Text(
          '只删除「${e.fileName}」的处理痕迹，不影响已保存的检验数据。\n'
          '删除后无法再回答「这份报告处理过没有」，仅在记录有误时使用。',
        ),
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
    if (!mounted) return;
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('已处理 PDF 清单')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '「用完即删」只删云端原件，这里保留处理痕迹与解析结果摘要。\n'
              '去重键：检验＝日期+项目；检查＝日期+类型。同名同大小判为重复。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FilterChip(
                    label: const Text('全部'),
                    selected: _status == null,
                    onSelected: (_) {
                      _status = null;
                      _reload();
                    },
                  ),
                ),
                for (final s in ProcessedPdfStatus.all)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FilterChip(
                      label: Text(s.label),
                      selected: _status == s,
                      onSelected: (_) {
                        _status = s;
                        _reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (_loading && _entries.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_entries.isEmpty)
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    '暂无已处理记录。\n解析报告后会自动记录文件名、大小、去重键与解析结果。',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: _entries.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index == _entries.length) {
                    if (!_hasMore) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: OutlinedButton(
                        onPressed: _loading ? null : _loadMore,
                        child:
                            Text(_loading ? '加载中…' : '加载更多（每页 $_pageSize 条）'),
                      ),
                    );
                  }
                  return _ProcessedCard(
                    entry: _entries[index],
                    onStatus: (s) => _changeStatus(_entries[index], s),
                    onRemove: () => _remove(_entries[index]),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ProcessedCard extends StatelessWidget {
  const _ProcessedCard({
    required this.entry,
    required this.onStatus,
    required this.onRemove,
  });

  final ProcessedPdfEntry entry;
  final ValueChanged<ProcessedPdfStatus> onStatus;
  final VoidCallback onRemove;

  Color _color(ColorScheme scheme) {
    switch (entry.status) {
      case ProcessedPdfStatus.done:
        return Colors.green.shade700;
      case ProcessedPdfStatus.updated:
        return Colors.blue.shade700;
      case ProcessedPdfStatus.skippedDuplicate:
        return Colors.orange.shade800;
      case ProcessedPdfStatus.failed:
        return scheme.error;
      case ProcessedPdfStatus.pending:
        return Colors.grey.shade700;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    entry.fileName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: _color(scheme).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    entry.status.label,
                    style: TextStyle(
                      fontSize: 12,
                      color: _color(scheme),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '更改状态或删除',
                  onSelected: (v) {
                    if (v == '__remove__') {
                      onRemove();
                      return;
                    }
                    onStatus(processedPdfStatusFromCode(v));
                  },
                  itemBuilder: (ctx) => [
                    for (final s in ProcessedPdfStatus.all)
                      PopupMenuItem(
                        value: s.code,
                        child: Text('标记为「${s.label}」'),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: '__remove__',
                      child: Text('删除这条记录'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${entry.kind.label} · ${entry.reportDate.isEmpty ? '日期未记录' : entry.reportDate} · ${entry.fileSizeLabel}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 2),
            Text(
              '去重键：${entry.dedupeKey.isEmpty ? '未记录' : entry.dedupeKey}',
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              '处理：${_formatDateTime(entry.processedAt)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Text('解析结果：${entry.resultText}'),
            if ((entry.note ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '备注：${entry.note}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatDateTime(DateTime at) {
  if (at.millisecondsSinceEpoch == 0) return '未记录';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}:${two(at.minute)}';
}
