import 'package:flutter/material.dart';

import '../../core/db/repositories.dart';
import '../../core/injection/drug_catalog.dart';
import '../../core/injection/injection_schedule.dart';
import '../../core/notify/reminder_scheduler.dart';
import 'injection_schedule_ui.dart';
import '../../core/ui/theme.dart';

/// 注射排期：两级药品 + 起始日 + 间隔（天/周）+ 日历标注
class InjectionPage extends StatefulWidget {
  const InjectionPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<InjectionPage> createState() => _InjectionPageState();
}

class _InjectionPageState extends State<InjectionPage> {
  final _repo = InjectionRepository();
  final _startCtrl = TextEditingController();
  final _intervalCtrl = TextEditingController(text: '8');

  String _categoryKey = kDrugCatalog.first.key;
  String _brand = kDrugCatalog.first.brands.first.brand;
  String _unit = 'weeks';
  DateTime _calendarMonth =
      DateTime(DateTime.now().year, DateTime.now().month, 1);
  Set<String> _plannedIso = {};
  List<Map<String, dynamic>> _rows = [];
  bool _busy = false;
  bool _startEdited = false;
  String? _error;

  /// V13-20：下次注射以医嘱/预约为准（预约优先，8 周仅参考）。
  NextInjection? get _next => resolveNextInjection(_rows);

  Map<String, dynamic>? get _nextPendingRow {
    final pending = _rows
        .where((r) => (r['actual_date'] ?? '').toString().trim().isEmpty)
        .toList()
      ..sort(
          (a, b) => '${a['planned_date']}'.compareTo('${b['planned_date']}'));
    return pending.isEmpty ? null : pending.first;
  }

  @override
  void initState() {
    super.initState();
    final cat = kDrugCatalog.first;
    _unit = cat.defaultUnit;
    _intervalCtrl.text = '${cat.defaultInterval}';
    final n = DateTime.now();
    _startCtrl.text = isoDate(n);
    _rebuildPreview();
    // H4：首屏加载已保存排期（此前只有手动刷新才可见，重启后像是"排期丢了"）
    _loadRows(prefillStart: true);
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _intervalCtrl.dispose();
    super.dispose();
  }

  DrugCategory get _category =>
      findDrugCategory(_categoryKey) ?? kDrugCatalog.first;

  void _onCategoryChanged(String? key) {
    if (key == null) return;
    final cat = findDrugCategory(key)!;
    setState(() {
      _categoryKey = key;
      _brand = cat.brands.first.brand;
      _unit = cat.defaultUnit;
      _intervalCtrl.text = '${cat.defaultInterval}';
    });
    _rebuildPreview();
  }

  void _rebuildPreview() {
    final start = DateTime.tryParse(_startCtrl.text.trim());
    final interval = int.tryParse(_intervalCtrl.text.trim()) ?? 0;
    if (start == null || interval <= 0) {
      setState(() => _plannedIso = {});
      return;
    }
    final dates = buildIntervalDates(
      start: start,
      interval: interval,
      unit: _unit,
      maxCount: 36,
    );
    setState(() {
      _plannedIso = dates.map(isoDate).toSet();
      _calendarMonth = DateTime(start.year, start.month, 1);
    });
  }

  Future<void> _pickStart() async {
    final init = DateTime.tryParse(_startCtrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked == null) return;
    _startCtrl.text = isoDate(picked);
    _startEdited = true;
    _rebuildPreview();
  }

  Future<void> _generate() async {
    final start = DateTime.tryParse(_startCtrl.text.trim());
    final interval = int.tryParse(_intervalCtrl.text.trim()) ?? 0;
    if (start == null || interval <= 0) {
      setState(() => _error = '请填写合法的起始日期与间隔');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dates = buildIntervalDates(
        start: start,
        interval: interval,
        unit: _unit,
        maxCount: 24,
      );
      final cat = _category;
      final drugLabel = '${cat.genericName}（$_brand）';
      // 覆盖确认：生成会清空同药名未完成针次，不能静默删除。
      final existing = await _repo.listAll();
      if (!mounted) return;
      final pendingCount = existing
          .where((r) => r['drug'] == drugLabel && r['actual_date'] == null)
          .length;
      if (pendingCount > 0) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('覆盖现有排期？'),
            content: Text('$drugLabel 还有 $pendingCount 针未完成，重新生成会删除这些计划。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('覆盖生成'),
              ),
            ],
          ),
        );
        if (ok != true) {
          if (mounted) setState(() => _busy = false);
          return;
        }
      }
      // 旧计划先清空同药名未完成针次
      await _repo.clearPendingForDrug(drugLabel);
      await _repo.insertMany([
        for (var i = 0; i < dates.length; i++)
          {
            'drug': drugLabel,
            'plannedDate': isoDate(dates[i]),
            'phase': i == 0 && dates.length > 1 ? 'induction' : 'maintenance',
            'dose': _unit == 'weeks' && interval >= 6 ? '维持' : '按方案',
            'route': cat.key == 'upadacitinib' ? 'oral' : 'sc',
            'weekNumber': i,
            'notes': '${cat.mechanism} · 每 $interval $_unit',
          },
      ]);
      final rows = await _repo.listAll();
      // T6：统一调度入口（注射/用药/复查一次重排，文案脱敏）
      await ReminderScheduler.syncAll();
      if (!mounted) return;
      setState(() => _rows = rows);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已生成 $drugLabel：每 $interval ${_unit == 'weeks' ? '周' : '天'}，共 ${dates.length} 次',
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadRows({bool prefillStart = false}) async {
    final rows = await _repo.listAll();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      if (prefillStart && rows.isNotEmpty && !_startEdited) {
        // 用最近一针的计划日回填起始日；若已过期则从今天起算。
        final last = rows.last;
        final planned = DateTime.tryParse('${last['planned_date']}');
        final today = DateTime.now();
        final base =
            planned == null || planned.isBefore(today) ? today : planned;
        _startCtrl.text = isoDate(base);
      }
    });
    if (prefillStart && rows.isNotEmpty && !_startEdited) {
      _rebuildPreview();
    }
  }

  Future<void> _complete(Map<String, dynamic> row) async {
    final input = await showCompleteInjectionDialog(
      context,
      planned: '${row['planned_date'] ?? ''}',
      appointment: '${row['next_appointment'] ?? ''}',
    );
    if (input == null) return;
    await _repo.complete(
      row['id'] as String,
      actualDate: isoDay(input.actual),
      deviationReason: input.reason,
      deviationNote: input.note,
    );
    // G1-MVP-4：完成写回后重排后续提醒（旧提醒取消，剩余计划重新排入）。
    await ReminderScheduler.syncAll();
    await _loadRows();
  }

  Future<void> _pickAppointment() async {
    final row = _nextPendingRow;
    if (row == null) {
      setState(() => _error = '还没有未完成的注射计划，请先生成排期');
      return;
    }
    final init = DateTime.tryParse('${row['next_appointment'] ?? ''}') ??
        DateTime.tryParse('${row['planned_date'] ?? ''}') ??
        DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      helpText: '选择下次预约日期（医嘱优先）',
    );
    if (picked == null) return;
    await _repo.setNextAppointment(
      row['id'] as String,
      nextAppointment: isoDay(picked),
    );
    await _loadRows();
  }

  Future<void> _clearAppointment() async {
    final row = _nextPendingRow;
    if (row == null) return;
    await _repo.setNextAppointment(row['id'] as String, nextAppointment: '');
    await _loadRows();
  }

  @override
  Widget build(BuildContext context) {
    final cat = _category;
    final brands = cat.brands;

    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('注射排期'),
        actions: [
          IconButton(
              onPressed: _busy ? null : _loadRows,
              icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _loadRows(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            NextInjectionCard(
              next: _next,
              onPick: _busy ? null : _pickAppointment,
              onClear: _busy || _next == null || !_next!.fromAppointment
                  ? null
                  : _clearAppointment,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.ibd.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: context.ibd.outline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '生成排期',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    cat.mechanism,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('药品大类（通用名）', style: _labelOf(context)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _categoryKey,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      hintText: '选择通用名',
                    ),
                    items: kDrugCatalog
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.key,
                            child: Text(
                              '${c.genericName}（${c.mechanism}）',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _onCategoryChanged,
                  ),
                  const SizedBox(height: 12),
                  Text('商品名', style: _labelOf(context)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _brand,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      hintText: '选择商品名',
                    ),
                    items: brands
                        .map(
                          (b) => DropdownMenuItem(
                            value: b.brand,
                            child: Text(
                              b.note == null
                                  ? b.brand
                                  : '${b.brand}（${b.note}）',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _brand = v ?? _brand),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _startCtrl,
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: '起始日期',
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.calendar_today_outlined),
                              onPressed: _pickStart,
                            ),
                          ),
                          onTap: _pickStart,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('给药间隔', style: _labelOf(context)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _intervalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '每隔'),
                          onChanged: (_) => _rebuildPreview(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 4,
                        child: DropdownButtonFormField<String>(
                          initialValue: _unit,
                          decoration: const InputDecoration(labelText: '单位'),
                          items: const [
                            DropdownMenuItem(value: 'days', child: Text('天')),
                            DropdownMenuItem(value: 'weeks', child: Text('周')),
                          ],
                          onChanged: (v) {
                            setState(() => _unit = v ?? 'weeks');
                            _rebuildPreview();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '例：每隔 8 周打一次；或每隔 14 天。默认值来自所选药品。',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _generate,
                      icon: const Icon(Icons.event_available_rounded),
                      label: Text(_busy ? '生成中…' : '生成排期并写入本机'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _MonthCalendar(
              month: _calendarMonth,
              plannedIso: _plannedIso,
              onPrev: () => setState(() {
                _calendarMonth = DateTime(
                  _calendarMonth.year,
                  _calendarMonth.month - 1,
                  1,
                );
              }),
              onNext: () => setState(() {
                _calendarMonth = DateTime(
                  _calendarMonth.year,
                  _calendarMonth.month + 1,
                  1,
                );
              }),
            ),
            const SizedBox(height: 8),
            Text(
              '圆点为按当前间隔预览的注射日（生成前仅为预览）。',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child:
                    Text(_error!, style: TextStyle(color: context.ibd.danger)),
              ),
            const SizedBox(height: 16),
            const Text('已生成计划',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 8),
            if (_rows.isEmpty)
              Text('暂无数据，生成后在此列出',
                  style: TextStyle(color: context.ibd.textSecondary)),
            ..._rows.map((row) {
              final done = row['actual_date'] != null;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    done ? Icons.check_circle_rounded : Icons.vaccines_rounded,
                    color: done ? context.ibd.success : context.ibd.brandInk,
                  ),
                  title: Text('${row['drug']}'),
                  subtitle: Text(
                    '计划 ${row['planned_date']}'
                    '${(row['next_appointment'] ?? '').toString().isEmpty ? '' : ' · 预约 ${row['next_appointment']}'}'
                    '${done ? ' · 实际 ${row['actual_date']}' : ''}'
                    '${done && row['deviation_days'] != null ? ' · 偏差 ${deviationLabel((row['deviation_days'] as num).toInt())}' : ''}'
                    ' · ${row['notes'] ?? ''}',
                  ),
                  trailing: done
                      ? null
                      : TextButton(
                          onPressed: _busy ? null : () => _complete(row),
                          child: const Text('今天已打'),
                        ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

TextStyle _labelOf(BuildContext context) => TextStyle(
      fontWeight: FontWeight.w600,
      fontSize: 13,
      color: context.ibd.textPrimary,
    );

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.month,
    required this.plannedIso,
    required this.onPrev,
    required this.onNext,
  });

  final DateTime month;
  final Set<String> plannedIso;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final startWeekday = first.weekday % 7; // 日=0
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final today = DateTime.now();
    final cells = <Widget>[];

    for (var i = 0; i < startWeekday; i++) {
      cells.add(const SizedBox());
    }
    for (var d = 1; d <= daysInMonth; d++) {
      final date = DateTime(month.year, month.month, d);
      final iso = isoDate(date);
      final marked = plannedIso.contains(iso);
      final isToday = date.year == today.year &&
          date.month == today.month &&
          date.day == today.day;
      cells.add(
        Container(
          margin: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: marked ? context.ibd.brandInk.withValues(alpha: 0.12) : null,
            border: Border.all(
              color: isToday ? context.ibd.brandInk : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$d',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight:
                      marked || isToday ? FontWeight.w800 : FontWeight.w500,
                  color:
                      marked ? context.ibd.brandInk : context.ibd.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: marked ? context.ibd.brandInk : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.ibd.outline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onPrev,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text(
                  '${month.year} 年 ${month.month} 月',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              IconButton(
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Row(
            children: [
              _Dow('日'),
              _Dow('一'),
              _Dow('二'),
              _Dow('三'),
              _Dow('四'),
              _Dow('五'),
              _Dow('六'),
            ],
          ),
          const SizedBox(height: 6),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 7,
            childAspectRatio: 0.95,
            children: cells,
          ),
        ],
      ),
    );
  }
}

class _Dow extends StatelessWidget {
  const _Dow(this.t);
  final String t;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          color: context.ibd.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
