import 'package:flutter/material.dart';

import '../../core/records/immunization_facts.dart';
import '../../core/records/record_entities.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// V13-32：疫苗与感染筛查记录页（PRD §2.10）。
///
/// 只记录已经发生的接种与筛查：日期、类别、项目、剂次、结果、备注。
/// 不判断是否需要接种、不提示补种、不给建议——是否接种请咨询医生。
/// 时间轴由 `TimelineEventRepository.syncIncremental()` 从 immunizations 表补齐。
class ImmunizationPage extends StatefulWidget {
  const ImmunizationPage({super.key, this.repo});

  final ImmunizationRepository? repo;

  @override
  State<ImmunizationPage> createState() => _ImmunizationPageState();
}

class _ImmunizationPageState extends State<ImmunizationPage> {
  late final ImmunizationRepository _repo =
      widget.repo ?? ImmunizationRepository();

  List<Map<String, dynamic>> _rows = const [];
  ImmunizationCategory? _filter;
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
        // P1-5：重试成功后清掉上一次的行内错误。
        _note = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        // P1-5：错误文案经 ibdErrorMessage 单点转换，不再直接拼异常原文。
        _note = '读取记录失败：${ibdErrorMessage(e)}';
      });
    }
  }

  /// 关键词过滤后的集合（不含类别筛选）：chip 计数与列表共用，
  /// 否则搜索时 chip 还显示全部计数，会让人以为搜索没生效。
  List<Map<String, dynamic>> get _searched => [
        for (final r in _rows)
          if (recordMatchesQuery(r, _query)) r
      ];

  List<Map<String, dynamic>> get _visible => [
        for (final r in _searched)
          if (_filter == null || immunizationCategoryOfRow(r) == _filter) r
      ];

  int _countOf(ImmunizationCategory c) => [
        for (final r in _searched)
          if (immunizationCategoryOfRow(r) == c) r
      ].length;

  void _clearQuery() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _add() async {
    final draft = await showDialog<ImmunizationDraft>(
      context: context,
      builder: (_) => const _ImmunizationDialog(),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.insert(
        date: draft.date,
        category: draft.category.code,
        item: draft.item,
        doseNo: draft.doseNo,
        result: draft.result,
        note: draft.note,
      ),
      successMessage: () => immunizationSavedLabel(draft.category, draft.item),
      onChanged: _load,
    );
  }

  /// P1-4：编辑既有接种 / 筛查记录，复用新增弹窗（[initial] 回填）。
  Future<void> _edit(Map<String, dynamic> row) async {
    final id = '${row['id']}';
    final draft = await showDialog<ImmunizationDraft>(
      context: context,
      builder: (_) => _ImmunizationDialog(initial: row),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.update(
        id: id,
        date: draft.date,
        category: draft.category.code,
        item: draft.item,
        doseNo: draft.doseNo,
        result: draft.result,
        note: draft.note,
      ),
      successMessage: () => '已更新这条接种 / 筛查记录',
      onChanged: _load,
    );
  }

  /// P2-B：删除走统一确认 + 5 秒撤销；repository 同步清时间轴投影。
  Future<void> _delete(Map<String, dynamic> row) => deleteRecordWithUndo(
        context,
        label: '接种 / 筛查记录',
        detail: immunizationFactLine(row),
        delete: () => _repo.deleteById('${row['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('疫苗与筛查')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kImmunizationNeutralNote,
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
                      for (final c in kImmunizationCategories) ...[
                        const SizedBox(width: 8),
                        _filterChip(
                          context,
                          '${c.label} ${_countOf(c)}',
                          _filter == c,
                          () => setState(() => _filter = c),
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
                  hintText: '搜索项目、结果或备注',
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
                  label: const Text('记录一条接种或筛查'),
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
    if (rows.isEmpty) {
      // P1-5：读取失败时只留顶部行内错误 + 重试，不叠加「暂无记录」空态。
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
                Icons.vaccines_outlined,
                size: 40,
                color: context.ibd.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                _filter == null
                    ? kImmunizationEmptyHint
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
      itemBuilder: (_, i) => _ImmunizationCard(
        row: rows[i],
        onEdit: () => _edit(rows[i]),
        onDelete: () => _delete(rows[i]),
      ),
    );
  }
}

class _ImmunizationCard extends StatelessWidget {
  const _ImmunizationCard({
    required this.row,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> row;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final extras = immunizationExtraFacts(row);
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
                  color: context.ibd.brandInk.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  immunizationCategoryLabelOfRow(row),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.ibd.brandInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${row['record_date'] ?? row['date'] ?? '未记录日期'}',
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
            immunizationFactLine(row),
            style: const TextStyle(fontSize: 13.5, height: 1.55),
          ),
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final e in extras)
              Text(
                e,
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

class ImmunizationDraft {
  const ImmunizationDraft({
    required this.date,
    required this.category,
    required this.item,
    this.doseNo,
    this.result,
    this.note,
  });

  final String date;
  final ImmunizationCategory category;
  final String item;
  final int? doseNo;
  final String? result;
  final String? note;
}

class _ImmunizationDialog extends StatefulWidget {
  const _ImmunizationDialog({this.initial});

  /// 编辑时传入被编辑行；null 表示新增。
  final Map<String, dynamic>? initial;

  @override
  State<_ImmunizationDialog> createState() => _ImmunizationDialogState();
}

class _ImmunizationDialogState extends State<_ImmunizationDialog> {
  late final _date = TextEditingController(
    text: widget.initial == null
        ? _today()
        : recordRowText(widget.initial!, 'record_date'),
  );
  late final _item = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'item'),
  );
  late final _dose = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'dose_no'),
  );
  late final _result = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'result'),
  );
  late final _note = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'note'),
  );
  ImmunizationCategory _category = ImmunizationCategory.vaccine;
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      // P1-5 期间解除编译阻塞：该行原本把可空返回值赋给非空字段。
      _category =
          immunizationCategoryOfRow(widget.initial!) ??
          ImmunizationCategory.vaccine;
    }
  }

  static String _today() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  @override
  void dispose() {
    _date.dispose();
    _item.dispose();
    _dose.dispose();
    _result.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(1970),
      lastDate: now,
      helpText: '选择接种或筛查日期',
    );
    if (picked == null) return;
    final m = picked.month.toString().padLeft(2, '0');
    final d = picked.day.toString().padLeft(2, '0');
    setState(() => _date.text = '${picked.year}-$m-$d');
  }

  void _submit() {
    final issue = immunizationDraftIssue(
      date: _date.text,
      item: _item.text,
    );
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    final doseRaw = _dose.text.trim();
    final dose = doseRaw.isEmpty ? null : int.tryParse(doseRaw);
    if (doseRaw.isNotEmpty && (dose == null || dose <= 0)) {
      setState(() => _error = '剂次请填正整数，例如 1、2；不确定就留空');
      return;
    }
    Navigator.of(context).pop(
      ImmunizationDraft(
        date: _date.text.trim(),
        category: _category,
        item: _item.text.trim(),
        doseNo: dose,
        result: _result.text,
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        recordEditorTitle(
          addTitle: '记录接种或筛查',
          editing: _editing,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<ImmunizationCategory>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: '类别',
                helperText: '疫苗或感染筛查，只做分类统计',
              ),
              items: [
                for (final c in kImmunizationCategories)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _date,
              decoration: InputDecoration(
                labelText: '日期（yyyy-MM-dd）',
                suffixIcon: IconButton(
                  tooltip: '选择日期',
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _item,
              decoration: const InputDecoration(
                labelText: '项目',
                hintText: '例如：流感疫苗、肺炎疫苗、结核筛查',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dose,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '剂次（可选）',
                helperText: '只有疫苗才需要填；筛查留空',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _result,
              decoration: const InputDecoration(
                labelText: '结果（可选）',
                hintText: '例如：阴性、阳性、已完成 2 剂',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存记录')),
      ],
    );
  }
}
