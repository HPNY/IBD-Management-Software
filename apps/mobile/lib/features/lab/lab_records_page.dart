import 'package:flutter/material.dart';

import '../../core/db/repositories.dart';
import '../../core/lab/lab_date.dart';
import '../../core/lab/lab_value.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// S2-F2：把检验记录的记录级来源（labs.source 内部枚举）转成患者可读中文。
///
/// 患者面只区分「手工录入 / 报告解析 / 备份导入」等中文标签，不回显内部枚举：
/// - manual / 缺省：手工录入（手工保存，或历史数据未带来源）；
/// - skill / ai：报告解析（患者面合并本地模板与 AI 解析，三值只保留在
///   导出与医生视图）；历史夹具里的 pdf / parse 同义归入；
/// - import：备份导入（备份恢复缺 source 时的兜底值）；
/// - 其它未知值：其他来源（同样不暴露原始值）。
String _labSourceLabel(Object? raw) {
  final code = raw?.toString().trim().toLowerCase() ?? '';
  switch (code) {
    case '':
    case 'manual':
      return '手工录入';
    case 'skill':
    case 'ai':
    case 'pdf':
    case 'parse':
      return '报告解析';
    case 'import':
      return '备份导入';
    default:
      return '其他来源';
  }
}

/// P0-4：检验记录管理（列表 / 编辑日期与医院 / 删除 / 合并重复）。
///
/// 此前只有录入入口，错录后无法修正，也无法删除；同日重复导入只能靠重装。
class LabRecordsPage extends StatefulWidget {
  const LabRecordsPage({super.key, this.labRepo});

  /// P1-3：测试可注入仓库；生产默认走本机 LocalDb。
  final LabRepository? labRepo;

  @override
  State<LabRecordsPage> createState() => _LabRecordsPageState();
}

class _LabRecordsPageState extends State<LabRecordsPage> {
  late final LabRepository _repo = widget.labRepo ?? LabRepository();

  static String _todayIso() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  List<Map<String, dynamic>> _labs = [];
  int _dupGroups = 0;
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final labs = await _repo.listAll();
      final groups = await _repo.duplicateGroups();
      if (!mounted) return;
      setState(() {
        _labs = labs;
        _dupGroups = groups.length;
        _loading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      // P1-5：读取失败必须显式报错，不能再渲染成「还没有检验记录」。
      setState(() {
        _loading = false;
        _loadError = ibdErrorMessage(e);
      });
    }
  }

  Future<void> _edit(Map<String, dynamic> lab) async {
    final dateCtrl = TextEditingController(text: '${lab['date']}');
    final hospCtrl = TextEditingController(text: '${lab['hospital'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑检验记录'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('lab-records-date-field'),
              controller: dateCtrl,
              decoration: InputDecoration(
                labelText: '日期（YYYY-MM-DD）',
                suffixIcon: IconButton(
                  tooltip: '选择日期',
                  icon: const Icon(Icons.calendar_month_rounded),
                  onPressed: () async {
                    final initial = normalizeLabDate(dateCtrl.text) ?? _todayIso();
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: DateTime.parse(initial),
                      firstDate: DateTime(1990),
                      lastDate: DateTime(2100, 12, 31),
                      helpText: '选择检验日期',
                      cancelText: '取消',
                      confirmText: '确定',
                    );
                    if (picked == null) return;
                    dateCtrl.text = _isoDate(picked);
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: hospCtrl,
              decoration: const InputDecoration(labelText: '医院（可空）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // P0-4：与录入页同源复用 normalizeLabDate，不再维护第二套正则。
    // 它比原来的 ^\d{4}-\d{2}-\d{2}$ 更严（拒 2024-02-30、年份 1990–2100），
    // 也更宽（接受 2024/3/5 并归一），行为是原正则的超集。
    final date = normalizeLabDate(dateCtrl.text);
    if (date == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('日期无效：请填 YYYY-MM-DD（如 2024-3-5 会归一成 2024-03-05）'),
        ),
      );
      return;
    }
    await _repo.updateMeta(
      '${lab['id']}',
      date: date,
      hospital: hospCtrl.text.trim().isEmpty ? null : hospCtrl.text.trim(),
    );
    await _load();
  }

  Future<void> _delete(Map<String, dynamic> lab) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这份检验记录？'),
        content: Text(
          '${lab['date']} · ${lab['hospital'] ?? '未填医院'} · '
          '${(lab['items'] as List).length} 项\n删除后不可恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _repo.delete('${lab['id']}');
    await _load();
  }

  Future<void> _mergeDuplicates() async {
    final groups = await _repo.duplicateGroups();
    if (groups.isEmpty || !mounted) return;
    final extra = groups.fold<int>(0, (a, g) => a + g.length - 1);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('合并重复记录？'),
        content: Text('发现 $_dupGroups 组重复，将保留每组最早一份，删除其余 $extra 份。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('合并'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    for (final g in groups) {
      // 保留 created_at 最早的一条
      final sorted = [...g]..sort((a, b) => '${a['created_at'] ?? ''}'
          .compareTo('${b['created_at'] ?? ''}'));
      for (final lab in sorted.skip(1)) {
        await _repo.delete('${lab['id']}');
      }
    }
    await _load();
  }

  /// P1-3：单条指标行——显示原文/单位/参考范围，右侧按钮改「值 + 单位」。
  Widget _itemRow(Map<String, dynamic> it) {
    final display = labValueDisplay(it);
    final unit = '${it['unit'] ?? ''}'.trim();
    final refText = '${it['ref_text'] ?? ''}'.trim();
    final refMin = it['ref_min'];
    final refMax = it['ref_max'];
    final ref = refText.isNotEmpty
        ? refText
        : (refMin != null || refMax != null
            ? '${refMin ?? '—'} ~ ${refMax ?? '—'}'
            : '');
    final flagLabel = switch ('${it['flag'] ?? ''}') {
      'high' => '偏高',
      'low' => '偏低',
      _ => '',
    };
    final corrected = it['corrected'] == 1;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${it['name_raw'] ?? it['name_norm'] ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    display,
                    if (unit.isNotEmpty) unit,
                    if (ref.isNotEmpty) '参考 $ref',
                    if (flagLabel.isNotEmpty) flagLabel,
                    if (corrected) '已人工修正',
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 12,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '编辑数值',
            visualDensity: VisualDensity.compact,
            onPressed: () => _editItem(it),
            icon: const Icon(Icons.edit_note_rounded),
          ),
        ],
      ),
    );
  }

  /// P1-3：改单条指标的「值 + 单位」。
  ///
  /// 单位留空**不等于**「不改」——必须用「清除单位」勾选框显式表达，
  /// 否则用户想删单位却删不掉（决策 §2 #14）。
  Future<void> _editItem(Map<String, dynamic> item) async {
    final valueCtrl = TextEditingController(text: labValueDisplay(item));
    final unitCtrl = TextEditingController(text: '${item['unit'] ?? ''}');
    var clearUnit = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('${item['name_raw'] ?? item['name_norm'] ?? '编辑数值'}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('lab-item-value-field'),
                  controller: valueCtrl,
                  decoration: const InputDecoration(
                    labelText: '值（可填 >1800 / 阴性 等原文）',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('lab-item-unit-field'),
                  controller: unitCtrl,
                  enabled: !clearUnit,
                  decoration: const InputDecoration(labelText: '单位（可空）'),
                ),
                CheckboxListTile(
                  key: const Key('lab-item-clear-unit'),
                  value: clearUnit,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('清除单位'),
                  onChanged: (v) => setDialogState(() {
                    clearUnit = v ?? false;
                    if (clearUnit) unitCtrl.clear();
                  }),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('lab-item-save'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final valueText = valueCtrl.text.trim();
    if (valueText.isEmpty) {
      // 空值会让这条指标变成「无名无值」的行，只能靠删整份记录清理。
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('值不能为空：如需删除该指标，请删除整份记录'),
        ),
      );
      return;
    }
    await _repo.updateItemValue(
      '${item['id']}',
      valueText: valueText,
      unit: clearUnit
          ? ''
          : (unitCtrl.text.trim().isEmpty ? null : unitCtrl.text.trim()),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        title: const Text('检验记录'),
        actions: [
          IconButton(
            tooltip: '合并重复',
            onPressed: _dupGroups == 0 ? null : _mergeDuplicates,
            icon: Badge(
              isLabelVisible: _dupGroups > 0,
              label: Text('$_dupGroups'),
              child: const Icon(Icons.merge_type_rounded),
            ),
          ),
        ],
      ),
      body: _loading
          ? const IbdLoadingView(label: '正在读取检验记录…')
          : _loadError != null
              ? IbdErrorView(
                  title: '检验记录加载失败',
                  message: '无法读取本机检验记录，列表暂不可用。',
                  detail: _loadError,
                  onRetry: _load,
                )
              : _labs.isEmpty
              ? Center(
                  child: Text(
                    '还没有检验记录。\n可在首页「检验录入」添加，或从报告解析导入。',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.ibd.textSecondary),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _labs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final lab = _labs[i];
                    final items =
                        (lab['items'] as List).cast<Map<String, dynamic>>();
                    return Card(
                      // P1-3：展开后逐条改「值 + 单位」；整份的编辑/删除仍在
                      // 标题行右侧，入口位置不变。
                      child: ExpansionTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${lab['date']} · '
                                '${lab['hospital'] ?? '未填医院'}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '编辑',
                              onPressed: () => _edit(lab),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: '删除',
                              onPressed: () => _delete(lab),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${items.length} 项 · '
                          '来源 ${_labSourceLabel(lab['source'])}',
                        ),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(16, 0, 8, 8),
                        children: [
                          for (final it in items) _itemRow(it),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
