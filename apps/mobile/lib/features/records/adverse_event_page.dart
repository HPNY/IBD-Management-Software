import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_config.dart';
import '../../core/api/ibd_api_client.dart';
import '../../core/api/sync_api.dart';
import '../../core/auth/auth_session.dart';
import '../../core/db/repositories.dart';
import '../../core/identity/local_identity.dart';
import '../../core/records/adverse_facts.dart';
import '../../core/records/adverse_sync.dart';
import '../../core/records/record_repositories.dart';
import '../../core/ui/record_actions.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// R14-03：不良反应事件页（PRD §2.2.2 :440）。
///
/// 表 `adverse_events` 与服务端接口早已存在，此前 App 无录入/展示界面。
/// 本页只记事实：药物、反应名称、程度、发生日期、备注；不判断因果关系、不给处理建议。
/// 时间轴由 `TimelineEventRepository.syncIncremental()` 补齐（权重 75）。
class AdverseEventPage extends StatefulWidget {
  const AdverseEventPage({
    super.key,
    this.repo,
    this.medications,
    this.sync,
  });

  final AdverseEventRepository? repo;

  /// 药物下拉数据源；测试注入内存列表。
  final Future<List<Map<String, dynamic>>> Function()? medications;

  /// R14-07：同步执行体；测试注入假实现，避免触碰真实网络。
  final Future<String> Function()? sync;

  @override
  State<AdverseEventPage> createState() => _AdverseEventPageState();
}

class _AdverseEventPageState extends State<AdverseEventPage> {
  late final AdverseEventRepository _repo =
      widget.repo ?? AdverseEventRepository();
  late final Future<List<Map<String, dynamic>>> Function() _meds =
      widget.medications ?? () => MedicationRepository().listCurrent();
  late final Future<String> Function() _sync = widget.sync ?? _syncToServer;

  List<Map<String, dynamic>> _rows = const [];
  List<Map<String, dynamic>> _medications = const [];
  AdverseSeverity? _filter;
  bool _loading = true;
  bool _syncing = false;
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
      final meds = await _meds();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _medications = meds;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _note = '读取不良反应失败：${ibdErrorMessage(e)}';
      });
    }
  }

  AdverseSeverity _severityOf(Map<String, dynamic> row) =>
      adverseSeverityOrDefault('${row['severity'] ?? ''}');

  /// 关键词过滤后的集合（不含程度筛选）：chip 计数与列表共用，
  /// 否则搜索时 chip 还显示全部计数，会让人以为搜索没生效。
  List<Map<String, dynamic>> get _searched => [
        for (final r in _rows)
          if (recordMatchesQuery(r, _query)) r
      ];

  List<Map<String, dynamic>> get _visible => [
        for (final r in _searched)
          if (_filter == null || _severityOf(r) == _filter) r
      ];

  int _countOf(AdverseSeverity s) => [
        for (final r in _searched)
          if (_severityOf(r) == s) r
      ].length;

  void _clearQuery() {
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _add() async {
    final draft = await showDialog<AdverseEventDraft>(
      context: context,
      builder: (_) => _AdverseEventDialog(medications: _medications),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.insert(
        medicationId: draft.medicationId,
        title: draft.title,
        severity: draft.severity.code,
        occurredAt: draft.date,
        notes: draft.notes,
      ),
      successMessage: () => '已记录一次不良反应（${draft.severity.label}），时间轴会同步出现',
      onChanged: _load,
    );
  }

  /// P1-4：编辑既有不良反应记录，复用新增弹窗（[initial] 回填）。
  ///
  /// 注意：U4 裁定——`adverse_events.editableColumns` 刻意不含 `medication_id`，
  /// 编辑时**不能**改关联的药物，否则可能挂到已停用的药上。
  Future<void> _edit(Map<String, dynamic> row) async {
    final id = '${row['id']}';
    final draft = await showDialog<AdverseEventDraft>(
      context: context,
      builder: (_) => _AdverseEventDialog(
        medications: _medications,
        initial: row,
      ),
    );
    if (draft == null) return;
    if (!mounted) return;
    await runRecordMutation(
      context,
      action: () => _repo.update(
        id: id,
        title: draft.title,
        severity: draft.severity.code,
        occurredAt: draft.date,
        notes: draft.notes,
      ),
      successMessage: () => '已更新这条不良反应记录',
      onChanged: _load,
    );
  }

  /// P2-B：删除走统一确认 + 5 秒撤销；repository 同步清时间轴投影。
  Future<void> _delete(Map<String, dynamic> row) => deleteRecordWithUndo(
        context,
        label: '不良反应记录',
        detail: _describe(row),
        delete: () => _repo.deleteById('${row['id']}'),
        restore: _repo.restoreRow,
        onChanged: _load,
      );

  String _describe(Map<String, dynamic> row) {
    final when = '${row['occurred_at'] ?? '未记录日期'}';
    final med = '${row['medication_name'] ?? '未知药物'}';
    final severity = adverseSeverityOrDefault('${row['severity'] ?? ''}').label;
    return '$when · $med · $severity';
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// R14-07：把本机尚未同步的不良反应推到服务端。
  ///
  /// 失败不丢数据：本机行仍在，联网后或换网络后可再点一次；
  /// 推送成功会回写 server_id，因此重复点不会在服务端建第二条。
  Future<void> _pushAll() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    String message;
    try {
      message = await _sync();
    } catch (e) {
      message = '同步失败（数据仍在本机）：${ibdErrorMessage(e)}';
    }
    if (!mounted) return;
    setState(() => _syncing = false);
    await _load();
    if (!mounted) return;
    _snack(message);
  }

  /// 默认同步实现：读本机身份 → 换会话令牌 → 逐条推送。
  ///
  /// 未配置服务端或未登录时返回说明文字，不阻断本地记录。
  Future<String> _syncToServer() async {
    final identity = context.read<LocalIdentity>();
    final config = ApiConfig.dev();
    final sessionJson = await SyncApi(config).parseSession(identity.uuid);
    final token = sessionJson['accessToken'] as String?;
    if (token == null || token.isEmpty) {
      return '未获取到服务端会话，先确认已登录且网络可用。';
    }
    final session = AuthSession.parseSession(token, identity.uuid);
    final api = IbdApiClient(config, session);
    try {
      final report = await AdverseSyncService(
        gateway: IbdApiAdverseGateway(api),
        repo: _repo,
      ).pushPending();
      return report.ok
          ? '同步完成：${report.summary}'
          : '同步未全部完成：${report.summary}。失败记录仍在本机，可再试。';
    } finally {
      api.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        title: const Text('不良反应'),
        actions: [
          if (_syncing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          if (!_syncing)
            IconButton(
              tooltip: '同步到服务端',
              icon: const Icon(Icons.cloud_upload_outlined),
              onPressed: _rows.isEmpty ? null : _pushAll,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '只记事实：哪种药、什么反应、程度、哪一天。不判断因果，不给处理建议。',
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
                      for (final s in kAdverseSeverities) ...[
                        const SizedBox(width: 8),
                        _filterChip(
                          context,
                          '${s.label} ${_countOf(s)}',
                          _filter == s,
                          () => setState(() => _filter = s),
                        ),
                      ],
                    ],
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
                  hintText: '搜索药物、反应名称或备注',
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
                  onPressed: _medications.isEmpty ? null : _add,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('记录一次不良反应'),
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
    if (_medications.isEmpty) {
      return _empty(
        context,
        Icons.medication_outlined,
        '还没有在用药记录。\n先到「用药」添加当前用药，再记录不良反应。',
      );
    }
    final rows = _visible;
    if (rows.isEmpty) {
      // P2-C 硬约束 7：有数据但搜不到 ≠ 没数据。
      // 只在「确实搜了」时才说搜不到；筛选把列表滤空要留给下面的空态文案，
      // 否则用户会以为记录丢了（P2-C 硬约束 7）。
      if (_rows.isNotEmpty && _query.trim().isNotEmpty) {
        return RecordNoMatchView(query: _query, onClear: _clearQuery);
      }
      return _empty(
        context,
        Icons.healing_outlined,
        _filter == null ? '暂无不良反应。\n记录后时间轴会自动出现。' : '还没有${_filter!.label}记录。',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _AdverseEventCard(
        row: rows[i],
        onEdit: () => _edit(rows[i]),
        onDelete: () => _delete(rows[i]),
      ),
    );
  }

  Widget _empty(
    BuildContext context,
    IconData icon,
    String text,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: context.ibd.textSecondary),
            const SizedBox(height: 12),
            Text(
              text,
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
}

class _AdverseEventCard extends StatelessWidget {
  const _AdverseEventCard({
    required this.row,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> row;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final severity = adverseSeverityOrDefault('${row['severity'] ?? ''}');
    final color = switch (severity) {
      AdverseSeverity.mild => const Color(0xFF0F766E),
      AdverseSeverity.moderate => const Color(0xFFD97706),
      AdverseSeverity.severe => const Color(0xFFDC2626),
    };
    final notes = '${row['notes'] ?? ''}'.trim();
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
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  severity.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${row['medication_name'] ?? '未知药物'}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ),
              Text(
                '${row['occurred_at'] ?? '未记录日期'}',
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
            '${row['title'] ?? ''}'.trim().isEmpty
                ? '未填写反应名称'
                : '${row['title']}'.trim(),
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.55,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '备注：$notes',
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

class AdverseEventDraft {
  const AdverseEventDraft({
    required this.medicationId,
    required this.title,
    required this.severity,
    required this.date,
    required this.notes,
  });

  final String medicationId;
  final String title;
  final AdverseSeverity severity;
  final String date;
  final String notes;
}

class _AdverseEventDialog extends StatefulWidget {
  const _AdverseEventDialog({required this.medications, this.initial});

  final List<Map<String, dynamic>> medications;

  /// 编辑时传入被编辑行；null 表示新增。
  final Map<String, dynamic>? initial;

  @override
  State<_AdverseEventDialog> createState() => _AdverseEventDialogState();
}

class _AdverseEventDialogState extends State<_AdverseEventDialog> {
  String? _medicationId;
  AdverseSeverity _severity = AdverseSeverity.mild;
  late final _title = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'title'),
  );
  late final _date = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'occurred_at'),
  );
  late final _notes = TextEditingController(
    text: recordRowText(widget.initial ?? const {}, 'notes'),
  );
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _severity = adverseSeverityOrDefault('${initial['severity'] ?? ''}');
      final linked = '${initial['medication_id'] ?? ''}';
      // 关联药物可能已停用（不在下拉列表里），此时保留原值会让 Dropdown 断言失败，
      // 因此只在仍然可选时才回填；否则留给用户重选（但 editableColumns 不含该列，
      // 保存时不会真的改指向）。
      final selectable = widget.medications.any(
        (m) => '${m['id']}' == linked,
      );
      _medicationId = selectable ? linked : null;
      return;
    }
    if (widget.medications.isNotEmpty) {
      _medicationId = '${widget.medications.first['id']}';
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _date.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2015, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: '选择发生日期',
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
    final title = _title.text.trim();
    final titleIssue = adverseEventTitleIssue(title);
    if (titleIssue != null) {
      setState(() => _error = titleIssue);
      return;
    }
    if ((_medicationId ?? '').trim().isEmpty) {
      setState(() => _error = '请选择相关药物');
      return;
    }
    if (_date.text.trim().isEmpty) {
      setState(() => _error = '请填写发生日期');
      return;
    }
    Navigator.of(context).pop(
      AdverseEventDraft(
        medicationId: _medicationId!,
        title: title,
        severity: _severity,
        date: _date.text.trim(),
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        recordEditorTitle(
          addTitle: '记录不良反应',
          editing: _editing,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _medicationId,
              decoration: const InputDecoration(
                labelText: '相关药物',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final m in widget.medications)
                  DropdownMenuItem(
                    value: '${m['id']}',
                    child: Text(
                      '${m['drug_name'] ?? '未命名药物'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _medicationId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              decoration: const InputDecoration(
                labelText: '反应名称（必填）',
                hintText: '例如带状疱疹、反复感染',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '严重程度',
              style: TextStyle(
                fontSize: 12.5,
                color: context.ibd.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final s in kAdverseSeverities)
                  ChoiceChip(
                    label: Text(s.label),
                    selected: _severity == s,
                    onSelected: (_) => setState(() => _severity = s),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _date,
              readOnly: true,
              onTap: _pickDate,
              decoration: const InputDecoration(
                labelText: '发生日期（必填）',
                border: OutlineInputBorder(),
                suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '备注（选填）',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFB91C1C),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              kAdverseBoundary,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: context.ibd.textSecondary,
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
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
