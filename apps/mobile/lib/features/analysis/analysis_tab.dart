import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/i18n/app_locale.dart';
import '../../core/ui/accessibility.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';
import '../records/adverse_event_page.dart';
import '../records/disease_page.dart';
import '../records/encounter_page.dart';
import '../records/immunization_page.dart';
import '../records/nutrition_page.dart';
import '../records/psych_page.dart';
import '../rules/warning_rules_page.dart';
import '../todo/todo_page.dart';
import 'clinical_pages.dart';
import 'export_page.dart';
import 'flare_page.dart';
import 'food_stool_page.dart';
import 'ai_rules_page.dart';
import 'drug_review_page.dart';
import 'geo_community_page.dart';
import 'my_doctors_page.dart';
import 'survey_page.dart';
import 'annual_report_page.dart';
import 'timeline_page.dart';
import 'trend_page.dart';

/// R14-17 简洁模式：分析页**隐藏**的次要入口（标题即页面文案，测试按文案断言）。
///
/// 保留的是「看趋势 / 看明细 / 看报告 / 看分析」四条主线上最高频的 9 项；
/// 其余 13 项仍可从设置页与各自入口到达，只是不在分析 Tab 平铺。
/// S6-9=A（2026-12-23 用户确认）：疾病事件/不良反应/营养状态/心理筛查/就诊摘要
/// 这 5 个记录入口在简洁模式下隐藏属于预期行为，不得改为强制展示。
const List<String> kAnalysisSimpleHiddenTitles = <String>[
  '食物与排便',
  '疫苗与筛查',
  '疾病事件',
  '不良反应',
  '营养状态',
  '心理筛查',
  '就诊摘要',
  '我的医生',
  '生活质量量表',
  '数据导出',
  '预警规则表',
  '药物评价',
  '同城病友 · 就诊指南',
];

/// R14-17 简洁模式**保留**的高频入口。
const List<String> kAnalysisSimpleKeptTitles = <String>[
  '指标趋势',
  '病程时间线',
  '检查与手术',
  '排便细表',
  '就诊记录',
  '年度报告',
  'AI / 规则分析',
  '发作预警',
  '待办中心',
];

/// D：分析 Tab。
///
/// U7（2026-11-13）：原来 14 张平铺卡片按「看趋势 → 看明细 → 拿去给医生看 →
/// 参考与评价」四个使用场景分组。分组不是装饰：用户打开分析 Tab 的目的通常是
/// 其中一种，平铺 14 项时每项平均只有一行可见，找入口反而比分组慢。
/// 「发作预警」并入 AI 分析组（都是"系统替你看"），
/// 「年度报告」并入就诊与报告组（都是"拿去给别人看"），
/// 「食物与排便」并入记录与明细组（与排便细表同一套数据）。
///
/// R14-17：简洁模式在此页隐藏次要入口（[kAnalysisSimpleHiddenTitles]），
/// 分组标题保留——四个组都至少剩一项，不会出现空卡片。
class AnalysisTab extends StatelessWidget {
  const AnalysisTab({super.key});

  @override
  Widget build(BuildContext context) {
    // 可空查找：既有测试直接 pump AnalysisTab()（无 Provider），
    // 此时按「非简洁 + 中文」渲染，保证开关关闭时行为不变。
    final simple = context.watch<AccessibilityPrefs?>()?.simpleMode ?? false;
    final locale = context.watch<AppLocale?>();
    String t(String key) => locale?.t(key) ?? AppLocale.zh(key);
    return Scaffold(
      backgroundColor: context.ibd.bg,
      appBar: AppBar(title: Text(t('analysisTitle'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          IbdSectionHeader(t('secTrend')),
          IbdCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.only(bottom: 18),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Column(
                children: [
                  _NavRow(
                    icon: Icons.show_chart_rounded,
                    title: '指标趋势',
                    subtitle: 'CRP / 钙卫蛋白等本机检验序列',
                    color: const Color(0xFF0D9488),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TrendPage(embedded: false),
                      ),
                    ),
                  ),
                  const _RowDivider(),
                  _NavRow(
                    icon: Icons.timeline_rounded,
                    title: '病程时间线',
                    subtitle: '检验 · 用药 · 注射 · 检查 · 手术',
                    color: const Color(0xFF6366F1),
                    last: true,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TimelinePage(embedded: false),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          IbdSectionHeader(t('secRecords')),
          IbdCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.only(bottom: 18),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Column(
                children: [
                  _NavRow(
                    icon: Icons.monitor_heart_rounded,
                    title: '检查与手术',
                    subtitle: '超声 / 内镜 / 手术记录',
                    color: const Color(0xFF8B5CF6),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ExamPage()),
                    ),
                  ),
                  const _RowDivider(),
                  _NavRow(
                    icon: Icons.wc_rounded,
                    title: '排便细表',
                    subtitle: 'Bristol · 紧迫感 · 便血',
                    color: const Color(0xFFF59E0B),
                    // 简洁模式下「食物与排便」被隐藏，本行成为组内最后一行。
                    last: simple,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const BathroomPage()),
                    ),
                  ),
                  if (!simple) ...[
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.restaurant_menu_rounded,
                      title: '食物与排便',
                      subtitle: '食物标签日志 · 腹泻/便血关联观察（G6）',
                      color: const Color(0xFFEA580C),
                      last: true,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const FoodStoolPage(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IbdSectionHeader(t('secVisits')),
          IbdCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.only(bottom: 18),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Column(
                children: [
                  // 简洁模式：本组只留「就诊记录 + 年度报告」。
                  if (!simple) ...[
                    _NavRow(
                      icon: Icons.vaccines_outlined,
                      title: '疫苗与筛查',
                      subtitle: '疫苗 / 感染筛查 · 只记录已发生的项目',
                      color: const Color(0xFF0E7490),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ImmunizationPage(),
                        ),
                      ),
                    ),
                    const _RowDivider(),
                  ],
                  _NavRow(
                    icon: Icons.event_note_rounded,
                    title: '就诊记录',
                    subtitle: '门诊 / 住院 / 急诊 · 只记事实',
                    color: const Color(0xFF0F766E),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const EncounterPage()),
                    ),
                  ),
                  if (!simple) ...[
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.report_gmailerrorred_rounded,
                      title: '疾病事件',
                      subtitle: '确诊 / 复发 / 并发症 · 进时间轴',
                      color: const Color(0xFFDC2626),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const DiseaseEventPage(),
                        ),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.healing_rounded,
                      title: '不良反应',
                      subtitle: '药物相关反应 · 程度 + 日期 · 进时间轴',
                      color: const Color(0xFFB45309),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdverseEventPage(),
                        ),
                      ),
                    ),
                    _NavRow(
                      icon: Icons.monitor_weight_outlined,
                      title: '营养状态',
                      subtitle: '体重 / 身高 / BMI 派生 · 特殊饮食起止',
                      color: const Color(0xFF84CC16),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const NutritionPage()),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.psychology_alt_outlined,
                      title: '心理筛查',
                      subtitle: 'PHQ-2 / GAD-2 · 月度提醒可关闭',
                      color: const Color(0xFF0EA5E9),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const PsychPage()),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.summarize_rounded,
                      title: '就诊摘要',
                      subtitle: '一键生成门诊汇报文本',
                      color: const Color(0xFF14B8A6),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const VisitSummaryPage(),
                        ),
                      ),
                    ),
                  ],
                  const _RowDivider(),
                  _NavRow(
                    icon: Icons.calendar_month_rounded,
                    title: '年度报告',
                    subtitle: '一年检验 / 用药 / 症状汇总 · 可分享',
                    color: const Color(0xFF10B981),
                    // 简洁模式下本组最后一行。
                    last: simple,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AnnualReportPage(),
                      ),
                    ),
                  ),
                  if (!simple) ...[
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.medical_services_rounded,
                      title: '我的医生',
                      subtitle: '扫码授权 · 可收回可过期（T6.2）',
                      color: const Color(0xFFB45309),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const MyDoctorsPage()),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.psychology_alt_rounded,
                      title: '生活质量量表',
                      subtitle: 'PHQ-9 / 简版 IBDQ / SF-36 / MiniQoL',
                      color: const Color(0xFF0EA5E9),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const SurveyPage()),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.download_rounded,
                      title: '数据导出',
                      subtitle: '检验 / 用药 / 症状 / 量表 CSV · 本机分享',
                      color: const Color(0xFF64748B),
                      last: true,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ExportPage()),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IbdSectionHeader(t('secAnalysis')),
          IbdCard(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Column(
                children: [
                  _NavRow(
                    icon: Icons.auto_awesome_rounded,
                    title: 'AI / 规则分析',
                    subtitle: '趋势方向 · 异常提示 · 用药前后对比（D4）',
                    color: const Color(0xFF7C3AED),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AiRulesPage()),
                    ),
                  ),
                  const _RowDivider(),
                  _NavRow(
                    icon: Icons.warning_amber_rounded,
                    title: '发作预警',
                    subtitle: '便血 / 剧痛 / 连续恶化 · 三级评估',
                    color: const Color(0xFFEF4444),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const FlarePage()),
                    ),
                  ),
                  const _RowDivider(),
                  _NavRow(
                    icon: Icons.checklist_rtl_rounded,
                    title: '待办中心',
                    subtitle: '规则命中 → 待办 · 可完成留痕 · 按事件去重',
                    color: const Color(0xFF1D4ED8),
                    // 简洁模式下本组最后一行：待办是「下一步做什么」，保留。
                    last: simple,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const TodoPage()),
                    ),
                  ),
                  if (!simple) ...[
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.rule_rounded,
                      title: '预警规则表',
                      subtitle: '10 类规则口径 · 本机命中 · 只提示不判断',
                      color: const Color(0xFFB45309),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const WarningRulesPage()),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.rate_review_rounded,
                      title: '药物评价',
                      subtitle: '疗效 / 副作用主观评价 · 匿名不含病历（D2）',
                      color: const Color(0xFF0369A1),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const DrugReviewPage()),
                      ),
                    ),
                    const _RowDivider(),
                    _NavRow(
                      icon: Icons.location_city_rounded,
                      title: '同城病友 · 就诊指南',
                      subtitle: '昵称 + 城市匿名 · 专科医院参考（D3）',
                      color: const Color(0xFF0F766E),
                      last: true,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const GeoCommunityPage(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 组内分隔线：用 divider 色，左右各留 14 与图标列对齐。
class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 62),
      child: Divider(height: 1, thickness: 1, color: context.ibd.divider),
    );
  }
}

/// 组内一行入口。用 InkWell 而非 Card+ListTile：
/// 外层 IbdCard 已经提供了卡片描边与圆角，再套 Card 会出现双层阴影。
class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
    this.last = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, 12, 10, last ? 12 : 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: context.ibd.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
