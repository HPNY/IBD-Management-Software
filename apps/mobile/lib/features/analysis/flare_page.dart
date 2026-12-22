import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/flare/flare_repository.dart';
import '../../core/flare/flare_service.dart';
import '../../core/flare/flare_summary.dart';
import '../../core/ui/disclaimer.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// 发作预警页（PRD §2.7.3）。
///
/// R14-11：每次评估落库（时间 / 级别 / 触发项），并提供摘要复制与分享；
/// 只搬运本机记录与规则结果，不生成诊断结论、不给治疗建议。
class FlarePage extends StatefulWidget {
  const FlarePage({
    super.key,
    this.service,
    this.repo,
    this.copy,
    this.share,
    this.now,
  });

  /// 评估服务；默认读本机症状/排便/检验记录。
  final FlareService? service;

  /// 评估记录仓储；默认写本机 `flare_assessments` 表。
  final FlareAssessmentRepository? repo;

  /// 复制回调（测试注入）；默认写系统剪贴板。
  final Future<void> Function(String text)? copy;

  /// 分享回调（测试注入）；默认调系统分享面板。
  final Future<void> Function(String text)? share;

  /// 评估时间（测试注入固定时刻）。
  final DateTime Function()? now;

  @override
  State<FlarePage> createState() => _FlarePageState();
}

class _FlarePageState extends State<FlarePage> {
  late final FlareService _service = widget.service ?? FlareService();
  late final FlareAssessmentRepository _repo =
      widget.repo ?? FlareAssessmentRepository();

  FlareResult? _result;
  List<FlareAssessment> _history = const [];
  bool _busy = false;
  String? _error;
  String? _note;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      final result = await _service.assess();
      final at = widget.now?.call() ?? DateTime.now();
      try {
        await _repo.insert(
          level: result.level.name,
          headline: result.headline,
          reasons: result.reasons,
          advice: result.advice,
          at: at,
        );
      } catch (e) {
        // 落库失败不影响本次评估展示，但要让用户知道记录没写进去。
        _note = '本次评估已显示，但未能写入本机记录：${ibdErrorMessage(e)}';
      }
      List<FlareAssessment> history = const [];
      try {
        history = await _repo.listAll(limit: 5);
      } catch (_) {
        history = const [];
      }
      if (!mounted) return;
      setState(() {
        _result = result;
        _history = history;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '评估失败：${ibdErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copySummary() async {
    final result = _result;
    if (result == null) return;
    final text = flareSummaryText(result, at: widget.now?.call());
    final copy = widget.copy;
    try {
      if (copy != null) {
        await copy(text);
      } else {
        await Clipboard.setData(ClipboardData(text: text));
      }
      if (!mounted) return;
      _snack('摘要已复制，可粘贴给医生或在复诊时出示。');
    } catch (e) {
      if (!mounted) return;
      _snack('复制失败：${ibdErrorMessage(e)}');
    }
  }

  Future<void> _shareSummary() async {
    final result = _result;
    if (result == null) return;
    final text = flareSummaryText(result, at: widget.now?.call());
    final share = widget.share;
    try {
      if (share != null) {
        await share(text);
      } else {
        await Share.share(text, subject: 'IBDers 发作预警摘要');
      }
    } catch (e) {
      if (!mounted) return;
      _snack('分享失败：${ibdErrorMessage(e)}');
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Color _color(FlareLevel l) {
    switch (l) {
      case FlareLevel.red:
        return context.ibd.danger;
      case FlareLevel.yellow:
        return context.ibd.warning;
      case FlareLevel.green:
        return context.ibd.success;
    }
  }

  IconData _icon(FlareLevel l) {
    switch (l) {
      case FlareLevel.red:
        return Icons.emergency_rounded;
      case FlareLevel.yellow:
        return Icons.warning_amber_rounded;
      case FlareLevel.green:
        return Icons.check_circle_rounded;
    }
  }

  Color _levelColor(String code) {
    final level = flareLevelFromCode(code);
    if (level == null) return context.ibd.textSecondary;
    return _color(level);
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('发作预警')),
      body: _busy && r == null
          ? const Center(child: CircularProgressIndicator())
          : r == null
              ? Center(
                  child: Text(_error ?? '暂无评估结果'),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            _color(r.level),
                            _color(r.level).withValues(alpha: 0.75),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(
                        children: [
                          Icon(_icon(r.level), color: Colors.white, size: 40),
                          const SizedBox(height: 12),
                          Text(
                            r.headline,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      '依据',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    ...r.reasons.map(
                      (e) => Card(
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.radio_button_unchecked_rounded,
                            color: _color(r.level),
                            size: 16,
                          ),
                          title: Text(e),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '可以怎么做',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          r.advice,
                          style: const TextStyle(height: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '本预警基于本机症状与检验记录，不构成医疗诊断。',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                    if (_note != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _note!,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.ibd.warning,
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 12,
                          color: context.ibd.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _copySummary,
                            icon: const Icon(Icons.copy_all_rounded, size: 18),
                            label: const Text('复制摘要'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _shareSummary,
                            icon: const Icon(Icons.ios_share_rounded, size: 18),
                            label: const Text('分享摘要'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy ? null : _load,
                      child: Text(_busy ? '评估中…' : '重新评估'),
                    ),
                    const SizedBox(height: 20),
                    if (_history.isNotEmpty) ...[
                      Text(
                        '评估记录（近 ${_history.length} 次）',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ..._history.map(
                        (item) => Card(
                          child: ListTile(
                            dense: true,
                            leading: Icon(
                              Icons.history_rounded,
                              size: 18,
                              color: _levelColor(item.level),
                            ),
                            title: Text(
                              flareAssessmentLine(item),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              item.headline,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      '评估记录只存在本机；复制或分享出去的摘要不含用药剂量与身份信息。',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // T7：非诊断/非治疗声明
                    const DisclaimerFooter(),
                  ],
                ),
    );
  }
}
