import 'package:flutter/material.dart';

import '../../core/db/repositories.dart';
import '../../core/medication/medication_change.dart';
import '../../core/medication/medication_history_repositories.dart';
import '../../core/medication/monitoring_frequency.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// U1：用药变更史 / 用药监测长列表的分批渲染页大小。
///
/// 两个区块都嵌在用药页的 `ListView(children: [...])` 里，只能以 `Column` 形态作为
/// 单个子节点存在；在不改父页结构的前提下不做嵌套滚动，改为「首批只构建本页条数，
/// 其余由『显示更多』按页追加」，首帧构建数有界，最终可展开到全部条目。
const int kMedicationHistoryPageSize = 20;

/// U1：变更史「显示更多」按钮的 key（测试定位用）。
const ValueKey<String> kMedicationChangeShowMoreKey =
    ValueKey<String>('medication-change-show-more');

/// U1：监测清单「显示更多」按钮的 key（测试定位用）。
const ValueKey<String> kMonitoringShowMoreKey =
    ValueKey<String>('monitoring-show-more');

/// U1：当前方案 Chip 的「展开其余」按钮 key（测试定位用）。
const ValueKey<String> kMedicationChangePlanMoreKey =
    ValueKey<String>('medication-change-plan-more');

/// U1：不一致条目「展开其余」按钮 key（测试定位用）。
const ValueKey<String> kMedicationChangeIssueMoreKey =
    ValueKey<String>('medication-change-issue-more');

/// V13-22：用药变更史（七类）区块。
///
/// 变更史记「方案变化」，与「每一次给药」的注射记录分开（PRD §2.2.5）：
/// 七类各占一类，按日期倒序；无法识别类型的行不显示，避免出现「未知」类。
class MedicationChangeSection extends StatefulWidget {
  const MedicationChangeSection({super.key, this.repo, this.medsRepo});

  final MedicationChangeRepository? repo;

  /// 当前用药仓储（用于与变更史比对，PRD §2.2.5 规则 1）。
  final MedicationRepository? medsRepo;

  @override
  State<MedicationChangeSection> createState() =>
      _MedicationChangeSectionState();
}

class _MedicationChangeSectionState extends State<MedicationChangeSection> {
  late final MedicationChangeRepository _repo =
      widget.repo ?? MedicationChangeRepository();
  late final MedicationRepository _meds =
      widget.medsRepo ?? MedicationRepository();

  List<MedicationChangeEntry> _entries = const [];
  List<MedicationPlanIssue> _issues = const [];
  List<MedicationChangeEntry> _plan = const [];
  bool _loading = true;

  /// U1：当前最多渲染多少条变更记录（首帧 [kMedicationHistoryPageSize]，点「显示更多」按页追加）。
  int _visibleCount = kMedicationHistoryPageSize;

  /// U1：当前方案 Chip 的渲染上限：条数随「不同药名数」增长，同样可能随多年用药史变大。
  int _visiblePlanCount = kMedicationHistoryPageSize;

  /// U1：不一致条目的渲染上限：每条不一致对应一种药物，按页展开。
  int _visibleIssueCount = kMedicationHistoryPageSize;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.listAll();
      List<Map<String, dynamic>> meds = const [];
      try {
        // 加超时：库打不开时不能把整块变更史卡在「加载中…」。
        meds = await _meds.listAll().timeout(const Duration(seconds: 5));
      } catch (_) {
        // 当前用药读不到时不影响变更史展示：比对留空，不误报不一致。
        meds = const [];
      }
      if (!mounted) return;
      setState(() {
        _entries = medicationChangeTimeline(rows);
        _issues = medicationPlanIssues(_entries, meds);
        _plan = currentPlanFromChanges(_entries);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final draft = await showDialog<MedicationChangeDraft>(
      context: context,
      builder: (_) => const _ChangeDialog(),
    );
    if (draft == null) return;
    try {
      await _repo.insert(
        date: draft.date,
        drug: draft.drug,
        changeType: draft.type.code,
        before: draft.before,
        after: draft.after,
        reason: draft.reason,
        source: draft.source,
        note: draft.note,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录「${draft.type.label}」，可在下方时间轴查看')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('记录失败：${ibdErrorMessage(e)}')));
    }
  }

  void _showMore() {
    setState(() => _visibleCount += kMedicationHistoryPageSize);
  }

  void _showMorePlan() {
    setState(() => _visiblePlanCount += kMedicationHistoryPageSize);
  }

  void _showMoreIssues() {
    setState(() => _visibleIssueCount += kMedicationHistoryPageSize);
  }

  @override
  Widget build(BuildContext context) {
    final counts = countByMedicationChangeType(_entries);
    // U1：只构建前 `_visibleCount` 条（有界），其余由「显示更多」按页追加，顺序不变。
    final visibleEntries = _entries.length <= _visibleCount
        ? _entries
        : _entries.sublist(0, _visibleCount);
    final hiddenEntries = _entries.length - visibleEntries.length;
    // U1：摘要/不一致列表同样只渲染前若干项；完整数据仍保留在内存中，可展开查看。
    final visiblePlan = _plan.length <= _visiblePlanCount
        ? _plan
        : _plan.sublist(0, _visiblePlanCount);
    final hiddenPlan = _plan.length - visiblePlan.length;
    final visibleIssues = _issues.length <= _visibleIssueCount
        ? _issues
        : _issues.sublist(0, _visibleIssueCount);
    final hiddenIssues = _issues.length - visibleIssues.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '用药变更史',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton.icon(
              onPressed: _loading ? null : _add,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('记录一次变更'),
            ),
          ],
        ),
        const Text(
          '只记方案变化，不记每一次给药；原因/依据请原文摘录，不改写。',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final type in kMedicationChangeTypes)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text('${type.label} ${counts[type.code] ?? 0}'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_issues.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4E5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange.shade300),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '变更史与当前用药有 ${_issues.length} 处不一致',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                for (final issue in visibleIssues)
                  Text(
                    '· ${issue.label}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.orange.shade900,
                    ),
                  ),
                if (hiddenIssues > 0)
                  TextButton(
                    key: kMedicationChangeIssueMoreKey,
                    onPressed: _showMoreIssues,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text('展开其余 $hiddenIssues 处不一致'),
                  ),
                const SizedBox(height: 4),
                const Text(
                  '变更史是「方案变化」的流水，当前用药应只保留最新方案；'
                  '两边对不上时，以最近一次变更为准去核对当前用药。',
                  style: TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        if (_plan.isNotEmpty) ...[
          const Text(
            '当前方案（据变更史推导）',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in visiblePlan)
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    '${entry.drug} · ${medicationPlanStateOf(entry.type).label}',
                  ),
                ),
              if (hiddenPlan > 0)
                ActionChip(
                  key: kMedicationChangePlanMoreKey,
                  visualDensity: VisualDensity.compact,
                  label: Text('展开其余 $hiddenPlan 个方案'),
                  onPressed: _showMorePlan,
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('加载中…'),
          ),
        if (!_loading && _entries.isEmpty)
          const Text('暂无变更记录。首次开始用药、调量、换途径、暂停或恢复都可以记一条。'),
        for (final entry in visibleEntries)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.ibd.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(entry.typeLabel),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${entry.date} · ${entry.drug}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                Text(entry.changeSummary, style: const TextStyle(fontSize: 12)),
                if (entry.type == MedicationChangeType.stop &&
                    entry.reason == null)
                  Text(
                    '停药未记录原因（旧数据或导入数据）',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.orange.shade900,
                    ),
                  ),
                if (entry.reason != null)
                  Text(
                    '原因：${entry.reason}',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                Text(
                  '来源：${entry.sourceLabel}',
                  style:
                      TextStyle(fontSize: 12, color: context.ibd.textSecondary),
                ),
                if (entry.note != null)
                  Text(
                    '备注：${entry.note}',
                    style: TextStyle(
                        fontSize: 12, color: context.ibd.textSecondary),
                  ),
              ],
            ),
          ),
        if (hiddenEntries > 0)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '已显示 ${visibleEntries.length} / ${_entries.length} 条，按日期从近到远',
                  style:
                      TextStyle(fontSize: 12, color: context.ibd.textSecondary),
                ),
                TextButton.icon(
                  key: kMedicationChangeShowMoreKey,
                  onPressed: _showMore,
                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                  label: Text('显示更多（还有 $hiddenEntries 条）'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 一条待写入的变更（对话框输出）。
class MedicationChangeDraft {
  const MedicationChangeDraft({
    required this.date,
    required this.drug,
    required this.type,
    this.before,
    this.after,
    this.reason,
    this.source,
    this.note,
  });

  final String date;
  final String drug;
  final MedicationChangeType type;
  final String? before;
  final String? after;
  final String? reason;
  final String? source;
  final String? note;
}

class _ChangeDialog extends StatefulWidget {
  const _ChangeDialog();

  @override
  State<_ChangeDialog> createState() => _ChangeDialogState();
}

class _ChangeDialogState extends State<_ChangeDialog> {
  late DateTime _date = DateTime.now();
  MedicationChangeType _type = MedicationChangeType.start;
  String _source = '门诊';
  final _drug = TextEditingController();
  final _before = TextEditingController();
  final _after = TextEditingController();
  final _reason = TextEditingController();
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _drug.dispose();
    _before.dispose();
    _after.dispose();
    _reason.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _isoDate =>
      '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: '变更日期',
    );
    if (picked == null) return;
    setState(() => _date = picked);
  }

  bool get _stopNeedsReason => _type == MedicationChangeType.stop;

  void _submit() {
    final drug = _drug.text.trim();
    if (drug.isEmpty) {
      setState(() => _error = '请填写药物名称');
      return;
    }
    // V13-30：停药必须写原因，否则不保存（PRD §2.2.5 规则 1）。
    final reasonIssue = medicationChangeReasonIssue(
      _type,
      _reason.text,
    );
    if (reasonIssue != null) {
      setState(() => _error = reasonIssue);
      return;
    }
    Navigator.of(context).pop(
      MedicationChangeDraft(
        date: _isoDate,
        drug: drug,
        type: _type,
        before: _before.text.trim(),
        after: _after.text.trim(),
        reason: _reason.text.trim(),
        source: _source,
        note: _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('记录用药变更'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('变更日期：$_isoDate', style: const TextStyle(fontSize: 13)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _pickDate, child: const Text('改日期')),
            ),
            DropdownButtonFormField<MedicationChangeType>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: '变更类型',
                helperText: '七类枚举，各占时间轴一类',
              ),
              items: [
                for (final type in kMedicationChangeTypes)
                  DropdownMenuItem(value: type, child: Text(type.label)),
              ],
              onChanged: (v) =>
                  setState(() => _type = v ?? MedicationChangeType.start),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _drug,
              decoration: const InputDecoration(labelText: '药物'),
            ),
            TextField(
              controller: _before,
              decoration: const InputDecoration(labelText: '变更前（可选）'),
            ),
            TextField(
              controller: _after,
              decoration: const InputDecoration(labelText: '变更后（可选）'),
            ),
            TextField(
              controller: _reason,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: _stopNeedsReason ? '原因/依据（停药必填）' : '原因/依据（可选）',
                helperText: _stopNeedsReason
                    ? '停药需写明原因（不良反应、医嘱调整、手术、供应等），原文保留'
                    : '请原文摘录医嘱或复诊结论，不改写',
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _source,
              decoration: const InputDecoration(labelText: '来源'),
              items: const [
                DropdownMenuItem(value: '门诊', child: Text('门诊')),
                DropdownMenuItem(value: '住院', child: Text('住院')),
                DropdownMenuItem(value: '医嘱', child: Text('医嘱')),
                DropdownMenuItem(value: '患者记录', child: Text('患者记录')),
              ],
              onChanged: (v) => setState(() => _source = v ?? '门诊'),
            ),
            TextField(
              controller: _note,
              decoration: const InputDecoration(labelText: '备注（可选）'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存变更')),
      ],
    );
  }
}

/// V13-22：用药监测清单区块（频率枚举 + 逾期提示）。
class MonitoringSection extends StatefulWidget {
  const MonitoringSection({super.key, this.repo});

  final MonitoringItemRepository? repo;

  @override
  State<MonitoringSection> createState() => _MonitoringSectionState();
}

class _MonitoringSectionState extends State<MonitoringSection> {
  late final MonitoringItemRepository _repo =
      widget.repo ?? MonitoringItemRepository();

  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;

  /// U1：当前最多渲染多少项监测（首帧 [kMedicationHistoryPageSize]，点「显示更多」按页追加）。
  int _visibleCount = kMedicationHistoryPageSize;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _repo.listAll();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final draft = await showDialog<_MonitoringDraft>(
      context: context,
      builder: (_) => const _MonitoringDialog(),
    );
    if (draft == null) return;
    try {
      await _repo.insert(
        drug: draft.drug,
        item: draft.item,
        frequency: monitoringFrequencyCodeOf(draft.frequency),
        lastDate: draft.lastDate,
        lastResult: draft.lastResult,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('保存失败：${ibdErrorMessage(e)}')));
    }
  }

  /// V13-29：记录一次复查/复诊，留痕后不再计入逾期。
  Future<void> _review(Map<String, dynamic> row) async {
    final draft = await showDialog<_ReviewDraft>(
      context: context,
      builder: (_) => const _ReviewDialog(),
    );
    if (draft == null) return;
    try {
      await _repo.markReviewed(
        '${row['id']}',
        date: draft.date,
        result: draft.result,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录复查：${draft.date}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('记录失败：${ibdErrorMessage(e)}')));
    }
  }

  void _showMore() {
    setState(() => _visibleCount += kMedicationHistoryPageSize);
  }

  @override
  Widget build(BuildContext context) {
    // V13-29：逾期的排前面，顶部给出计数；只提示，不改排期。
    final statuses = [
      for (final row in _rows)
        monitoringStatus(
          lastDate: row['last_date'] as String?,
          frequencyCode: row['planned_frequency'] as String?,
        ),
    ];
    final overdueCount = statuses.where((s) => s.overdue).length;
    final ordered = [
      for (var i = 0; i < _rows.length; i++)
        (row: _rows[i], status: statuses[i]),
    ]..sort((a, b) {
        if (a.status.overdue != b.status.overdue) {
          return a.status.overdue ? -1 : 1;
        }
        return '${a.row['drug']}${a.row['item']}'
            .compareTo('${b.row['drug']}${b.row['item']}');
      });
    // U1：只构建前 `_visibleCount` 项（有界），其余由「显示更多」按页追加；排序口径与样式不变。
    final visibleOrdered = ordered.length <= _visibleCount
        ? ordered
        : ordered.sublist(0, _visibleCount);
    final hidden = ordered.length - visibleOrdered.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '用药监测',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton.icon(
              onPressed: _loading ? null : _add,
              icon: const Icon(Icons.add_task_rounded, size: 18),
              label: const Text('添加监测项'),
            ),
          ],
        ),
        const Text(
          '不设频率与「按医嘱」都不判逾期；血脂、CK 等从检验表派生展示，不在这里重复录入。',
          style: TextStyle(fontSize: 12),
        ),
        if (overdueCount > 0) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4E5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange.shade300),
            ),
            child: Text(
              '有 $overdueCount 项监测已到期，复诊时可向医生出示最近结果。',
              style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('加载中…'),
          ),
        if (!_loading && _rows.isEmpty)
          const Text('暂无监测项。可按医嘱添加肝功能、血脂、结核/乙肝筛查等。'),
        for (final entry in visibleOrdered)
          _MonitoringCard(
            row: entry.row,
            onReview: _loading ? null : () => _review(entry.row),
          ),
        if (hidden > 0)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '已显示 ${visibleOrdered.length} / ${ordered.length} 项（逾期的排前面）',
                  style:
                      TextStyle(fontSize: 12, color: context.ibd.textSecondary),
                ),
                TextButton.icon(
                  key: kMonitoringShowMoreKey,
                  onPressed: _showMore,
                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                  label: Text('显示更多（还有 $hidden 项）'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MonitoringDraft {
  const _MonitoringDraft({
    required this.drug,
    required this.item,
    required this.frequency,
    this.lastDate,
    this.lastResult,
  });

  final String drug;
  final String item;

  /// null 表示「不设频率（仅记录）」，落库为空串，与「按医嘱」区分。
  final MonitoringFrequency? frequency;
  final String? lastDate;
  final String? lastResult;
}

class _MonitoringDialog extends StatefulWidget {
  const _MonitoringDialog();

  @override
  State<_MonitoringDialog> createState() => _MonitoringDialogState();
}

class _MonitoringDialogState extends State<_MonitoringDialog> {
  MonitoringFrequency? _frequency = MonitoringFrequency.asDirected;
  final _drug = TextEditingController();
  final _item = TextEditingController();
  final _lastDate = TextEditingController();
  final _lastResult = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _drug.dispose();
    _item.dispose();
    _lastDate.dispose();
    _lastResult.dispose();
    super.dispose();
  }

  void _submit() {
    final drug = _drug.text.trim();
    final item = _item.text.trim();
    if (drug.isEmpty || item.isEmpty) {
      setState(() => _error = '药物与监测项都要填');
      return;
    }
    Navigator.of(context).pop(
      _MonitoringDraft(
        drug: drug,
        item: item,
        frequency: _frequency,
        lastDate: _lastDate.text.trim(),
        lastResult: _lastResult.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加监测项'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _drug,
              decoration: const InputDecoration(labelText: '药物'),
            ),
            TextField(
              controller: _item,
              decoration: const InputDecoration(labelText: '监测项'),
            ),
            DropdownButtonFormField<MonitoringFrequency?>(
              initialValue: _frequency,
              decoration: const InputDecoration(
                labelText: '计划频率',
                helperText: '不设频率与按医嘱都不判逾期；其余按到期日提示',
              ),
              items: [
                const DropdownMenuItem<MonitoringFrequency?>(
                  value: null,
                  child: Text('不设频率（仅记录）'),
                ),
                for (final f in kMonitoringFrequencies)
                  DropdownMenuItem<MonitoringFrequency?>(
                    value: f,
                    child: Text(f.label),
                  ),
              ],
              onChanged: (v) => setState(() => _frequency = v),
            ),
            TextField(
              controller: _lastDate,
              decoration: const InputDecoration(
                labelText: '最近一次结果日期（可选）',
                hintText: 'yyyy-MM-dd',
              ),
            ),
            TextField(
              controller: _lastResult,
              decoration: const InputDecoration(labelText: '最近结果（可选）'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存监测项')),
      ],
    );
  }
}

class _MonitoringCard extends StatelessWidget {
  const _MonitoringCard({required this.row, this.onReview});

  final Map<String, dynamic> row;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final status = monitoringStatus(
      lastDate: row['last_date'] as String?,
      frequencyCode: row['planned_frequency'] as String?,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${row['drug']} · ${row['item']}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            monitoringStatusLabel(status),
            style: TextStyle(
              fontSize: 12,
              color: status.overdue
                  ? Colors.orange.shade800
                  : context.ibd.textSecondary,
            ),
          ),
          if (row['last_date'] != null)
            Text(
              '最近结果：${row['last_date']}${row['last_result'] == null ? '' : ' · ${row['last_result']}'}',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
          Text(
            status.hint,
            style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
          ),
          if (row['reviewed'] == 1)
            Text(
              '上次复查：${row['last_date'] ?? '未记录日期'}',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onReview,
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('标记已复查'),
            ),
          ),
        ],
      ),
    );
  }
}

/// V13-29：复查留痕草稿（日期必填、结果可选）。
class _ReviewDraft {
  const _ReviewDraft({required this.date, this.result});

  final String date;
  final String? result;
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog();

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  final _result = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _result.dispose();
    super.dispose();
  }

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020, 1, 1),
      lastDate: today,
      helpText: '选择这次复查的日期',
    );
    if (picked == null) return;
    setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('标记已复查'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('复查日期：${_iso(_date)}')),
                TextButton(
                  onPressed: _pickDate,
                  child: const Text('选择日期'),
                ),
              ],
            ),
            TextField(
              controller: _result,
              decoration: const InputDecoration(
                labelText: '结果（可选）',
                hintText: '例如：ALT 28 U/L',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '记录后会刷新最近日期，不再计入逾期；不改变医嘱频率。',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            _ReviewDraft(
              date: _iso(_date),
              result: _result.text.trim(),
            ),
          ),
          child: const Text('保存复查'),
        ),
      ],
    );
  }
}
