import 'package:flutter/material.dart';

import '../../core/checkin/symptom_wellness.dart';
import '../../core/db/repositories.dart';
import '../../core/lab/lab_dictionary.dart';
import '../../core/lab/lab_reference.dart';
import '../../core/lab/lab_value.dart';
import '../../core/lab/trend_window.dart';
import '../../core/medication/medication_history_repositories.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// D1：核心检验指标趋势（本机 labs 数据，Canvas 折线）。
///
/// V13-04：FCP 参考线数据化（≤50 阴性 / 150 灰区上限 / 200 报告上限示例），
/// 阈值只在 core/lab/lab_reference.dart 定义一次，本页只做展示。
/// V13-07：指标下拉只读字典核心项（kCoreMetricNames），不再硬编码 7 项。
class TrendPage extends StatefulWidget {
  const TrendPage({
    super.key,
    this.embedded = true,
    this.repo,
    this.symptomRepo,
    this.changes,
  });

  final bool embedded;

  /// 测试注入（生产走默认构造）。
  final LabSeriesRepository? repo;
  final SymptomRepository? symptomRepo;

  /// R14-06：用药变更史（图上的竖线节点）；测试注入。
  final MedicationChangeRepository? changes;

  /// 趋势下拉指标：字典核心 14 项（V13-07 验收：下拉无字典外指标）。
  static List<String> get metrics => kCoreMetricNames;

  @override
  State<TrendPage> createState() => _TrendPageState();
}

/// R14-06：同轴多指标配色（最多 3 条，取色板循环）。
const List<Color> _metricColors = [
  Color(0xFF1D4ED8),
  Color(0xFFB45309),
  Color(0xFF0F766E),
];

/// 一条水平参考线（V13-04：数据化，避免把 200 写进绘图代码）。
class _RefLine {
  const _RefLine(
      {required this.value, required this.label, required this.color});

  final double value;
  final String label;
  final Color color;
}

class _TrendPageState extends State<TrendPage> {
  late final LabSeriesRepository _repo = widget.repo ?? LabSeriesRepository();
  late final SymptomRepository _sym = widget.symptomRepo ?? SymptomRepository();
  late final MedicationChangeRepository _changesRepo =
      widget.changes ?? MedicationChangeRepository();

  /// R14-06：同轴叠加 1–3 个指标（默认 1 个，与 V13-07 单指标行为一致）。
  final List<String> _metrics = ['超敏C反应蛋白'];
  final Map<String, List<Map<String, dynamic>>> _byMetric = {};

  /// R14-06：时间范围，默认近 1 年（与时间轴默认窗口一致）。
  TrendWindow _window = TrendWindow.y1;
  List<Map<String, dynamic>> _changes = [];
  String? _notice;
  // V13-19：体重来自每日打卡（symptom_diaries.weight_kg），不进实验室指标字典。
  List<Map<String, dynamic>> _diaries = [];
  Map<String, Map<String, dynamic>> _latest = {};
  bool _busy = false;
  String? _error;

  // FCP 参考线开关（默认：阴性线与灰区上限开，报告上限示例关）。
  bool _showNegativeLine = true;
  bool _showGrayLine = true;
  bool _showReportMaxLine = false;

  /// FCP 参考线只在「只选 FCP 一个指标」时叠加；多指标同轴不画参考线，
  /// 避免把不同量纲的线混在一起。
  bool get _isFcp => _metrics.length == 1 && _metrics.first == kFcpMetricName;

  /// FCP 三层参考线；非 FCP 指标无参考线。
  List<_RefLine> _refLines(BuildContext context) {
    if (!_isFcp) return const [];
    return [
      if (_showNegativeLine)
        _RefLine(
          value: kFcpNegativeMax,
          label: '≤ ${kFcpNegativeMax.toStringAsFixed(0)} 阴性',
          color: const Color(0xFF2E7D5B),
        ),
      if (_showGrayLine)
        _RefLine(
          value: kFcpGrayMax,
          label: '${kFcpGrayMax.toStringAsFixed(0)} 灰区上限',
          color: const Color(0xFFB7791F),
        ),
      if (_showReportMaxLine)
        _RefLine(
          value: kFcpReportRefMaxExample,
          label: '${kFcpReportRefMaxExample.toStringAsFixed(0)} 报告上限示例',
          color: const Color(0xFF8A8F98),
        ),
    ];
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final byMetric = <String, List<Map<String, dynamic>>>{};
      for (final m in _metrics) {
        byMetric[m] = await _repo.seriesByName(m);
      }
      final latest = await _repo.latestCore();
      final d = await _sym.listAll();
      // 用药变更史只用于图上的竖线：读不到就不画，不影响主曲线。
      List<Map<String, dynamic>> changes = const [];
      try {
        changes = await _changesRepo.listAll();
      } catch (_) {
        changes = const [];
      }
      if (!mounted) return;
      setState(() {
        _byMetric
          ..clear()
          ..addAll(byMetric);
        _latest = latest;
        _diaries = d;
        _changes = changes;
      });
    } catch (e) {
      // P1-5：原来只有 finally 清 busy，读取失败会被渲染成「暂无数据」。
      if (mounted) setState(() => _error = ibdErrorMessage(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  /// R14-06：切换同轴指标；上限 3 个、下限 1 个，越界只提示不改状态。
  void _toggleMetric(String m) {
    setState(() {
      if (_metrics.contains(m)) {
        if (_metrics.length == 1) {
          _notice = '至少保留一个指标。';
          return;
        }
        _metrics.remove(m);
        _notice = null;
      } else if (_metrics.length >= kTrendMaxOverlayMetrics) {
        _notice = '最多同时比较 $kTrendMaxOverlayMetrics 个指标，先取消一个再选。';
        return;
      } else {
        _metrics.add(m);
        _notice = null;
      }
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // V13-10：只有纯数值进曲线。带运算符（`>1800`）或定性（`阴性`）的
    // 结果只按原文记录，不参与曲线、min/max 与点数统计。
    // R14-06：按选中指标逐条构建序列，先按时间窗口过滤再取可比值。
    final now = DateTime.now();
    final seriesData = <_TrendSeriesData>[];
    var excludedCount = 0;
    var comparableCount = 0;
    for (var i = 0; i < _metrics.length; i++) {
      final name = _metrics[i];
      final rows = _byMetric[name] ?? const <Map<String, dynamic>>[];
      final inWindow = trendSeriesInWindow(rows, _window, now: now);
      final comparable =
          inWindow.where((e) => LabValue.ofRow(e).canCompare).toList();
      excludedCount += inWindow.length - comparable.length;
      comparableCount += comparable.length;
      final points = <_TrendPoint>[];
      for (final e in comparable) {
        final date = DateTime.tryParse('${e['date']}');
        final value = LabValue.ofRow(e).value;
        if (date == null || value == null) continue;
        points.add(_TrendPoint(date: date, value: value));
      }
      points.sort((a, b) => a.date.compareTo(b.date));
      seriesData.add(_TrendSeriesData(
        label: name,
        color: _metricColors[i % _metricColors.length],
        points: points,
      ));
    }
    final allValues = [
      for (final s in seriesData)
        for (final p in s.points) p.value,
    ];
    final allDates = [
      for (final s in seriesData)
        for (final p in s.points) p.date,
    ];
    final refLines = _refLines(context);
    var maxV =
        allValues.isEmpty ? 1.0 : allValues.reduce((a, b) => a > b ? a : b);
    var minV =
        allValues.isEmpty ? 0.0 : allValues.reduce((a, b) => a < b ? a : b);
    // 时间轴：有窗口起点就用窗口；全部模式用数据首末；无数据用近 12 个月占位。
    final winStart = trendWindowStart(_window, now);
    DateTime start;
    DateTime end;
    if (winStart != null) {
      start = winStart;
      end = now;
    } else if (allDates.isNotEmpty) {
      start = allDates.reduce((a, b) => a.isBefore(b) ? a : b);
      end = allDates.reduce((a, b) => a.isAfter(b) ? a : b);
    } else {
      start = DateTime(now.year, now.month - 12, now.day);
      end = now;
    }
    if (!end.isAfter(start)) end = start.add(const Duration(days: 1));
    final changeDates = trendChangeDates(_changes)
        .where((d) => !d.isBefore(start) && !d.isAfter(end))
        .toList();
    // 参考线纳入缩放，避免线被裁到绘图区外。
    for (final l in refLines) {
      if (l.value > maxV) maxV = l.value;
      if (l.value < minV) minV = l.value;
    }
    if (maxV == minV) maxV = minV + 1;

    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: const Text('指标趋势'),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: _busy
          ? const IbdLoadingView(label: '正在加载趋势数据…')
          : _error != null
              ? IbdErrorView(
                  title: '趋势加载失败',
                  message: '无法读取本机检验与打卡数据，曲线暂不可用。',
                  detail: _error,
                  onRetry: _load,
                )
              : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: TrendPage.metrics.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final m = TrendPage.metrics[i];
                      final sel = _metrics.contains(m);
                      return ChoiceChip(
                        label: Text(m, style: const TextStyle(fontSize: 12)),
                        selected: sel,
                        onSelected: (_) => _toggleMetric(m),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                // R14-06：时间范围（PRD §2.1.3：3 个月 / 6 个月 / 1 年 / 全部）。
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<TrendWindow>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      for (final w in TrendWindow.values)
                        ButtonSegment(value: w, label: Text(w.label)),
                    ],
                    selected: {_window},
                    onSelectionChanged: (selection) {
                      setState(() => _window = selection.first);
                    },
                  ),
                ),
                if (_notice != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _notice!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ],
                if (_isFcp) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilterChip(
                        label: const Text('≤50 阴性',
                            style: TextStyle(fontSize: 11)),
                        selected: _showNegativeLine,
                        onSelected: (v) =>
                            setState(() => _showNegativeLine = v),
                      ),
                      FilterChip(
                        label: const Text('150 灰区上限',
                            style: TextStyle(fontSize: 11)),
                        selected: _showGrayLine,
                        onSelected: (v) => setState(() => _showGrayLine = v),
                      ),
                      FilterChip(
                        label: const Text('200 报告上限',
                            style: TextStyle(fontSize: 11)),
                        selected: _showReportMaxLine,
                        onSelected: (v) =>
                            setState(() => _showReportMaxLine = v),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Container(
                  height: 240,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.ibd.surface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: allValues.isEmpty
                      ? Center(
                          child: Text(
                            comparableCount == 0 && excludedCount > 0
                                ? '「${_metrics.join('、')}」在「${_window.label}」内只有运算符或定性结果\n'
                                    '（如 >1800、阴性），已按原文记录，不绘制曲线'
                                : '暂无「${_metrics.join('、')}」在「${_window.label}」的数据\n可到首页手动录入检验，或把时间范围切到「全部」',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: context.ibd.textSecondary),
                          ),
                        )
                      : CustomPaint(
                          painter: _TrendChartPainter(
                            series: seriesData,
                            start: start,
                            end: end,
                            minV: minV,
                            maxV: maxV,
                            changeDates: changeDates,
                            labelColor: context.ibd.textSecondary,
                            gridColor: context.ibd.divider,
                            changeColor: const Color(0xFF8A8F98),
                            refLines: refLines,
                          ),
                          size: const Size(double.infinity, 240),
                        ),
                ),
                if (_isFcp) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in kFcpTiers)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: context.ibd.brandSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${t.label} ${t.range} · ${t.source}',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    kFcpRefLegendNote,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: context.ibd.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                // R14-06：同轴图例（每条序列一行，含该指标的 min/max/点数）。
                for (final s in seriesData)
                  if (s.points.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: s.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${s.label}：min '
                              '${s.points.map((p) => p.value).reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} · '
                              'max ${s.points.map((p) => p.value).reduce((a, b) => a > b ? a : b).toStringAsFixed(2)} · '
                              '${s.points.length} 个点',
                              style: TextStyle(
                                fontSize: 12,
                                color: context.ibd.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                if (excludedCount > 0)
                  Text(
                    '另有 $excludedCount 条运算符/定性结果只记录原文，不进曲线。',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                if (changeDates.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '用药变更节点：${changeDates.map((d) => d.toIso8601String().substring(0, 10)).join('、')}'
                    '（图中灰色竖线）',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: context.ibd.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                const Text(
                  '最近一次核心指标',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 8),
                if (_latest.isEmpty)
                  Text('暂无数据',
                      style: TextStyle(color: context.ibd.textSecondary)),
                ..._latest.entries.map((e) {
                  // V13-10：原文原样展示（`>1800` / `阴性`），不显示 null。
                  final v = labValueDisplay(e.value);
                  return Card(
                    child: ListTile(
                      dense: true,
                      title: Text(e.key),
                      trailing: Text(
                        '$v ${e.value['unit'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('${e.value['date']}'),
                    ),
                  );
                }),
                const SizedBox(height: 20),
                const Text(
                  '体重趋势（来自每日打卡）',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 8),
                _WeightTrendCard(points: weightPoints(_diaries)),
              ],
            ),
    );
  }
}

/// R14-06：一个数据点（日期 + 数值）。
class _TrendPoint {
  const _TrendPoint({required this.date, required this.value});

  final DateTime date;
  final double value;
}

/// R14-06：一条同轴序列（指标名 + 颜色 + 窗口内的点）。
class _TrendSeriesData {
  _TrendSeriesData({
    required this.label,
    required this.color,
    required this.points,
  });

  final String label;
  final Color color;
  final List<_TrendPoint> points;
}

/// R14-06：同轴多指标折线。x 轴按日期定位（窗口起点到终点），
/// 用药变更日期画灰色竖虚线；参考线只在单选 FCP 时由页面传入。
class _TrendChartPainter extends CustomPainter {
  _TrendChartPainter({
    required this.series,
    required this.start,
    required this.end,
    required this.minV,
    required this.maxV,
    required this.changeDates,
    required this.labelColor,
    required this.gridColor,
    required this.changeColor,
    required this.refLines,
  });

  final List<_TrendSeriesData> series;
  final DateTime start;
  final DateTime end;
  final double minV;
  final double maxV;
  final List<DateTime> changeDates;
  final Color labelColor;
  final Color gridColor;
  final Color changeColor;
  final List<_RefLine> refLines;

  static const EdgeInsets _pad = EdgeInsets.fromLTRB(40, 16, 12, 26);

  double _x(DateTime d, double width) {
    final total = end.difference(start).inMinutes;
    if (total <= 0) return _pad.left + (width - _pad.horizontal) / 2;
    final t = d.difference(start).inMinutes / total;
    return _pad.left + (width - _pad.horizontal) * t.clamp(0.0, 1.0);
  }

  double _y(double v, double height) {
    final h = height - _pad.vertical;
    final t = (v - minV) / (maxV - minV);
    return _pad.top + h * (1 - t);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    const rows = 4;
    for (var i = 0; i <= rows; i++) {
      final v = minV + (maxV - minV) * i / rows;
      final y = _y(v, size.height);
      canvas.drawLine(
        Offset(_pad.left, y),
        Offset(size.width - _pad.right, y),
        grid,
      );
      _text(canvas, v.toStringAsFixed(v.abs() >= 100 ? 0 : 2), Offset(0, y - 6),
          labelColor, 9);
    }
    for (final l in refLines) {
      if (l.value < minV || l.value > maxV) continue;
      final y = _y(l.value, size.height);
      _dashedLine(canvas, Offset(_pad.left, y),
          Offset(size.width - _pad.right, y), l.color);
      _text(canvas, l.label, Offset(size.width - _pad.right - 110, y - 12),
          l.color, 9);
    }
    for (final d in changeDates) {
      final x = _x(d, size.width);
      _dashedLine(canvas, Offset(x, _pad.top),
          Offset(x, size.height - _pad.bottom), changeColor);
      _text(canvas, '用药', Offset(x - 11, _pad.top - 12), changeColor, 8.5);
    }
    for (final s in series) {
      if (s.points.isEmpty) continue;
      final path = Path();
      for (var i = 0; i < s.points.length; i++) {
        final p = s.points[i];
        final offset = Offset(_x(p.date, size.width), _y(p.value, size.height));
        if (i == 0) {
          path.moveTo(offset.dx, offset.dy);
        } else {
          path.lineTo(offset.dx, offset.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
      for (final p in s.points) {
        canvas.drawCircle(
          Offset(_x(p.date, size.width), _y(p.value, size.height)),
          3,
          Paint()..color = s.color,
        );
      }
    }
    final axisY = size.height - _pad.bottom + 6;
    _text(canvas, _day(start), Offset(_pad.left, axisY), labelColor, 9);
    final endLabel = _day(end);
    _text(
        canvas,
        endLabel,
        Offset(size.width - _pad.right - endLabel.length * 5.5, axisY),
        labelColor,
        9);
  }

  void _dashedLine(Canvas canvas, Offset a, Offset b, Color color) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    var t = 0.0;
    while (t < total) {
      final endT = t + 4 > total ? total : t + 4;
      canvas.drawLine(a + dir * t, a + dir * endT, paint);
      t = endT + 4;
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    Color color,
    double fontSize,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  bool shouldRepaint(covariant _TrendChartPainter old) =>
      old.start != start ||
      old.end != end ||
      old.minV != minV ||
      old.maxV != maxV ||
      old.series.length != series.length ||
      old.changeDates.length != changeDates.length;
}

class _WeightTrendCard extends StatelessWidget {
  const _WeightTrendCard({required this.points});

  final List<({String date, double value})> points;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '还没有记录体重。到「今日打卡 → 体重与体温」填一次，这里就会出现曲线。',
            style: TextStyle(color: context.ibd.textSecondary, height: 1.5),
          ),
        ),
      );
    }
    final values = points.map((p) => p.value).toList();
    final minV = values.reduce((a, b) => a < b ? a : b);
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final first = points.first.value;
    final last = points.last.value;
    final delta = last - first;
    final deltaText = delta == 0
        ? '与首次持平'
        : '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)} kg';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '最近 ${last.toStringAsFixed(1)} kg · 共 ${points.length} 个点 · '
              '${points.first.date} 起 $deltaText',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 180,
              child: CustomPaint(
                painter: _LineChartPainter(
                  values: values,
                  minV: minV,
                  maxV: maxV == minV ? minV + 1 : maxV,
                  dates: points.map((p) => p.date).toList(),
                  dotColor: context.ibd.brandInk,
                  labelColor: context.ibd.textSecondary,
                  gridColor: context.ibd.divider,
                ),
                size: const Size(double.infinity, 180),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '体重只作自我观察，短期波动不代表病情；明显下降请咨询医生。',
              style: TextStyle(fontSize: 11, color: context.ibd.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({
    required this.values,
    required this.minV,
    required this.maxV,
    required this.dates,
    required this.dotColor,
    required this.labelColor,
    required this.gridColor,
  });

  final List<double> values;
  final double minV;
  final double maxV;
  final List<String> dates;

  /// CustomPainter 拿不到 BuildContext，颜色由 build 处注入（U5）。
  final Color dotColor;
  final Color labelColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final paintLine = Paint()
      ..color = dotColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final paintDot = Paint()..color = dotColor;
    final paintGrid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    const pad = 24.0;
    final w = size.width - pad * 2;
    final h = size.height - pad * 2;
    final range = (maxV - minV) == 0 ? 1.0 : (maxV - minV);

    for (var i = 0; i <= 4; i++) {
      final y = pad + h * i / 4;
      canvas.drawLine(Offset(pad, y), Offset(size.width - pad, y), paintGrid);
    }

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x =
          values.length == 1 ? pad + w / 2 : pad + w * i / (values.length - 1);
      final y = pad + h - (values[i] - minV) / range * h;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      canvas.drawCircle(Offset(x, y), 4, paintDot);
    }
    canvas.drawPath(path, paintLine);

    final tp = TextPainter(
      text: TextSpan(
        text: maxV.toStringAsFixed(1),
        style: TextStyle(fontSize: 10, color: labelColor),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(0, 10));
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter old) =>
      old.values != values ||
      old.minV != minV ||
      old.maxV != maxV ||
      old.dotColor != dotColor ||
      old.labelColor != labelColor ||
      old.gridColor != gridColor;
}
