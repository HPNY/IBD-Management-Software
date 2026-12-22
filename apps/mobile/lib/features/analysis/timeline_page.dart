import 'package:flutter/material.dart';

import '../../core/timeline/timeline_event.dart';
import '../../core/timeline/timeline_repository.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';
import 'clinical_pages.dart';

/// D2：本机病程时间线（V13-23 起读写统一事件表 `timeline_events`）。
///
/// - 九类事件共用一张表，同日按 PRD §2.4.1 的固定权重排序；
/// - 增量追加：打开页面只补缺失事件，不整条重建（重建按钮除外）；
/// - 默认只展示最近 12 个月，更早的归「历史事件」并不删除；
/// - V13-38：历史事件分页（每页 [kTimelineOlderPageSize] 条），滚动到底自动加载，
///   游标翻页保证不重复、不漏事件。
/// - R14-01：点击事件卡片查看详情（类型/时间/来源记录/payload 字段）；
///   视图可切「列表 / 按月 / 按年」，分组只改变呈现，不丢事件也不重复。
enum _TimelineView {
  flat('列表'),
  month('按月'),
  year('按年');

  const _TimelineView(this.label);

  final String label;
}

class TimelinePage extends StatefulWidget {
  const TimelinePage({
    super.key,
    this.embedded = true,
    this.repo,
    this.olderPageSize = kTimelineOlderPageSize,
  });

  final bool embedded;
  final TimelineEventRepository? repo;

  /// 历史事件每页条数（测试可传小值触发分页）。
  final int olderPageSize;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  late final TimelineEventRepository _repo =
      widget.repo ?? TimelineEventRepository();

  TimelineWindow _window = const TimelineWindow(
    recent: [],
    older: [],
    cutoff: '',
  );
  TimelineEventType? _filter;
  _TimelineView _view = _TimelineView.flat;
  bool _loading = true;
  String? _note;
  final ScrollController _scroll = ScrollController();
  final List<Map<String, dynamic>> _older = [];
  final Set<String> _olderIds = {};
  TimelineCursor? _cursor;
  bool _hasMoreOlder = false;
  bool _loadingMore = false;
  int _olderTotal = 0;

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter > 320) return;
    _loadMore();
  }

  /// 历史事件续页：游标翻页 + id 去重，重复调用不会插入同一行。
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMoreOlder || _loading) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.olderPage(
        limit: widget.olderPageSize,
        type: _filter,
        cursor: _cursor,
      );
      final fresh = <Map<String, dynamic>>[];
      for (final row in page.rows) {
        final id = '${row['id'] ?? ''}';
        if (_olderIds.add(id)) fresh.add(row);
      }
      if (fresh.isNotEmpty) {
        _cursor = TimelineCursor.fromRow(fresh.last);
        _older.addAll(fresh);
      }
      if (!mounted) return;
      setState(() {
        _hasMoreOlder = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _note = '历史事件加载失败：${ibdErrorMessage(e)}';
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  Future<void> _load({bool rebuild = false}) async {
    setState(() => _loading = true);
    try {
      var added = 0;
      if (rebuild) {
        await _repo.rebuild();
      } else {
        added = await _repo.syncIncremental();
      }
      final window = await _repo.window(
        months: kTimelineDefaultMonths,
        type: _filter,
      );
      // V13-38：历史事件只先取第一页，其余滚动加载。
      final firstPage = window.older.take(widget.olderPageSize).toList();
      final ids = <String>{for (final r in firstPage) '${r['id'] ?? ''}'};
      if (!mounted) return;
      setState(() {
        _window = window;
        _older
          ..clear()
          ..addAll(firstPage);
        _olderIds
          ..clear()
          ..addAll(ids);
        _olderTotal = window.older.length;
        _hasMoreOlder = window.older.length > firstPage.length;
        _cursor =
            firstPage.isEmpty ? null : TimelineCursor.fromRow(firstPage.last);
        _loadingMore = false;
        _loading = false;
        _note = rebuild
            ? '已按现有记录重建时间线（不新增重复事件）'
            : (added > 0 ? '已增量补齐 $added 条历史事件' : null);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _note = '读取时间线失败：${ibdErrorMessage(e)}';
      });
    }
  }

  IconData _icon(TimelineEventType type) {
    switch (type) {
      case TimelineEventType.medicationChange:
        return Icons.medication_liquid_rounded;
      case TimelineEventType.disease:
        return Icons.report_gmailerrorred_rounded;
      case TimelineEventType.injection:
        return Icons.vaccines_rounded;
      case TimelineEventType.adverse:
        return Icons.healing_rounded;
      case TimelineEventType.encounter:
        return Icons.local_hospital_rounded;
      case TimelineEventType.exam:
        return Icons.monitor_heart_rounded;
      case TimelineEventType.lab:
        return Icons.biotech_rounded;
      case TimelineEventType.symptom:
        return Icons.insights_rounded;
      case TimelineEventType.immunization:
        return Icons.health_and_safety_rounded;
      case TimelineEventType.nutrition:
        return Icons.restaurant_rounded;
      case TimelineEventType.psych:
        return Icons.psychology_alt_rounded;
    }
  }

  Color _color(BuildContext context, TimelineEventType type) {
    switch (type) {
      case TimelineEventType.medicationChange:
        return const Color(0xFFF59E0B);
      case TimelineEventType.disease:
        return const Color(0xFFDC2626);
      case TimelineEventType.injection:
        return const Color(0xFF8B5CF6);
      case TimelineEventType.adverse:
        return const Color(0xFFB45309);
      case TimelineEventType.encounter:
        return const Color(0xFFEC4899);
      case TimelineEventType.exam:
        return const Color(0xFF6366F1);
      case TimelineEventType.lab:
        return context.ibd.brandInk;
      case TimelineEventType.symptom:
        return const Color(0xFFF97316);
      case TimelineEventType.immunization:
        return const Color(0xFF14B8A6);
      case TimelineEventType.nutrition:
        return const Color(0xFF84CC16);
      case TimelineEventType.psych:
        return const Color(0xFF0EA5E9);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasOlder = _window.older.isNotEmpty || _older.isNotEmpty;
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('病程时间线'),
        actions: [
          IconButton(
            onPressed: _loading ? null : () => _load(rebuild: true),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '按现有记录重建时间线',
          ),
          IconButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ExamPage()),
            ),
            icon: const Icon(Icons.add_circle_outline_rounded),
            tooltip: '检查/手术',
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('全部'),
                    selected: _filter == null,
                    onSelected: (_) {
                      setState(() => _filter = null);
                      _load();
                    },
                  ),
                ),
                for (final t in kTimelineEventTypes)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(t.label),
                      selected: _filter == t,
                      onSelected: (_) {
                        setState(() => _filter = t);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _note!,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<_TimelineView>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                ),
                segments: [
                  for (final v in _TimelineView.values)
                    ButtonSegment(value: v, label: Text(v.label)),
                ],
                selected: {_view},
                onSelectionChanged: (selection) =>
                    setState(() => _view = selection.first),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _window.isEmpty
                    ? Center(
                        child: Text(
                          '暂无病程事件\n录入检验/用药/注射/检查后自动生成',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.ibd.textSecondary),
                        ),
                      )
                    : _view == _TimelineView.flat
                        ? ListView(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                            children: [
                              _sectionTitle(
                                context,
                                '近 12 个月（${_window.recent.length}）',
                                '默认窗口；更早的事件归到下方历史，不删除',
                              ),
                              ..._window.recent.map(
                                (e) => _eventTile(context, e, false),
                              ),
                              if (hasOlder) ...[
                                const SizedBox(height: 12),
                                _sectionTitle(
                                  context,
                                  '历史事件（>12 个月，$_olderTotal）',
                                  '只归档不删除，需要时向上翻看',
                                ),
                                ..._older.map(
                                  (e) => _eventTile(context, e, true),
                                ),
                                if (_loadingMore)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Center(
                                      child: SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (!_loadingMore && _hasMoreOlder)
                                  Center(
                                    child: TextButton(
                                      onPressed: _loadMore,
                                      child: Text(
                                        '加载更多历史事件（还剩 ${_olderTotal - _older.length} 条）',
                                      ),
                                    ),
                                  ),
                                if (!_loadingMore &&
                                    !_hasMoreOlder &&
                                    _older.length >= _olderTotal &&
                                    _olderTotal > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 4,
                                      bottom: 8,
                                    ),
                                    child: Center(
                                      child: Text(
                                        '已加载全部 $_olderTotal 条历史事件',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: context.ibd.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          )
                        : ListView(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(
                              20,
                              8,
                              20,
                              24,
                            ),
                            children: _groupedChildren(context),
                          ),
          ),
        ],
      ),
    );
  }

  /// R14-01：分组视图。行集合 = 已加载的近期 + 历史，分组只改变呈现顺序与标题。
  List<Widget> _groupedChildren(BuildContext context) {
    final zoom =
        _view == _TimelineView.year ? TimelineZoom.year : TimelineZoom.month;
    final groups = groupTimelineEvents(
      [..._window.recent, ..._older],
      zoom,
    );
    final children = <Widget>[];
    if (groups.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: Text(
              '当前筛选下没有事件',
              style: TextStyle(color: context.ibd.textSecondary),
            ),
          ),
        ),
      );
    }
    for (final group in groups) {
      children.add(_groupTitle(context, group));
      children.addAll(
        group.rows.map((e) => _eventTile(context, e, _isHistorical(e))),
      );
    }
    children.add(_historyFooter(context));
    return children;
  }

  Widget _groupTitle(BuildContext context, TimelineGroup group) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Row(
        children: [
          Text(
            group.label,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${group.rows.length} 条',
            style: TextStyle(
              fontSize: 11,
              color: context.ibd.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _historyFooter(BuildContext context) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_hasMoreOlder) {
      return Center(
        child: TextButton(
          onPressed: _loadMore,
          child: Text(
            '加载更多历史事件（还剩 ${_olderTotal - _older.length} 条）',
          ),
        ),
      );
    }
    if (_olderTotal > 0 && _older.length >= _olderTotal) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Center(
          child: Text(
            '已加载全部 $_olderTotal 条历史事件',
            style: TextStyle(
              fontSize: 11,
              color: context.ibd.textSecondary,
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  bool _isHistorical(Map<String, dynamic> row) =>
      normalizeTimelineAt('${row['at']}').compareTo(_window.cutoff) < 0;

  /// R14-01：事件详情。只呈现记录本身（时间/类型/来源/payload），不给结论。
  void _showDetail(BuildContext context, Map<String, dynamic> row) {
    final type = timelineEventTypeFromCode('${row['type'] ?? ''}');
    final entries = timelinePayloadEntries(row['payload']);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${row['title'] ?? ''}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${normalizeTimelineAt('${row['at'] ?? ''}')} · '
                '${type?.label ?? timelineTypeLabel('${row['type'] ?? ''}')}'
                '${_isHistorical(row) ? ' · 历史事件' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  color: sheetContext.ibd.textSecondary,
                ),
              ),
              if ('${row['subtitle'] ?? ''}'.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '${row['subtitle']}',
                  style: const TextStyle(fontSize: 13),
                ),
              ],
              if (entries.isNotEmpty) ...[
                const Divider(height: 24),
                for (final entry in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 84,
                          child: Text(
                            entry.label,
                            style: TextStyle(
                              fontSize: 12,
                              color: sheetContext.ibd.textSecondary,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SelectableText(
                            entry.value,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const Divider(height: 24),
              Text(
                '来源记录：${row['ref_id'] ?? ''}',
                style: const TextStyle(fontSize: 11),
              ),
              Text(
                '事件 ID：${row['id'] ?? ''}',
                style: const TextStyle(fontSize: 11),
              ),
              const SizedBox(height: 10),
              Text(
                '时间轴只呈现记录与趋势，不替代医生判断。',
                style: TextStyle(
                  fontSize: 11,
                  color: sheetContext.ibd.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          Text(
            hint,
            style: TextStyle(
              fontSize: 11,
              color: context.ibd.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _eventTile(
    BuildContext context,
    Map<String, dynamic> row,
    bool historical,
  ) {
    final type = timelineEventTypeFromCode('${row['type'] ?? ''}');
    final color =
        type == null ? context.ibd.textSecondary : _color(context, type);
    final icon = type == null ? Icons.circle : _icon(type);
    final at = normalizeTimelineAt('${row['at'] ?? ''}');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.ibd.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showDetail(context, row),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$at · ${type?.label ?? timelineTypeLabel('${row['type'] ?? ''}')}',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                  if (historical)
                    Text(
                      '历史事件',
                      style: TextStyle(
                        fontSize: 10,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                  Text(
                    '${row['title'] ?? ''}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  if ('${row['subtitle'] ?? ''}'.trim().isNotEmpty)
                    Text(
                      '${row['subtitle']}',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
