import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/activity/activity_service.dart';
import '../../core/db/repositories.dart';
import '../../core/engagement/streak.dart';
import '../../core/engagement/weekly_review.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/identity/local_identity.dart';
import '../../core/injection/injection_schedule.dart';
import '../../core/notify/recheck.dart';
import '../../core/notify/reminder_prefs.dart';
import '../../core/ui/accessibility.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';
import '../analysis/trend_page.dart';
import '../lab/lab_entry_page.dart';
import '../lab/lab_records_page.dart';
import '../medication/medication_page.dart';
import '../recipe/recipe_page.dart';
import '../shell_page.dart';
import '../symptom/quick_checkin_page.dart';
import '../symptom/symptom_backfill_page.dart';
import 'activity_detail_page.dart';
import 'weekly_review_card.dart';

/// R14-17 壳层文案查表：可空 Provider 查找，无 Provider 时回落中文
/// （既有测试只提供 AccessibilityPrefs，不提供 AppLocale）。
String _t(BuildContext context, String key) =>
    context.watch<AppLocale?>()?.t(key) ?? AppLocale.zh(key);

/// 首页 Tab：仪表盘 + 快捷入口（不负责底部导航壳）
class DashboardTab extends StatefulWidget {
  const DashboardTab({
    super.key,
    required this.onOpen,
    this.injRepo,
    this.labRepo,
    this.medRepo,
    this.symptomRepo,
    this.followups,
  });

  /// 跳转到 Shell 底部 Tab，索引见 [ShellTabs]。
  final void Function(int index) onOpen;

  /// 测试可注入仓库；生产默认本机 LocalDb。
  final InjectionRepository? injRepo;
  final LabRepository? labRepo;
  final MedicationRepository? medRepo;
  final SymptomRepository? symptomRepo;

  /// R14-09：复查提醒列表读取器；默认读本机提醒配置（SharedPreferences）。
  final Future<List<Map<String, dynamic>>> Function()? followups;

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  late final _inj = widget.injRepo ?? InjectionRepository();
  late final _labs = widget.labRepo ?? LabRepository();
  late final _meds = widget.medRepo ?? MedicationRepository();
  late final _symptoms = widget.symptomRepo ?? SymptomRepository();

  /// R14-09：复查提醒读取（测试注入，默认读本机配置）。
  late final Future<List<Map<String, dynamic>>> Function() _followups =
      widget.followups ?? ReminderPrefs.loadFollowups;
  List<Map<String, dynamic>> _dueInj = [];
  int _labCount = 0;
  int _medCount = 0;
  bool _symptomToday = false;

  // G1 疾病活动度卡
  List<Map<String, dynamic>> _labRows = [];
  List<Map<String, dynamic>> _medsNow = [];
  String _countdownLabel = '—';
  bool _countdownWarn = false;

  /// R14-09：复查倒计时（空串 = 没有复查提醒，不显示该行）。
  String _recheckLabel = '';
  bool _recheckWarn = false;

  // G1：本机连续记录 + 每周回顾（全部来自 symptom_diaries，不联网）
  CheckinStreak _streak = const CheckinStreak.none();
  bool _streakEnabled = true;
  WeeklyReview? _review;

  /// 本机数据读取失败提示。非空时首页必须显式告知，
  /// 不得把读取失败静默渲染成"0 条记录 / 无待打针"（U1）。
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    try {
      // 快捷入口「注射 N」保持原 7 天窗口；活动度倒计时单独查 60 天。
      final dueSoon = await _inj.listPending(withinDays: 7);
      final dueWide = await _inj.listPending(withinDays: 60);
      final labs = await _labs.listAll();
      final meds = await _meds.listCurrent();
      final symptoms = await _symptoms.listAll();
      final today = DateTime.now().toIso8601String().substring(0, 10);

      // V13-20：预约优先；未设预约才回退计划日期。
      final next = resolveNextInjection(dueWide);
      final days = next == null ? null : daysUntilInjection(next.date);
      final countdown = days == null
          ? '无待打针'
          : days < 0
              ? '逾期 ${-days} 天'
              : days == 0
                  ? '今天该打'
                  : '$days 天';

      // R14-09：复查倒计时读配置失败不影响其余统计（安静降级）。
      var recheckLabel = '';
      var recheckWarn = false;
      try {
        final followups = await _followups();
        recheckLabel = recheckHeadline(followups);
        final next = nearestRecheck(followups);
        final days = next == null ? null : recheckDays('${next['date']}');
        recheckWarn = days != null && days <= 3;
      } catch (_) {
        recheckLabel = '';
      }

      final now = DateTime.now();
      final streak = computeStreak(
        symptoms.map((s) => '${s['date'] ?? ''}'),
        today: now,
      );
      var streakEnabled = true;
      try {
        streakEnabled = await EngagementPrefs.loadStreakEnabled();
      } catch (_) {
        streakEnabled = true;
      }
      final review = buildWeeklyReview(
        symptomRows: symptoms,
        now: now,
        nextInjectionLabel: next == null ? null : countdown,
        nextRecheckLabel: recheckLabel.isEmpty ? null : recheckLabel,
      );

      if (!mounted) return;
      setState(() {
        _dueInj = dueSoon;
        _recheckLabel = recheckLabel;
        _recheckWarn = recheckWarn;
        _labCount = labs.length;
        _medCount = meds.length;
        _symptomToday = symptoms.any((s) => '${s['date']}' == today);
        _labRows = labs;
        _medsNow = meds;
        _countdownLabel = countdown;
        _countdownWarn = days != null && days <= 3;
        _streak = streak;
        _streakEnabled = streakEnabled;
        _review = review;
        _loadError = null;
      });
    } catch (_) {
      // 读取失败必须可见：静默保持 0 会让患者误判为"没有异常/没有待办"
      if (!mounted) return;
      setState(() => _loadError = '本机数据读取失败，以下数字可能不是最新');
    }
  }

  /// R14-17：问候语走壳层文案表；无 Provider 时回落中文。
  String _greeting(BuildContext context) {
    final h = DateTime.now().hour;
    if (h < 11) return _t(context, 'greetingMorning');
    if (h < 18) return _t(context, 'greetingAfternoon');
    return _t(context, 'greetingEvening');
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _loadStats();
  }

  /// G1 MVP-1：从今日卡主 CTA 进入极简打卡；保存后立即重算今日状态。
  Future<void> _openQuickCheckin() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => QuickCheckinPage(repo: widget.symptomRepo),
      ),
    );
    if (saved == true && mounted) await _loadStats();
  }

  /// G1 MVP-3：回顾卡的补录入口；补录写入后连续天数/回顾自然更新。
  Future<void> _openBackfill() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SymptomBackfillPage(repo: widget.symptomRepo),
      ),
    );
    if (saved == true && mounted) await _loadStats();
  }

  Future<void> _toggleStreak(bool enabled) async {
    await EngagementPrefs.saveStreakEnabled(enabled);
    if (mounted) setState(() => _streakEnabled = enabled);
  }

  ({String label, String state, IbdMetricTone tone}) _trioSpot(
    String nameNorm,
    String label,
  ) {
    final item = latestLabItem(_labRows, nameNorm);
    // 按检验项判灯：参考范围内的正常值 flag 为 null，但仍是「正常」而非未测。
    final light = inflammationLightOfItem(item);
    // 状态词与档位都由领域层的灯态推导，页面不再各自映射颜色
    return (
      label: label,
      state: inflammationStateText(light),
      tone: IbdMetricTone.ofLight(light),
    );
  }

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<LocalIdentity>();
    final simple = context.watch<AccessibilityPrefs>().simpleMode;
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _loadStats,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _Header(
              greeting: _greeting(context),
              onSettings: () => widget.onOpen(ShellTabs.me),
            ),
            if (!simple) _PrivacyBanner(syncOn: identity.syncOptIn),
            if (_loadError != null)
              _LoadErrorBanner(message: _loadError!, onRetry: _loadStats),
            _TodayCard(
              symptomDone: _symptomToday,
              dueInjections: _dueInj.length,
              onQuick: _openQuickCheckin,
              onSymptom: () => widget.onOpen(ShellTabs.checkIn),
              onInjection: () => widget.onOpen(ShellTabs.injection),
              nextInjection: _countdownLabel == '无待打针' ? null : _countdownLabel,
              nextRecheck: _recheckLabel.isEmpty ? null : _recheckLabel,
              streak: _streak,
              streakEnabled: _streakEnabled,
              onToggleStreak: _toggleStreak,
            ),
            // G1：疾病活动度卡（PRD §2.6.1）
            _ActivityCard(
              lights: [
                _trioSpot('超敏C反应蛋白', 'CRP'),
                _trioSpot('血沉', 'ESR'),
                _trioSpot('粪便钙卫蛋白', '钙卫'),
              ],
              countdown: _countdownLabel,
              countdownWarn: _countdownWarn,
              recheck: _recheckLabel,
              recheckWarn: _recheckWarn,
              medSummary: _medsNow.isEmpty
                  ? ''
                  : _medsNow.length <= 2
                      ? _medsNow
                          .map(
                            (m) =>
                                '${(m['drugName'] ?? m['drug_name']) ?? ''} ${m['dosage'] ?? ''}',
                          )
                          .join(' · ')
                      : '${_medsNow[0]['drugName'] ?? _medsNow[0]['drug_name'] ?? ''} · '
                          '${_medsNow[1]['drugName'] ?? _medsNow[1]['drug_name'] ?? ''} 等 ${_medsNow.length} 项',
              onTap: () => _push(const ActivityDetailPage()),
            ),
            // G1 MVP-3：每周回顾卡（事实、空态；漏记给补录出口，不评判）
            if (_review != null)
              WeeklyReviewCard(review: _review!, onBackfill: _openBackfill),
            // 简洁模式：只留「今日待办 + 疾病活动度」两块，检验双卡在下方单独渲染。
            // 原实现只藏了一条隐私横幅，等于没生效——用户开了简洁模式，
            // 首屏还是一模一样（U8 真机走查发现）。
            if (!simple) ...[
              const IbdSectionHeader('快捷入口'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                // 原为 GridView + childAspectRatio: 1.15：高度被宽度锁死，
                // 每张卡约 156dp，图标与文字被 spaceBetween 拉开，第二行还会被
                // 视口切成半截；大字体模式下文字更会溢出。
                // 改为按内容定高 + IntrinsicHeight 对齐同一行两张卡的高度。
                child: Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _ModuleCard(
                              icon: Icons.biotech_rounded,
                              title: '录入检验',
                              subtitle: '套餐手填 · 报告解析入库',
                              color: const Color(0xFF0D9488),
                              onTap: () => _push(const LabEntryPage()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _ModuleCard(
                              icon: Icons.show_chart_rounded,
                              title: '指标趋势',
                              subtitle: 'CRP / 钙卫蛋白等',
                              color: const Color(0xFF6366F1),
                              onTap: () =>
                                  _push(const TrendPage(embedded: false)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _ModuleCard(
                              icon: Icons.medication_liquid_rounded,
                              title: '用药管理',
                              subtitle: '$_medCount 项在用/暂停',
                              color: const Color(0xFFF59E0B),
                              onTap: () => _push(const MedicationPage()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _ModuleCard(
                              icon: Icons.vaccines_rounded,
                              title: '注射排期',
                              subtitle: _dueInj.isEmpty
                                  ? '本地提醒'
                                  : '${_dueInj.length} 针待处理',
                              color: const Color(0xFF8B5CF6),
                              onTap: () => widget.onOpen(ShellTabs.injection),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    // M-27 食谱字典：C-05 已确认不新增底部 Tab，走首页快捷入口。
                    // 离线只读，不产生任何用户数据，因此不进「本机数据」区。
                    _ModuleCard(
                      icon: Icons.menu_book_rounded,
                      title: '食谱字典',
                      // 评审 S3：不写死条数——内容包升级后条数会变，
                      // 写死会让文案失真。
                      subtitle: '离线食谱 · 按标签查',
                      color: const Color(0xFF0EA5E9),
                      onTap: () => _push(const RecipePage()),
                    ),
                  ],
                ),
              ),
              const IbdSectionHeader('本机数据'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      // W0：检验记录可点进列表（IbdCard 统一提供水波纹与语义合并）
                      child: IbdCard(
                        radius: 18,
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const LabRecordsPage(),
                            ),
                          );
                          _loadStats();
                        },
                        child: IbdMetric.stat(
                          label: '检验记录',
                          value: '$_labCount',
                          icon: Icons.biotech_rounded,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: IbdCard(
                        radius: 18,
                        child: IbdMetric.stat(
                          label: '应用标识',
                          value: identity.uuid.substring(0, 8),
                          icon: Icons.fingerprint_rounded,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // B1/P0-1：简洁模式下检验仍必须可达。检验是活动度三联灯
            // （:199-201）的唯一数据来源，藏掉录入与查看会造成
            // 「卡片能看、数据改不了」的功能闭环断裂。
            // 两页互不相通（lab_entry_page.dart 无 LabRecordsPage 引用，
            // lab_records_page.dart:9-14 无新增按钮），所以必须给双卡。
            if (simple) ...[
              IbdSectionHeader(_t(context, 'dashboard.simpleLabSection')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _ModuleCard(
                          icon: Icons.biotech_rounded,
                          title: _t(context, 'dashboard.simpleLabEntry'),
                          subtitle: '套餐手填 · 报告解析入库',
                          color: const Color(0xFF0D9488),
                          onTap: () => _push(const LabEntryPage()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ModuleCard(
                          icon: Icons.fact_check_outlined,
                          title: _t(context, 'dashboard.simpleLabRecords'),
                          subtitle: _t(context, 'dashboard.simpleLabCount')
                              .replaceAll('{n}', '$_labCount'),
                          color: const Color(0xFF6366F1),
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const LabRecordsPage(),
                              ),
                            );
                            _loadStats();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            // 简洁模式下只剩三块，下方大片空白容易被误认为「页面坏了」。
            // 给一句说明 + 出口，比留白更让人安心。
            if (simple)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Text(
                  _t(context, 'simpleModeOnNote'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.greeting,
    required this.onSettings,
  });

  final String greeting;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  greeting,
                  style: TextStyle(
                    fontSize: 14,
                    color: context.ibd.textSecondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'IBDers',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    color: context.ibd.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            onPressed: onSettings,
            tooltip: '我的与设置',
            icon: const Icon(Icons.settings_rounded),
            style: IconButton.styleFrom(
              backgroundColor: context.ibd.brandSoft,
              foregroundColor: context.ibd.brandInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyBanner extends StatelessWidget {
  const _PrivacyBanner({required this.syncOn});
  final bool syncOn;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.ibd.brandSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            syncOn ? Icons.cloud_done_rounded : Icons.shield_moon_rounded,
            color: context.ibd.brandInk,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              syncOn ? '已开启云同步（密文备份）' : '数据仅存本机，未授权不上传',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.ibd.brandInk,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 本机数据读取失败条：明确告知 + 一键重试（替代原先的静默吞错）。
class _LoadErrorBanner extends StatelessWidget {
  const _LoadErrorBanner({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: context.ibd.dangerSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.ibd.danger.withValues(alpha: 0.24)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded,
              color: context.ibd.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: context.ibd.danger,
              ),
            ),
          ),
          TextButton(
            onPressed: () => onRetry(),
            style: TextButton.styleFrom(
              foregroundColor: context.ibd.danger,
              minimumSize: const Size(56, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(_t(context, 'retry'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.symptomDone,
    required this.dueInjections,
    required this.onQuick,
    required this.onSymptom,
    required this.onInjection,
    required this.nextInjection,
    required this.nextRecheck,
    required this.streak,
    required this.streakEnabled,
    required this.onToggleStreak,
  });

  final bool symptomDone;
  final int dueInjections;
  final VoidCallback onQuick;
  final VoidCallback onSymptom;
  final VoidCallback onInjection;
  final String? nextInjection;
  final String? nextRecheck;
  final CheckinStreak streak;
  final bool streakEnabled;
  final ValueChanged<bool> onToggleStreak;

  @override
  Widget build(BuildContext context) {
    // 主按钮在明暗下取不同的"底/字"组合：
    // 浅色 = 白底 + 深青字（5.47:1）；暗色 = 亮青底 + 深底字（≈11:1）。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filledBg = isDark ? context.ibd.brandInk : Colors.white;
    final filledFg = isDark ? context.ibd.bg : context.ibd.brandInk;
    final injectionLabel = dueInjections > 0 ? '注射 $dueInjections 针' : '注射排期';
    return Container(
      key: const ValueKey('g1_today_card'),
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        // 深一档的渐变：白字在 #0D9488/#14B8A6 上仅 3.74/2.46:1，AA 不达标
        gradient: const LinearGradient(
          colors: [Color(0xFF0F766E), Color(0xFF115E59)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _t(context, 'todayCard'),
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (symptomDone) ...[
            const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Colors.white, size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '今日已完成',
                    key: ValueKey('g1_today_done'),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('下次注射 · ${nextInjection ?? '暂无计划'}',
                key: const ValueKey('g1_today_next_injection'),
                style: const TextStyle(
                    color: Colors.white, fontSize: 13.5, height: 1.4)),
            const SizedBox(height: 3),
            Text('下次复查 · ${nextRecheck ?? '暂无安排'}',
                key: const ValueKey('g1_today_next_recheck'),
                style: const TextStyle(
                    color: Colors.white, fontSize: 13.5, height: 1.4)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TodayAction(
                  key: const ValueKey('g1_today_adjust'),
                  label: '调整今日记录',
                  icon: Icons.edit_rounded,
                  onTap: onQuick,
                ),
                _TodayAction(
                  key: const ValueKey('g1_today_detail_cta'),
                  label: '详细记录',
                  icon: Icons.edit_note_rounded,
                  onTap: onSymptom,
                ),
                _TodayAction(
                  key: const ValueKey('g1_today_injection'),
                  label: injectionLabel,
                  icon: Icons.vaccines_rounded,
                  onTap: onInjection,
                ),
              ],
            ),
          ] else ...[
            const Text(
              '今天还没有记录',
              key: ValueKey('g1_today_pending'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.w800,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            const Text('只需 5 项核心记录，约 30 秒；其余项目可稍后补充。',
                style:
                    TextStyle(color: Colors.white, fontSize: 13, height: 1.4)),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: Material(
                color: filledBg,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  key: const ValueKey('g1_today_primary_cta'),
                  onTap: onQuick,
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        vertical: 14, horizontal: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.bolt_rounded, size: 20, color: filledFg),
                        const SizedBox(width: 6),
                        Text('极简打卡',
                            style: TextStyle(
                                color: filledFg,
                                fontWeight: FontWeight.w800,
                                fontSize: 16)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _TodayAction(
                  key: const ValueKey('g1_today_detail_cta'),
                  label: '详细记录',
                  icon: Icons.edit_note_rounded,
                  onTap: onSymptom,
                ),
                _TodayAction(
                  key: const ValueKey('g1_today_injection'),
                  label: injectionLabel,
                  icon: Icons.vaccines_rounded,
                  onTap: onInjection,
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.18)),
          const SizedBox(height: 6),
          if (streakEnabled)
            Row(
              children: [
                const Icon(Icons.calendar_today_rounded,
                    size: 15, color: Colors.white70),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    streakSummary(streak),
                    key: const ValueKey('g1_streak_text'),
                    style: const TextStyle(
                        color: Colors.white, fontSize: 12.5, height: 1.35),
                  ),
                ),
                IconButton(
                  key: const ValueKey('g1_streak_hide'),
                  tooltip: '关闭连续记录展示',
                  onPressed: () => onToggleStreak(false),
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: Colors.white70,
                  icon: const Icon(Icons.visibility_off_outlined),
                ),
              ],
            )
          else
            Row(
              children: [
                const Expanded(
                  child: Text('连续记录已关闭（记录照常保存）',
                      key: ValueKey('g1_streak_off_text'),
                      style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                ),
                TextButton(
                  key: const ValueKey('g1_streak_show'),
                  onPressed: () => onToggleStreak(true),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  child: const Text('开启'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TodayAction extends StatelessWidget {
  const _TodayAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 次按钮用"压暗"而非"提亮"：白色半透明叠在深绿上会拉低白字对比度
    return Material(
      color: Colors.black.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: Colors.white),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// G1 首页疾病活动度卡：三联状态灯 + 注射倒计时 + 用药摘要。
class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.lights,
    required this.countdown,
    required this.countdownWarn,
    required this.recheck,
    required this.recheckWarn,
    required this.medSummary,
    required this.onTap,
  });

  final List<({String label, String state, IbdMetricTone tone})> lights;
  final String countdown;
  final bool countdownWarn;

  /// R14-09：复查倒计时文案；空串表示没有复查提醒，整行不渲染。
  final String recheck;
  final bool recheckWarn;
  final String medSummary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.ibd.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.ibd.outline),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '疾病活动度',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  Text(
                    '详情 ›',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.ibd.brandInk,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final t in lights)
                    Expanded(
                      child: IbdMetric.status(
                        label: t.label,
                        state: t.state,
                        tone: t.tone,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.vaccines_rounded,
                    size: 16,
                    color: countdownWarn
                        ? context.ibd.warning
                        : context.ibd.brandInk,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '注射倒计时 $countdown',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: countdownWarn
                          ? context.ibd.warning
                          : context.ibd.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  // 无在用药物时不渲染摘要：既没有信息量，
                  // 在大字体下还会被省略号截成「暂无在用…」
                  if (medSummary.isNotEmpty)
                    Flexible(
                      child: Text(
                        medSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: context.ibd.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              if (recheck.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.event_repeat_rounded,
                      size: 16,
                      color: recheckWarn
                          ? context.ibd.warning
                          : context.ibd.brandInk,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '复查倒计时 $recheck',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: recheckWarn
                              ? context.ibd.warning
                              : context.ibd.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // U6：卡片骨架统一走 IbdCard，这里只描述内容
    return IbdCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: context.ibd.textSecondary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
