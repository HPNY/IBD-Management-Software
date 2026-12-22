import 'package:flutter/material.dart';

import '../../core/records/disease_facts.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// R14-02：疾病事件记录页（确诊 / 复发 / 并发症，PRD §2.4.1）。
///
/// 只记录「发生过什么」：日期、类型、自述描述、备注。
/// 不写严重度分级、不写预后、不给治疗建议；时间轴由
/// `TimelineEventRepository.syncIncremental()` 从 disease_events 表补齐（权重 85）。
class DiseaseEventPage extends StatefulWidget {
  const DiseaseEventPage({super.key, this.repo});

  final DiseaseEventRepository? repo;

  @override
  State<DiseaseEventPage> createState() => _DiseaseEventPageState();
}

class _DiseaseEventPageState extends State<DiseaseEventPage> {
  late final DiseaseEventRepository _repo =
      widget.repo ?? DiseaseEventRepository();

  List<Map<String, dynamic>> _rows = const [];
  DiseaseEventType? _filter;
  bool _loading = true;
  String? _note;
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.listAll();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        // P1-5：错误文案经单点函数转换，不再直接拼异常原文。
        _note = ibdErrorMessage(e);
      });
    }
  }

  /// 关键词过滤后的集合（不含类型筛选）。
  ///
  /// chip 计数与列表共用同一份数据：否则搜「复发」时 chip 还显示全部计数，
  /// 会让人以为搜索没生效。
  List<Map<String, dynamic>> get _searched => [
        for (final r in _rows)
          if (recordMatchesQuery(r, _query)) r
      ];

  List<Map<String, dynamic>> get _visible => [
        for (final r in _searched)
          if (_filter == null || diseaseEventTypeOfRow(r) == _filter) r
      ];

  int _countOf(DiseaseEventType t) => [
        for (final r in _searched)
          if (diseaseEventTypeOfRow(r) == t) r
      ].length;

  void _clearQuery() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _add() async {
    final draft = await showDialog<DiseaseEventDraft>(
      context: context,
      builder: (_) => const _DiseaseEventDialog(),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.insert(
        date: draft.date,
        type: draft.type.code,
        description: draft.description,
        note: draft.note,
      ),
      successMessage: () => '已记录一次${draft.type.label}，时间轴会同步出现',
      onChanged: _load,
    );
  }

  /// P1-4：编辑既有事件，复用新增弹窗（[initial] 回填）。
  Future<void> _edit(Map<String, dynamic> row) async {
    final id = '${row['id']}';
    final draft = await showDialog<DiseaseEventDraft>(
      context: context,
      builder: (_) => _DiseaseEventDialog(initial: row),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.update(
        id: id,
        date: draft.date,
        type: draft.type.code,
        description: draft.description,
        note: draft.note,
      ),
      successMessage: () => '已更新这条${draft.type.label}',
      onChanged: _load,
    );
  }

  /// P2-B：删除走统一确认 + 5 秒撤销；repository 同步清时间轴投影。
  Future<void> _delete(Map<String, dynamic> row) => deleteRecordWithUndo(
        context,
        label: '疾病事件',
        detail: _describe(row),
        delete: () => _repo.deleteById('${row['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  String _describe(Map<String, dynamic> row) {
    final date = '${row['event_date'] ?? '未记录日期'}';
    final type = diseaseEventTypeOfRow(row)?.label ?? '未记录类型';
    return '$date · $type';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('疾病事件')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '只记事实：确诊 / 复发 / 并发症各记一条。不写分级、不写预后、不给治疗建议。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip(context, '全部', _filter == null, () {
                        setState(() => _filter = null);
                      }),
                      for (final t in kDiseaseEventTypes) ...[
                        const SizedBox(width: 8),
                        _filterChip(
                          context,
                          '${t.label} ${_countOf(t)}',
                          _filter == t,
                          () => setState(() => _filter = t),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_note != null)
                  IbdInlineError(message: _note!, onRetry: _load),
                const SizedBox(height: 8),
                RecordSearchField(
                  controller: _search,
                  hintText: '搜索描述或备注',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ],
            ),
          ),
          Expanded(child: _body(context)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('记录一次疾病事件'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(
    BuildContext context,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final rows = _visible;
    // P1-5：读取失败时不能同时显示「暂无疾病事件」，否则用户会以为没记过。
    if (rows.isEmpty) {
      // 读取失败：只留顶部那条行内错误，不叠加任何空态文案。
      if (_note != null) return const SizedBox.shrink();
      // P2-C 硬约束 7：有数据但搜不到 ≠ 没数据。
      // 只在「确实搜了」时才说搜不到；筛选把列表滤空要留给下面的空态文案，
      // 否则用户会以为记录丢了（P2-C 硬约束 7）。
      if (_rows.isNotEmpty && _query.trim().isNotEmpty) {
        return RecordNoMatchView(query: _query, onClear: _clearQuery);
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.report_gmailerrorred_outlined,
                size: 40,
                color: context.ibd.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                _filter == null
                    ? '暂无疾病事件。\n记录确诊 / 复发 / 并发症后，时间轴会自动出现。'
                    : '还没有${_filter!.label}记录。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: context.ibd.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _DiseaseEventCard(
        row: rows[i],
        onEdit: () => _edit(rows[i]),
        onDelete: () => _delete(rows[i]),
      ),
    );
  }
}

DiseaseEventType? diseaseEventTypeOfRow(Map<String, dynamic> row) =>
    diseaseEventTypeFromCode('${row['event_type'] ?? ''}');

class _DiseaseEventCard extends StatelessWidget {
  const _DiseaseEventCard({
    required this.row,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> row;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final type = diseaseEventTypeOfRow(row);
    final description = '${row['description'] ?? ''}'.trim();
    final note = '${row['note'] ?? ''}'.trim();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.ibd.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  type?.label ?? '未记录类型',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${row['event_date'] ?? '未记录日期'}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.ibd.textSecondary,
                ),
              ),
              const Spacer(),
              RecordActionsMenu(onEdit: onEdit, onDelete: onDelete),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description.isEmpty ? '未填写描述' : description,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: description.isEmpty ? context.ibd.textSecondary : null,
            ),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '备注：$note',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: context.ibd.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class DiseaseEventDraft {
  const DiseaseEventDraft({
    required this.date,
    required this.type,
    required this.description,
    required this.note,
  });

  final String date;
  final DiseaseEventType type;
  final String description;
  final String note;
}

class _DiseaseEventDialog extends StatefulWidget {
  const _DiseaseEventDialog({this.initial});

  /// 编辑时传入被编辑行；null 表示新增。
  final Map<String, dynamic>? initial;

  @override
  State<_DiseaseEventDialog> createState() => _DiseaseEventDialogState();
}

class _DiseaseEventDialogState extends State<_DiseaseEventDialog> {
  DiseaseEventType _type = DiseaseEventType.diagnosis;
  late final _date = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'event_date'),
  );
  late final _description = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'description'),
  );
  late final _note = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'note'),
  );
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      _type = diseaseEventTypeFromCode(
            recordRowText(widget.initial!, 'event_type'),
          ) ??
          DiseaseEventType.diagnosis;
    }
  }

  @override
  void dispose() {
    _date.dispose();
    _description.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2015, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: '选择事件日期',
    );
    if (picked == null) return;
    setState(() {
      _date.text = _iso(picked);
      _error = null;
    });
  }

  String _iso(DateTime d) {
    final m = '${d.month}'.padLeft(2, '0');
    final day = '${d.day}'.padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  void _submit() {
    if (_date.text.trim().isEmpty) {
      setState(() => _error = '请填写事件日期');
      return;
    }
    Navigator.of(context).pop(
      DiseaseEventDraft(
        date: _date.text.trim(),
        type: _type,
        description: _description.text,
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        recordEditorTitle(
          addTitle: '记录一次疾病事件',
          editing: _editing,
        ),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<DiseaseEventType>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: '类型',
                  helperText: '确诊 / 复发 / 并发症，只做分类与筛选',
                ),
                items: [
                  for (final t in kDiseaseEventTypes)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (v) =>
                    setState(() => _type = v ?? DiseaseEventType.diagnosis),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _date,
                decoration: InputDecoration(
                  labelText: '日期（yyyy-MM-dd）',
                  suffixIcon: IconButton(
                    tooltip: '选择日期',
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    onPressed: _pickDate,
                  ),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _description,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '描述（可选）',
                  hintText: '例如：确诊时肠镜见回肠末端纵行溃疡',
                  helperText: '只写发生的事实，不写判断与建议',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: '备注（可选）',
                  hintText: '例如：当时在门诊复查',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFB91C1C),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                kDiseaseEventAdvice,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
