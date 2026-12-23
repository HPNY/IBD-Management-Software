import 'package:flutter/material.dart';

import '../../core/notify/recheck.dart';
import '../../core/notify/reminder_prefs.dart';
import '../../core/notify/reminder_scheduler.dart';
import '../../core/ui/state_views.dart';

/// R14-09 复查提醒：复查项目列表 + 倒计时。
///
/// 只记录用户自己填写的项目与日期，不自动给出复查时间；
/// 到期只做提示（逾期标红），不阻断任何操作。
class FollowupPage extends StatefulWidget {
  const FollowupPage({super.key, this.load, this.persist});

  /// 可注入读写（测试）；默认读写本机提醒配置并重排通知。
  final Future<List<Map<String, dynamic>>> Function()? load;
  final Future<void> Function(List<Map<String, dynamic>> entries)? persist;

  @override
  State<FollowupPage> createState() => _FollowupPageState();
}

class _FollowupPageState extends State<FollowupPage> {
  late final Future<List<Map<String, dynamic>>> Function() _load =
      widget.load ?? ReminderPrefs.loadFollowups;
  late final Future<void> Function(List<Map<String, dynamic>> entries)
      _persist = widget.persist ??
          (entries) async {
            await ReminderPrefs.saveFollowups(entries);
            await ReminderScheduler.syncAll();
          };

  List<Map<String, dynamic>> _entries = const [];
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final rows = await _load();
      if (!mounted) return;
      setState(() {
        _entries = rows;
        _busy = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        // P1-5：错误文案经 ibdErrorMessage 单点转换。
        _error = ibdErrorMessage(e);
      });
    }
  }

  Future<void> _save(List<Map<String, dynamic>> next) async {
    await _persist(next);
    if (!mounted) return;
    setState(() => _entries = next);
  }

  Future<void> _edit({Map<String, dynamic>? existing}) async {
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _RecheckDialog(existing: existing),
    );
    if (draft == null) return;
    final next = [
      for (final e in _entries)
        if ('${e['id']}' != '${draft['id']}') e,
      draft,
    ]..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
    await _save(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(existing == null ? '已添加复查提醒' : '已更新复查提醒'),
      ),
    );
  }

  Future<void> _remove(Map<String, dynamic> entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条复查提醒？'),
        content: Text(recheckSummary(entry)),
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
    final next =
        _entries.where((e) => '${e['id']}' != '${entry['id']}').toList();
    await _save(next);
  }

  @override
  Widget build(BuildContext context) {
    // U1：固定不变的头部提示 / 错误条 / 空态。
    final leading = <Widget>[
      const _Hint(),
      const SizedBox(height: 8),
      // P1-5：行内错误条（原来是一行橙色 Text，无重试）。
      if (_error != null)
        IbdInlineError(
          message: _error!,
          detail: _error,
          onRetry: _read,
        ),
      // P1-5：读取失败时不再同时显示「还没有复查提醒」空态。
      if (_entries.isEmpty && _error == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Text(
            '还没有复查提醒。\n添加复查项目与日期后，首页会显示倒计时。',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, height: 1.6),
          ),
        ),
    ];
    // U1：尾部按钮与说明同样是固定项，顺序不变。
    final trailing = <Widget>[
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: () => _edit(),
        icon: const Icon(Icons.event_repeat_outlined),
        label: const Text('添加复查提醒'),
      ),
      const SizedBox(height: 12),
      const Text(
        '复查项目与频率请遵医嘱；本应用不自动给出复查时间，到期只做提示。',
        style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.5),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('复查提醒'),
        actions: [
          IconButton(
            tooltip: '新增复查提醒',
            onPressed: _busy ? null : () => _edit(),
            icon: const Icon(Icons.add_alert_outlined),
          ),
        ],
      ),
      body: _busy
          ? const IbdLoadingView(label: '正在读取复查提醒…')
          // U1：复查条目改用 ListView.builder 按需构建：只构建视口（含缓存区）内的卡片，
          // 不再在每次 build 时把所有条目一次性构造成 widget；最终仍可滚动到全部条目。
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: leading.length + _entries.length + trailing.length,
              itemBuilder: (context, index) {
                if (index < leading.length) return leading[index];
                final entryIndex = index - leading.length;
                if (entryIndex < _entries.length) {
                  return _entryCard(_entries[entryIndex]);
                }
                return trailing[entryIndex - _entries.length];
              },
            ),
    );
  }

  Widget _entryCard(Map<String, dynamic> entry) {
    final overdue = recheckOverdue(entry);
    final days = recheckDays('${entry['date'] ?? ''}');
    final items = recheckItemsOf(entry);
    final color = overdue
        ? const Color(0xFFB91C1C)
        : (days != null && days <= 3
            ? const Color(0xFFB45309)
            : const Color(0xFF0F766E));
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    items.isEmpty ? '复查' : items.join('、'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry['date']} ${ReminderPrefs.normalizeHour(entry['hour'] is num ? (entry['hour'] as num).toInt() : null)}:00',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  if (overdue)
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Text(
                        '已到期，只作提示；是否需要处理请咨询医生。',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ),
                ],
              ),
            ),
            Text(
              recheckCountdownOf(entry),
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w800, color: color),
            ),
            IconButton(
              tooltip: '编辑复查提醒',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => _edit(existing: entry),
            ),
            IconButton(
              tooltip: '删除复查提醒',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => _remove(entry),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Text(
        '在这里维护「下次复查」的项目与日期（如肠镜、粪便钙卫蛋白）；'
        '首页会显示最近一条的倒计时，逾期只提示、不阻断记录。',
        style: TextStyle(fontSize: 12, height: 1.6, color: Colors.black87),
      ),
    );
  }
}

/// 新增/编辑复查条目：日期必填，项目可留空（留空显示「复查」）。
class _RecheckDialog extends StatefulWidget {
  const _RecheckDialog({this.existing});

  final Map<String, dynamic>? existing;

  @override
  State<_RecheckDialog> createState() => _RecheckDialogState();
}

class _RecheckDialogState extends State<_RecheckDialog> {
  late DateTime _date = _initialDate();
  late final TextEditingController _items = TextEditingController(
    text: widget.existing == null
        ? ''
        : recheckItemsOf(widget.existing!).join('、'),
  );
  String? _err;

  DateTime _initialDate() {
    final raw = '${widget.existing?['date'] ?? ''}';
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed;
    return DateTime.now().add(const Duration(days: 30));
  }

  @override
  void dispose() {
    _items.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null) return;
    setState(() => _date = picked);
  }

  void _submit() {
    final iso = _iso(_date);
    if (!isRecheckDate(iso)) {
      setState(() => _err = '请选择复查日期');
      return;
    }
    final hourRaw = widget.existing?['hour'];
    Navigator.pop(context, {
      'id': widget.existing?['id'] ??
          'fup-${DateTime.now().microsecondsSinceEpoch}',
      'date': iso,
      'hour':
          ReminderPrefs.normalizeHour(hourRaw is num ? hourRaw.toInt() : null),
      'items': parseRecheckItems(_items.text),
    });
  }

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新增复查提醒' : '编辑复查提醒'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: _pick,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: '复查日期',
                  border: OutlineInputBorder(),
                ),
                child: Text(_iso(_date)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _items,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '复查项目（可选）',
                helperText: '用顿号或逗号分隔，如「肠镜、粪便钙卫蛋白」',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final s in kRecheckSuggestions)
                  ActionChip(
                    label: Text(s, style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      final cur = parseRecheckItems(_items.text);
                      if (!cur.contains(s)) cur.add(s);
                      _items.text = cur.join('、');
                    },
                  ),
              ],
            ),
            if (_err != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_err!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
            const SizedBox(height: 8),
            const Text(
              '只记录你与医生约定的项目与日期，不自动给出复查时间。',
              style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.5),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
