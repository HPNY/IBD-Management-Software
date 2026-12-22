import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/records/psych_facts.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// V13-34：轻量心理筛查（PHQ-2 / GAD-2 + 受影响天数）。
///
/// 只做记录与自评，不做诊断。月度节奏是产品节奏，到期只提示、不强制、
/// 可以随时关闭，也不影响其他功能。
class PsychPage extends StatefulWidget {
  const PsychPage({super.key, this.repo});

  final PsychCheckRepository? repo;

  @override
  State<PsychPage> createState() => _PsychPageState();
}

class _PsychPageState extends State<PsychPage> {
  late final PsychCheckRepository _repo = widget.repo ?? PsychCheckRepository();

  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;
  bool _reminderEnabled = true;
  String _dismissedFor = '';
  String? _note;
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _reminderEnabled = prefs.getBool('psych_monthly_enabled') ?? true;
        _dismissedFor = prefs.getString('psych_monthly_dismissed_for') ?? '';
      });
    } catch (_) {
      // 偏好读写失败只影响提醒，不影响记录。
    }
  }

  Future<void> _setReminder(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('psych_monthly_enabled', enabled);
    } catch (_) {
      // 忽略：提醒开关失败不该挡住页面。
    }
    if (!mounted) return;
    setState(() => _reminderEnabled = enabled);
  }

  Future<void> _dismissThisCycle(String? lastCheckDate) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('psych_monthly_dismissed_for', lastCheckDate ?? '');
    } catch (_) {
      // 忽略。
    }
    if (!mounted) return;
    setState(() => _dismissedFor = lastCheckDate ?? '');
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
        _note = '读取心理筛查记录失败：${ibdErrorMessage(e)}';
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _visible => [
        for (final r in _rows)
          if (recordMatchesQuery(r, _query)) r
      ];

  void _clearQuery() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _add() async {
    final draft = await showDialog<PsychDraft>(
      context: context,
      builder: (_) => const _PsychDialog(),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.insert(
        date: draft.date,
        phq2: draft.phq2,
        gad2: draft.gad2,
        workAffectedDays: draft.workAffectedDays,
        note: draft.note,
      ),
      successMessage: () => psychSavedLabel(
        date: draft.date,
        phq2: draft.phq2,
        gad2: draft.gad2,
        workAffectedDays: draft.workAffectedDays,
      ),
      onChanged: _load,
    );
  }

  /// P1-4：编辑既有筛查记录，复用新增弹窗（[initial] 回填）。
  Future<void> _edit(Map<String, dynamic> row) async {
    final id = '${row['id']}';
    final draft = await showDialog<PsychDraft>(
      context: context,
      builder: (_) => _PsychDialog(initial: row),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.update(
        id: id,
        date: draft.date,
        phq2: draft.phq2,
        gad2: draft.gad2,
        workAffectedDays: draft.workAffectedDays,
        note: draft.note,
      ),
      successMessage: () => '已更新这条筛查记录',
      onChanged: _load,
    );
  }

  /// P2-B：删除走统一确认 + 5 秒撤销。
  Future<void> _delete(Map<String, dynamic> row) => deleteRecordWithUndo(
        context,
        label: '心理筛查记录',
        detail: psychFactLine(row),
        delete: () => _repo.deleteById('${row['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  @override
  Widget build(BuildContext context) {
    final lastDate =
        _rows.isEmpty ? null : '${_rows.first['check_date'] ?? ''}';
    final monthly = psychMonthlyStatus(lastCheckDate: lastDate);
    final dismissed = lastDate != null && _dismissedFor == lastDate;
    final showBanner =
        _reminderEnabled && monthly.due && lastDate != null && !dismissed;
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('心理筛查')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kPsychScoreNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  kPsychNeutralNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
                if (_note != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _note!,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                RecordSearchField(
                  controller: _search,
                  hintText: '搜索日期、评分或备注',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ],
            ),
          ),
          if (showBanner)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8EC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      monthly.hint,
                      style: const TextStyle(fontSize: 12, height: 1.5),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _dismissThisCycle(lastDate),
                          child: const Text('本期不再提醒'),
                        ),
                        TextButton(
                          onPressed: () => _setReminder(false),
                          child: const Text('关闭月度提醒'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: _body(context, monthly)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _reminderEnabled,
                    onChanged: _setReminder,
                    title: const Text(
                      '月度提醒',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      '到期只提示，不强制；关掉也不影响其他功能',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _add,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('记录一次筛查'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, PsychMonthlyStatus monthly) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_rows.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        children: [
          if (monthly.hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                monthly.hint,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: context.ibd.textSecondary,
                ),
              ),
            ),
          Text(
            kPsychEmptyHint,
            style: TextStyle(
              fontSize: 13,
              height: 1.6,
              color: context.ibd.textSecondary,
            ),
          ),
        ],
      );
    }
    final rows = _visible;
    // P2-C 硬约束 7：有数据但搜不到 ≠ 没数据。
    if (rows.isEmpty) {
      return RecordNoMatchView(query: _query, onClear: _clearQuery);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _PsychCard(
        row: rows[i],
        onEdit: () => _edit(rows[i]),
        onDelete: () => _delete(rows[i]),
      ),
    );
  }
}

class _PsychCard extends StatelessWidget {
  const _PsychCard({
    required this.row,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> row;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final note = '${row['note'] ?? ''}'.trim();
    final positive = psychPositiveEither(
      phq2: phq2OfRow(row),
      gad2: gad2OfRow(row),
    );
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  psychFactLine(row),
                  style: const TextStyle(fontSize: 13.5, height: 1.55),
                ),
              ),
              RecordActionsMenu(onEdit: onEdit, onDelete: onDelete),
            ],
          ),
          if (positive) ...[
            const SizedBox(height: 6),
            Text(
              kPsychPositiveNote,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: Colors.orange.shade800,
              ),
            ),
          ],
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

class PsychDraft {
  const PsychDraft({
    required this.date,
    this.phq2,
    this.gad2,
    this.workAffectedDays,
    this.note,
  });

  final String date;
  final int? phq2;
  final int? gad2;
  final int? workAffectedDays;
  final String? note;
}

class _PsychDialog extends StatefulWidget {
  const _PsychDialog({this.initial});

  /// 编辑时传入被编辑行；null 表示新增。
  final Map<String, dynamic>? initial;

  @override
  State<_PsychDialog> createState() => _PsychDialogState();
}

class _PsychDialogState extends State<_PsychDialog> {
  late final _date = TextEditingController(
    text: widget.initial == null
        ? _today()
        : recordRowText(widget.initial!, 'check_date'),
  );
  late final _phq2 = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'phq2'),
  );
  late final _gad2 = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'gad2'),
  );
  late final _days = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'work_affected_days'),
  );
  late final _note = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'note'),
  );
  String? _error;

  bool get _editing => widget.initial != null;

  static String _today() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  @override
  void dispose() {
    _date.dispose();
    _phq2.dispose();
    _gad2.dispose();
    _days.dispose();
    _note.dispose();
    super.dispose();
  }

  int? _parse(TextEditingController ctrl) {
    final t = ctrl.text.trim();
    return t.isEmpty ? null : int.tryParse(t);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: '选择筛查日期',
    );
    if (picked == null) return;
    final m = picked.month.toString().padLeft(2, '0');
    final d = picked.day.toString().padLeft(2, '0');
    setState(() => _date.text = '${picked.year}-$m-$d');
  }

  void _submit() {
    final phq2 = _parse(_phq2);
    final gad2 = _parse(_gad2);
    final days = _parse(_days);
    final issue = psychDraftIssue(
      date: _date.text,
      phq2: phq2,
      gad2: gad2,
      workAffectedDays: days,
    );
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    Navigator.of(context).pop(
      PsychDraft(
        date: _date.text.trim(),
        phq2: phq2,
        gad2: gad2,
        workAffectedDays: days,
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final positive = psychPositiveEither(
      phq2: _parse(_phq2),
      gad2: _parse(_gad2),
    );
    return AlertDialog(
      title: Text(
        recordEditorTitle(
          addTitle: '记录一次筛查',
          editing: _editing,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
              controller: _phq2,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'PHQ-2（0–6，可空）',
                helperText: '两题各 0–3，合计 0–6；≥3 提示进一步评估',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _gad2,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'GAD-2（0–6，可空）',
                helperText: '两题各 0–3，合计 0–6；≥3 提示进一步评估',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _days,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '影响工作/日常的天数（0–31，可空）',
                helperText: '近一个月内因身体或情绪原因影响的天数',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
            if (positive) ...[
              const SizedBox(height: 10),
              Text(
                kPsychPositiveNote,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: Colors.orange.shade800,
                ),
              ),
            ],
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
        FilledButton(onPressed: _submit, child: const Text('保存筛查记录')),
      ],
    );
  }
}
