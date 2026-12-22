import 'package:flutter/material.dart';

import '../../core/records/encounter_facts.dart';
import '../../core/records/record_entities.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// V13-31：就诊 / 住院 / 急诊记录页（PRD §2.8）。
///
/// 只记录事实：日期、类型、机构、科室、医生、主诉、处理、是否住院、
/// 出院小结路径、备注。不写诊断结论与治疗建议；日期取不到时不猜。
/// 时间轴由 `TimelineEventRepository.syncIncremental()` 从 encounters 表补齐。
class EncounterPage extends StatefulWidget {
  const EncounterPage({super.key, this.repo});

  final EncounterRepository? repo;

  @override
  State<EncounterPage> createState() => _EncounterPageState();
}

class _EncounterPageState extends State<EncounterPage> {
  late final EncounterRepository _repo = widget.repo ?? EncounterRepository();

  List<Map<String, dynamic>> _rows = const [];
  EncounterType? _filter;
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
        _note = '读取就诊记录失败：${ibdErrorMessage(e)}';
      });
    }
  }

  /// 关键词过滤后的集合（不含类型筛选）：chip 计数与列表共用，
  /// 否则搜索时 chip 还显示全部计数，会让人以为搜索没生效。
  List<Map<String, dynamic>> get _searched => [
        for (final r in _rows)
          if (recordMatchesQuery(r, _query)) r
      ];

  List<Map<String, dynamic>> get _visible => [
        for (final r in _searched)
          if (_filter == null || encounterTypeOfRow(r) == _filter) r
      ];

  int _countOf(EncounterType t) => [
        for (final r in _searched)
          if (encounterTypeOfRow(r) == t) r
      ].length;

  void _clearQuery() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _add() async {
    final draft = await showDialog<EncounterDraft>(
      context: context,
      builder: (_) => const _EncounterDialog(),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.insert(
        date: draft.date,
        type: draft.type.code,
        facility: draft.facility,
        department: draft.department,
        doctor: draft.doctor,
        chiefComplaint: draft.chiefComplaint,
        management: draft.management,
        admittedAt: draft.admittedAt,
        dischargedAt: draft.dischargedAt,
        admissionNo: draft.admissionNo,
        dischargeSummaryPath: draft.dischargeSummaryPath,
        note: draft.note,
      ),
      successMessage: () => '已记录一次${draft.type.label}，可在下方列表查看',
      onChanged: _load,
    );
  }

  /// P1-4：编辑既有就诊记录，复用新增弹窗（[initial] 回填）。
  Future<void> _edit(Map<String, dynamic> row) async {
    final id = '${row['id']}';
    final draft = await showDialog<EncounterDraft>(
      context: context,
      builder: (_) => _EncounterDialog(initial: row),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.update(
        id: id,
        date: draft.date,
        type: draft.type.code,
        facility: draft.facility,
        department: draft.department,
        doctor: draft.doctor,
        chiefComplaint: draft.chiefComplaint,
        management: draft.management,
        admittedAt: draft.admittedAt,
        dischargedAt: draft.dischargedAt,
        admissionNo: draft.admissionNo,
        dischargeSummaryPath: draft.dischargeSummaryPath,
        note: draft.note,
      ),
      successMessage: () => '已更新这条${draft.type.label}记录',
      onChanged: _load,
    );
  }

  /// P2-B：删除走统一确认 + 5 秒撤销；repository 同步清时间轴投影。
  Future<void> _delete(Map<String, dynamic> row) => deleteRecordWithUndo(
        context,
        label: '就诊记录',
        detail: _describe(row),
        delete: () => _repo.deleteById('${row['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  String _describe(Map<String, dynamic> row) {
    final date = '${row['visit_date'] ?? row['date'] ?? '未记录日期'}';
    final type = encounterTypeOfRow(row)?.label ?? '未记录类型';
    return '$date · $type';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('就诊记录')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '只记事实：日期、类型、机构、科室、主诉、处理、是否住院。不写诊断结论与治疗建议。',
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
                      for (final t in kEncounterTypes) ...[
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
                  hintText: '搜索机构、科室、主诉或处理',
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
                  label: const Text('记录一次就诊'),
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
      // P1-5：读取失败时只留顶部行内错误 + 重试，不叠加「暂无就诊记录」空态。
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
                Icons.event_note_outlined,
                size: 40,
                color: context.ibd.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                _filter == null
                    ? '暂无就诊记录。\n记录一次门诊 / 住院 / 急诊后，时间轴与就诊摘要会自动引用。'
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
      itemBuilder: (_, i) => _EncounterCard(
        row: rows[i],
        onEdit: () => _edit(rows[i]),
        onDelete: () => _delete(rows[i]),
      ),
    );
  }
}

class _EncounterCard extends StatelessWidget {
  const _EncounterCard({
    required this.row,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> row;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final type = encounterTypeOfRow(row);
    final extras = encounterExtraFacts(row);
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
                  type?.label ?? '未记录类型',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: context.ibd.brandInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${row['visit_date'] ?? row['date'] ?? '未记录日期'}',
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
            encounterFactLine(row),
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

class EncounterDraft {
  const EncounterDraft({
    required this.date,
    required this.type,
    required this.facility,
    required this.department,
    required this.doctor,
    required this.chiefComplaint,
    required this.management,
    required this.admittedAt,
    required this.dischargedAt,
    required this.admissionNo,
    required this.dischargeSummaryPath,
    required this.note,
  });

  final String date;
  final EncounterType type;
  final String facility;
  final String department;
  final String doctor;
  final String chiefComplaint;
  final String management;
  final String admittedAt;
  final String dischargedAt;
  final String admissionNo;
  final String dischargeSummaryPath;
  final String note;
}

class _EncounterDialog extends StatefulWidget {
  const _EncounterDialog({this.initial});

  /// 编辑时传入被编辑行；null 表示新增。
  final Map<String, dynamic>? initial;

  @override
  State<_EncounterDialog> createState() => _EncounterDialogState();
}

class _EncounterDialogState extends State<_EncounterDialog> {
  EncounterType _type = EncounterType.outpatient;
  late final _date = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'visit_date'),
  );
  late final _facility = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'facility'),
  );
  late final _department = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'department'),
  );
  late final _doctor = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'doctor'),
  );
  late final _complaint = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'chief_complaint'),
  );
  late final _management = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'management'),
  );
  late final _admitted = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'admitted_at'),
  );
  late final _discharged = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'discharged_at'),
  );
  late final _admissionNo = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'admission_no'),
  );
  late final _summaryPath = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'discharge_summary_path'),
  );
  late final _note = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'note'),
  );
  String? _error;

  bool get _inpatient => _type == EncounterType.inpatient;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      _type = encounterTypeFromCode(
            recordRowText(widget.initial!, 'encounter_type'),
          ) ??
          EncounterType.outpatient;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _date,
      _facility,
      _department,
      _doctor,
      _complaint,
      _management,
      _admitted,
      _discharged,
      _admissionNo,
      _summaryPath,
      _note,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: '选择就诊日期',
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
    final issue = encounterDraftIssue(
      date: _date.text,
      chiefComplaint: _complaint.text,
      management: _management.text,
    );
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    Navigator.of(context).pop(
      EncounterDraft(
        date: _date.text.trim(),
        type: _type,
        facility: _facility.text,
        department: _department.text,
        doctor: _doctor.text,
        chiefComplaint: _complaint.text,
        management: _management.text,
        admittedAt: _inpatient ? _admitted.text : '',
        dischargedAt: _inpatient ? _discharged.text : '',
        admissionNo: _inpatient ? _admissionNo.text : '',
        dischargeSummaryPath: _inpatient ? _summaryPath.text : '',
        note: _note.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        recordEditorTitle(
          addTitle: '记录一次就诊',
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
              DropdownButtonFormField<EncounterType>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: '类型',
                  helperText: '门诊 / 住院 / 急诊，只做分类与筛选',
                ),
                items: [
                  for (final t in kEncounterTypes)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (v) =>
                    setState(() => _type = v ?? EncounterType.outpatient),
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
                controller: _facility,
                decoration: const InputDecoration(labelText: '机构（可选）'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _department,
                decoration: const InputDecoration(labelText: '科室（可选）'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _doctor,
                decoration: const InputDecoration(labelText: '医生（可选）'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _complaint,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: _type == EncounterType.emergency ? '就诊原因' : '主诉',
                  helperText: '原文记录，不改写',
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _management,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText:
                      _type == EncounterType.emergency ? '去向 / 处理' : '处理',
                  helperText: '只写做了什么，不写建议',
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              if (_inpatient) ...[
                const SizedBox(height: 14),
                Text(
                  '住院信息（可选）',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.ibd.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _admitted,
                  decoration: const InputDecoration(labelText: '入院日期（可选）'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _discharged,
                  decoration: const InputDecoration(labelText: '出院日期（可选）'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _admissionNo,
                  decoration: const InputDecoration(labelText: '住院号（可选）'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _summaryPath,
                  decoration: const InputDecoration(
                    labelText: '出院小结路径 / 索引（可选）',
                    helperText: '只存字符串索引，不搬原件',
                  ),
                ),
              ],
              const SizedBox(height: 10),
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存就诊记录')),
      ],
    );
  }
}
