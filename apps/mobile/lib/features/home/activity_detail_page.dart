import 'package:flutter/material.dart';

import '../../core/activity/activity_service.dart';
import '../../core/exam/activity_score.dart';
import '../../core/db/repositories.dart';
import '../../core/injection/injection_schedule.dart';
import '../../core/lab/lab_value.dart';
import '../../core/ui/disclaimer.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';
import '../injection/injection_page.dart';
import '../medication/medication_page.dart';

/// G1 疾病活动度详情页（PRD §2.6.1）：
/// 炎症三联状态灯 · 超声综合评估（Limberg/肠壁厚度分层/IBUS-SAS）· SES-CD 趋势 ·
/// 当前用药卡 · 注射倒计时。
///
/// V13-13：Limberg 不再作为独立炎症指标出趋势结论，改为与肠壁厚度/分层、
/// IBUS-SAS 并列的「超声综合评估」分组；三者只记录原文，不判断好转/加重。
class ActivityDetailPage extends StatefulWidget {
  const ActivityDetailPage({
    super.key,
    this.labRepo,
    this.medRepo,
    this.injRepo,
    this.examRepo,
  });

  /// 测试可注入仓库。
  final LabRepository? labRepo;
  final MedicationRepository? medRepo;
  final InjectionRepository? injRepo;
  final ExamRepository? examRepo;

  @override
  State<ActivityDetailPage> createState() => _ActivityDetailPageState();
}

class _ActivityDetailPageState extends State<ActivityDetailPage> {
  late final _labs = widget.labRepo ?? LabRepository();
  late final _meds = widget.medRepo ?? MedicationRepository();
  late final _inj = widget.injRepo ?? InjectionRepository();
  late final _exams = widget.examRepo ?? ExamRepository();

  List<Map<String, dynamic>> _labRows = [];
  List<Map<String, dynamic>> _medsNow = [];
  List<Map<String, dynamic>> _pendingInj = [];
  List<Map<String, dynamic>> _examsAll = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final labs = await _labs.listAll();
      final meds = await _meds.listCurrent();
      final inj = await _inj.listPending(withinDays: 60);
      final exams = await _exams.listAll();
      if (!mounted) return;
      setState(() {
        _labRows = labs;
        _medsNow = meds;
        _pendingInj = inj;
        _examsAll = exams;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  ({String label, String? value, String? date, String light}) _trio(
    String nameNorm,
    String label,
  ) {
    final item = latestLabItem(_labRows, nameNorm);
    if (item == null) {
      return (label: label, value: null, date: null, light: 'gray');
    }
    // 找到 item 所在 lab 的日期
    String? date;
    for (final lab in _labRows) {
      final items = lab['items'];
      if (items is List &&
          items.any((e) =>
              e is Map && '${e['nameNorm'] ?? e['name_norm']}' == nameNorm)) {
        date = '${lab['date']}';
        break;
      }
    }
    return (
      label: label,
      // V13-10：原文原样展示（`>1800` / `阴性`）。
      value:
          '${labValueDisplay(item)}${item['unit'] == null ? '' : ' ${item['unit']}'}',
      date: date,
      light: inflammationLight(item['flag'] as String?),
    );
  }

  List<({String date, String value})> _limbergSeries() {
    final out = <({String date, String value})>[];
    for (final e in _examsAll) {
      // V13-12：优先读三拆列；旧数据回落到原文关键词识别。
      final s = ActivityScore.ofRow(e);
      final v = s != null && s.type == ExamScoreType.limberg
          ? (s.raw ?? (s.value == null ? null : '${s.value}'))
          : extractLimberg(e['score'] as String?, e['findings'] as String?);
      if (v != null && v.isNotEmpty) {
        // 卡片标题已写明 Limberg，值直接展示原文（score_raw 原样），不再加前缀。
        out.add((date: '${e['date']}', value: v));
      }
    }
    return out;
  }

  List<({String date, String value})> _sesSeries() {
    final out = <({String date, String value})>[];
    for (final e in _examsAll) {
      final s = ActivityScore.ofRow(e);
      if (s == null || s.type != ExamScoreType.sesCd) continue;
      // 分段（0–2/3–6/7–15/≥16）随值展示；无值显示「分段缺失」。
      final v = s.value == null
          ? (s.raw ?? '')
          : (s.value! == s.value!.roundToDouble()
              ? s.value!.toStringAsFixed(0)
              : '${s.value}');
      out.add((date: '${e['date']}', value: '$v · ${s.bandLabel}'));
    }
    return out;
  }

  /// V13-13：IBUS-SAS 记录（原文优先，其次数值）。
  List<({String date, String value})> _ibusSeries() {
    final out = <({String date, String value})>[];
    for (final e in _examsAll) {
      final s = ActivityScore.ofRow(e);
      if (s == null || s.type != ExamScoreType.ibusSas) continue;
      final v = s.raw ?? (s.value == null ? '' : '${s.value}');
      if (v.isEmpty) continue;
      out.add((date: '${e['date']}', value: v));
    }
    return out;
  }

  /// 超声综合评估分组内的一个小节：标题 + 最近若干条记录（或空态提示）。
  Widget _usSection(
    String label,
    String emptyHint,
    List<({String date, String value})> rows,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: context.ibd.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        if (rows.isEmpty)
          Text(
            emptyHint,
            style: TextStyle(
              fontSize: 12,
              color: context.ibd.textSecondary,
              height: 1.4,
            ),
          )
        else
          for (final r in rows.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Text(
                    r.date,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  Expanded(
                    child: Text(
                      r.value,
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: context.ibd.brandInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        if (rows.length > 6)
          Text(
            '仅显示最近 6 条 · 共 ${rows.length} 条',
            style: TextStyle(
              fontSize: 11,
              color: context.ibd.textSecondary,
            ),
          ),
      ],
    );
  }

  /// V13-13：超声综合评估 = Limberg 血流分级 + 肠壁厚度/分层 + IBUS-SAS。
  /// 三项并列，不单独对 Limberg 出「好转/加重」结论。
  Widget _ultrasoundSummary() {
    final limberg = _limbergSeries();
    final ibus = _ibusSeries();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _usSection(
          'Limberg 血流分级（0–3 / I–IV）',
          '未记录 Limberg 分级',
          limberg,
        ),
        const SizedBox(height: 12),
        _usSection(
          'IBUS-SAS（原文 / 数值）',
          '未记录 IBUS-SAS',
          ibus,
        ),
        const SizedBox(height: 4),
        Text(
          '肠壁厚度与分层未结构化，见检查「所见」原文；本页只并列记录，不代表整体活动度。',
          style: TextStyle(
            fontSize: 11,
            color: context.ibd.textSecondary,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  int? get _daysToNext {
    if (_pendingInj.isEmpty) return null;
    // V13-20：下次注射以医嘱/预约为准（预约优先），未设预约才回退计划日期。
    return daysUntilInjection(resolveNextInjection(_pendingInj)?.date);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: const Text('疾病活动度')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  _Card(
                    title: '炎症三联状态灯',
                    subtitle: '最近一次检验 · 按参考范围',
                    child: Row(
                      children: [
                        for (final t in [
                          _trio('超敏C反应蛋白', 'CRP'),
                          _trio('血沉', 'ESR'),
                          _trio('粪便钙卫蛋白', '钙卫'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 10),
                              // U6：与首页三灯同一个组件。原来这里只有圆点颜色，
                              // 没有「偏高/正常/未测」文字——色盲下信息全丢（WCAG 1.4.1）
                              child: IbdMetric.status(
                                label: t.label,
                                value: t.value ?? '—',
                                state: inflammationStateText(t.light),
                                caption: t.date ?? '暂无数据',
                                tone: IbdMetricTone.ofLight(t.light),
                                dotSize: 18,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _Card(
                    title: '下次注射倒计时',
                    trailing: TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const InjectionPage(),
                        ),
                      ),
                      child: const Text('排期'),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _daysToNext == null
                                    ? '无待打针'
                                    : _daysToNext! < 0
                                        ? '已逾期 ${-_daysToNext!} 天'
                                        : _daysToNext == 0
                                            ? '今天该打'
                                            : '还有 ${_daysToNext!} 天',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: _daysToNext == null
                                      ? context.ibd.textSecondary
                                      : (_daysToNext! <= 3
                                          ? context.ibd.warning
                                          : context.ibd.brandInk),
                                ),
                              ),
                            ),
                            if (_pendingInj.isNotEmpty)
                              Text(
                                '${_pendingInj.first['drug'] ?? ''}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.ibd.textSecondary,
                                ),
                              ),
                          ],
                        ),
                        if (_pendingInj.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final row in _pendingInj.take(3))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '· ${row['planned_date'] ?? ''} '
                                '${row['drug'] ?? ''} ${row['dose'] ?? ''}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: context.ibd.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _Card(
                    title: '超声综合评估',
                    subtitle:
                        'Limberg 血流分级 · 肠壁厚度/分层 · IBUS-SAS（并列记录，不单独判断好转/加重）',
                    child: _ultrasoundSummary(),
                  ),
                  const SizedBox(height: 14),
                  _ScoreTrendCard(
                    title: 'SES-CD 评分趋势（内镜）',
                    subtitle: '总分 0–56 · 分段 0–2/3–6/7–15/≥16 仅作文献分类展示，不作诊断结论',
                    emptyHint: '暂无 SES-CD 记录（在检查的评分类型选 SES-CD 并填 0–56 总分）',
                    rows: _sesSeries(),
                  ),
                  const SizedBox(height: 14),
                  _Card(
                    title: '当前用药方案',
                    trailing: TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const MedicationPage()),
                      ),
                      child: const Text('管理'),
                    ),
                    child: _medsNow.isEmpty
                        ? Text(
                            '暂无在用药物',
                            style: TextStyle(color: context.ibd.textSecondary),
                          )
                        : Column(
                            children: [
                              for (final m in _medsNow)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${(m['drugName'] ?? m['drug_name']) ?? ''} '
                                          '${m['dosage'] ?? ''}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${m['frequency'] ?? ''} · ${m['status'] ?? ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: context.ibd.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.ibd.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 11,
                          color: context.ibd.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _ScoreTrendCard extends StatelessWidget {
  const _ScoreTrendCard({
    required this.title,
    required this.emptyHint,
    required this.rows,
    this.subtitle,
  });

  final String title;
  final String emptyHint;
  final String? subtitle;
  final List<({String date, String value})> rows;

  @override
  Widget build(BuildContext context) {
    return _Card(
      title: title,
      subtitle: subtitle,
      child: rows.isEmpty
          ? Text(
              emptyHint,
              style: TextStyle(
                fontSize: 12.5,
                color: context.ibd.textSecondary,
                height: 1.4,
              ),
            )
          : Column(
              children: [
                for (final r in rows.take(8))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Text(
                          r.date,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.ibd.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        // V13-12：值文案变长（含分段），必须可收缩，否则窄屏溢出。
                        Expanded(
                          child: Text(
                            r.value,
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: context.ibd.brandInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (rows.length > 8)
                  Text(
                    '仅显示最近 8 条 · 共 ${rows.length} 条',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                // T7：非诊断/非治疗声明
                const DisclaimerFooter(),
              ],
            ),
    );
  }
}
