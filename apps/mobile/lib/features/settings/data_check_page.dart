import 'package:flutter/material.dart';

import '../../core/db/local_db.dart';
import '../../core/diagnostics/data_integrity_check.dart';
import '../../core/ui/theme.dart';
import '../injection/injection_page.dart';
import '../medication/medication_page.dart';
import '../parse/parse_review_page.dart';
import '../parse/processed_pdf_page.dart';
import '../todo/todo_page.dart';
import '../analysis/timeline_page.dart';

/// V13-41 / PRD §4.5：数据体检页。
///
/// 只提示问题、不自动修改数据；每项三态（通过 / 失败 / 无法判定），
/// 失败项给修复入口。整个流程只读本机数据库，无网络也能跑。
class DataCheckPage extends StatefulWidget {
  const DataCheckPage({super.key, this.runner});

  /// 测试注入自检实现；生产走 `runDataIntegrityChecks()`。
  final Future<DataIntegrityReport> Function()? runner;

  @override
  State<DataCheckPage> createState() => _DataCheckPageState();
}

class _DataCheckPageState extends State<DataCheckPage> {
  DataIntegrityReport? _report;
  bool _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final runner = widget.runner;
      final report =
          runner != null ? await runner() : await runDataIntegrityChecks();
      if (!mounted) return;
      setState(() {
        _report = report;
        _running = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '自检没有跑完：$error';
        _running = false;
      });
    }
  }

  /// 修复入口：只做「打开对应页面 / 触发建表升级」，不改数据。
  Future<void> _fix(IntegrityCheck check) async {
    switch (check.fix) {
      case IntegrityFix.none:
        return;
      case IntegrityFix.upgradeDb:
        await LocalDb.instance.database;
        await _run();
        return;
      case IntegrityFix.ensureTables:
        final db = await LocalDb.instance.database;
        await LocalDb.instance.ensureParseReviewQueueTable(db);
        await LocalDb.instance.ensureProcessedPdfLogTable(db);
        await LocalDb.instance.ensureRecordTables(db);
        await LocalDb.instance.ensureMedicationHistoryTables(db);
        await LocalDb.instance.ensureTimelineEventTable(db);
        await LocalDb.instance.ensureTodoTable(db);
        await _run();
        return;
      case IntegrityFix.reviewQueue:
        await _push(const ParseReviewPage());
        return;
      case IntegrityFix.processedPdf:
        await _push(const ProcessedPdfPage());
        return;
      case IntegrityFix.injection:
        await _push(const InjectionPage());
        return;
      case IntegrityFix.monitoring:
      case IntegrityFix.medications:
        await _push(const MedicationPage());
        return;
      case IntegrityFix.todos:
        await _push(const TodoPage());
        return;
      case IntegrityFix.timeline:
        await _push(const TimelinePage());
        return;
    }
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    await _run();
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Scaffold(
      appBar: AppBar(
        title: const Text('数据体检'),
        actions: [
          IconButton(
            tooltip: '重新自检',
            onPressed: _running ? null : _run,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _running && report == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _summary(context, report),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFB91C1C)),
                  ),
                ],
                if (report != null) ...[
                  const SizedBox(height: 12),
                  for (var i = 0; i < report.checks.length; i++) ...[
                    _checkCard(context, i + 1, report.checks[i]),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    '自检只读本机数据，不自动修改记录；失败项只给入口，是否处理由你决定。',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _summary(BuildContext context, DataIntegrityReport? report) {
    final fail = report?.failedCount ?? 0;
    final unknown = report?.unknownCount ?? 0;
    final pass = report?.passedCount ?? 0;
    final color = report == null
        ? context.ibd.textSecondary
        : (report.allPass
            ? const Color(0xFF0F766E)
            : (fail > 0 ? const Color(0xFFB91C1C) : const Color(0xFFB45309)));
    final headline = report == null
        ? '正在自检…'
        : (report.allPass
            ? '11 项全部通过，未发现需要处理的问题。'
            : '通过 $pass 项 · 失败 $fail 项 · 无法判定 $unknown 项');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              headline,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '按 PRD §4.5 的 11 项清单逐条判定；无法判定＝查询失败或数据不足，不代表数据有问题。',
              style: TextStyle(
                fontSize: 12,
                color: context.ibd.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _checkCard(BuildContext context, int index, IntegrityCheck check) {
    final (color, icon) = switch (check.status) {
      IntegrityStatus.pass => (
          const Color(0xFF0F766E),
          Icons.check_circle_outline
        ),
      IntegrityStatus.fail => (const Color(0xFFB91C1C), Icons.error_outline),
      IntegrityStatus.unknown => (const Color(0xFFB45309), Icons.help_outline),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$index. ${check.title}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  check.statusLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              check.detail,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: context.ibd.textSecondary,
              ),
            ),
            if (check.hasFix) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _running ? null : () => _fix(check),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(_fixLabel(check.fix)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _fixLabel(IntegrityFix fix) => switch (fix) {
        IntegrityFix.none => '',
        IntegrityFix.upgradeDb => '打开一次本机库完成升级',
        IntegrityFix.ensureTables => '补建缺失的表',
        IntegrityFix.reviewQueue => '去待核对队列处理',
        IntegrityFix.processedPdf => '去已处理 PDF 清单补记',
        IntegrityFix.injection => '去注射排期核对',
        IntegrityFix.monitoring => '去用药监测核对',
        IntegrityFix.medications => '去当前用药核对',
        IntegrityFix.todos => '去待办中心',
        IntegrityFix.timeline => '去时间轴重建',
      };
}
