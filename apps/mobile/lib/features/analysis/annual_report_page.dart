import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/report/annual_report.dart';
import '../../core/exam/activity_score.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// 年度报告：默认最近完整年自动构建 + 同比/检查手术汇总 + 年度关键指标趋势图 + 分享（G3）。
///
/// R14-08：年度趋势图只取本机可数值比较的检验结果，不判断缓解/达标。
class AnnualReportPage extends StatefulWidget {
  const AnnualReportPage({super.key, this.builder, this.trends});

  /// 可注入构建器（测试/复用）；默认直读本机库。
  final AnnualReportBuilder? builder;
  final AnnualTrendBuilder? trends;

  @override
  State<AnnualReportPage> createState() => _AnnualReportPageState();
}

class _AnnualReportPageState extends State<AnnualReportPage> {
  late final AnnualReportBuilder _builder =
      widget.builder ?? AnnualReportBuilder();
  late final AnnualTrendBuilder _trendBuilder =
      widget.trends ?? AnnualTrendBuilder();

  late int _year = AnnualReportBuilder.defaultRecentCompleteYear();
  AnnualReport? _report;
  bool _busy = false;
  String? _msg;

  /// R14-08：本年度有数据的指标序列（无数据的指标不返回）。
  List<AnnualTrendSeries> _trendSeries = const [];
  String? _trendMetric;
  String? _trendErr;

  @override
  void initState() {
    super.initState();
    // G3 自动体验：进入即构建默认年份，无需手点。
    _build();
  }

  Future<void> _build() async {
    setState(() {
      _busy = true;
      _msg = null;
      _trendErr = null;
    });
    try {
      final r = await _builder.build(year: _year);
      setState(() => _report = r);
    } catch (e) {
      // U19：错误文案经 ibdErrorMessage 单点转换，不直接拼异常原文。
      setState(() => _msg = '生成失败：${ibdErrorMessage(e)}');
    }
    // R14-08：趋势图读失败不影响报告正文，单独降级提示。
    try {
      final series = await _trendBuilder.build(year: _year);
      if (!mounted) return;
      setState(() {
        _trendSeries = series;
        _trendErr = null;
        _trendMetric = series.isEmpty
            ? null
            : (series.any((s) => s.metric == _trendMetric)
                ? _trendMetric
                : series.first.metric);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _trendSeries = const [];
        _trendMetric = null;
        _trendErr = '趋势数据读取失败：${ibdErrorMessage(e)}';
      });
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  void _shiftYear(int delta) {
    setState(() {
      _year += delta;
      _report = null;
      _trendSeries = const [];
      _trendMetric = null;
      _trendErr = null;
    });
    _build();
  }

  /// R14-08：当前选中的年度趋势序列。
  AnnualTrendSeries? get _trend {
    if (_trendSeries.isEmpty) return null;
    for (final s in _trendSeries) {
      if (s.metric == _trendMetric) return s;
    }
    return _trendSeries.first;
  }

  /// V13-12：检查行 = 日期 + 类型 + 评分（类型/值/分段）；无评分不加后缀。
  String _examLine(Map<String, dynamic> e) {
    final base = '· ${e['date']} ${e['type'] ?? ''}';
    final s = ActivityScore.ofRow(e);
    return s == null ? base : '$base · ${s.display}';
  }

  @override
  Widget build(BuildContext context) {
    final text = _report?.toText() ?? '';
    final delta = _report?.delta;
    if (_busy && _report == null) {
      return Scaffold(
        appBar: AppBar(title: Text('$_year 年度报告')),
        body: IbdLoadingView(label: '正在生成 $_year 年度报告…'),
      );
    }
    if (_msg != null && _report == null) {
      return Scaffold(
        appBar: AppBar(title: Text('$_year 年度报告')),
        body: IbdErrorView(
          message: '这一年还没有可汇总的记录，或生成过程出错。',
          detail: _msg,
          onRetry: _build,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text('$_year 年度报告')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              IconButton(
                onPressed: _year > 2015 && !_busy ? () => _shiftYear(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text('$_year', style: Theme.of(context).textTheme.titleLarge),
              IconButton(
                onPressed: _year < DateTime.now().year && !_busy
                    ? () => _shiftYear(1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
              const Spacer(),
              FilledButton(
                // 同上：Row 内必须给有限最小宽度（U14 根因）
                style: FilledButton.styleFrom(
                  minimumSize: const Size(64, 44),
                ),
                onPressed: _busy ? null : _build,
                child: Text(_busy ? '生成中…' : '重新生成'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '默认展示 ${AnnualReportBuilder.defaultRecentCompleteYear()} 年（最近完整年），可用箭头切换。',
            style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
          ),
          const SizedBox(height: 12),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_msg!, style: TextStyle(color: context.ibd.danger)),
            ),
          if (_busy && _report == null)
            const Center(
                child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator())),
          if (_report != null) ...[
            if (delta != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '与 ${_year - 1} 年对比',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(delta.summary),
                    ],
                  ),
                ),
              ),
            if ((_report!.exams.isNotEmpty || _report!.surgeries.isNotEmpty) &&
                delta != null)
              const SizedBox(height: 4),
            if (_report!.exams.isNotEmpty || _report!.surgeries.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '检查 ${_report!.exams.length} · 手术 ${_report!.surgeries.length}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          for (final e in _report!.exams.take(3)) _examLine(e),
                          for (final s in _report!.surgeries.take(3))
                            '· ${s['date']} ${s['type'] ?? s['procedure'] ?? ''}',
                        ].join('\n'),
                        style: const TextStyle(fontSize: 13, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            _trendCard(),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(text, style: const TextStyle(height: 1.5)),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Share.share(text),
              icon: const Icon(Icons.share_rounded),
              label: const Text('分享年度报告'),
            ),
          ] else if (!_busy)
            Text(
              '正在自动汇总本机一年数据…',
              style: TextStyle(color: context.ibd.textSecondary),
            ),
        ],
      ),
    );
  }

  /// R14-08：年度关键指标趋势卡（指标切换 + 折线 + 记录值摘要）。
  Widget _trendCard() {
    final series = _trend;
    if (series == null) {
      if (_trendErr == null) return const SizedBox.shrink();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('年度关键指标趋势',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(_trendErr!,
                  style: TextStyle(fontSize: 12, color: context.ibd.danger)),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('年度关键指标趋势',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              '$_year 年 · 只呈现记录值，不判断缓解/达标。',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final s in _trendSeries)
                  ChoiceChip(
                    label: Text(s.metric),
                    selected: s.metric == series.metric,
                    onSelected: (_) => setState(() => _trendMetric = s.metric),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (series.hasEnough)
              SizedBox(
                height: 180,
                child: CustomPaint(
                  painter: _AnnualTrendPainter(
                    points: series.points,
                    lineColor: context.ibd.brandInk,
                    labelColor: context.ibd.textSecondary,
                    gridColor: context.ibd.divider,
                  ),
                  child: const SizedBox.expand(),
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24),
                alignment: Alignment.center,
                child: Text(
                  '本年度该指标只有 ${series.points.length} 个数据点，暂不出趋势线。',
                  style: TextStyle(
                    fontSize: 13,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Text(
              '${series.summary}${series.unit.isEmpty ? '' : '（${series.unit}）'}',
              style: TextStyle(fontSize: 12, color: context.ibd.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// R14-08：只画「记录值折线」，不含阈值判定，避免暗示缓解/达标。
class _AnnualTrendPainter extends CustomPainter {
  _AnnualTrendPainter({
    required this.points,
    required this.lineColor,
    required this.labelColor,
    required this.gridColor,
  });

  final List<AnnualTrendPoint> points;
  final Color lineColor;
  final Color labelColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const pad = EdgeInsets.fromLTRB(44, 14, 12, 24);
    final w = size.width - pad.horizontal;
    final h = size.height - pad.vertical;
    if (w <= 0 || h <= 0) return;

    var lo = points.first.value;
    var hi = points.first.value;
    for (final p in points) {
      if (p.value < lo) lo = p.value;
      if (p.value > hi) hi = p.value;
    }
    if (hi == lo) {
      hi += 1;
      lo -= 1;
    } else {
      final padV = (hi - lo) * 0.15;
      lo -= padV;
      hi += padV;
    }

    double xOf(int i) =>
        pad.left + (points.length == 1 ? w / 2 : w * i / (points.length - 1));
    double yOf(double v) => pad.top + h * (1 - (v - lo) / (hi - lo));

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = pad.top + h * i / 3;
      canvas.drawLine(Offset(pad.left, y), Offset(pad.left + w, y), grid);
      _text(canvas, formatNum(hi - (hi - lo) * i / 3), Offset(2, y - 6),
          labelColor, 10);
    }

    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset(xOf(i), yOf(points[i].value));
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(path, line);

    final dot = Paint()..color = lineColor;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(Offset(xOf(i), yOf(points[i].value)), 3.5, dot);
    }

    _text(canvas, points.first.date, Offset(pad.left, size.height - 16),
        labelColor, 10);
    _text(
      canvas,
      points.last.date,
      Offset(size.width - 72, size.height - 16),
      labelColor,
      10,
    );
  }

  void _text(Canvas canvas, String text, Offset at, Color color, double size) {
    final tp = TextPainter(
      text:
          TextSpan(text: text, style: TextStyle(fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(covariant _AnnualTrendPainter old) =>
      old.points != points ||
      old.lineColor != lineColor ||
      old.labelColor != labelColor ||
      old.gridColor != gridColor;
}
