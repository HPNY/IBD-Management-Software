import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/notify/local_notify.dart';
import '../core/notify/reminder_action_handler.dart';
import '../core/notify/reminder_intent.dart';

import '../core/i18n/app_locale.dart';
import '../core/identity/local_identity.dart';
import 'analysis/analysis_tab.dart';
import 'home/dashboard_tab.dart';
import 'injection/injection_page.dart';
import 'medication/medication_checkin_page.dart';
import 'settings/followup_page.dart';
import 'settings/settings_page.dart';
import 'symptom/symptom_page.dart';

/// 底部导航：首页 · 打卡 · 注射 · 分析 · 我的
class ShellTabs {
  ShellTabs._();

  static const home = 0;
  static const checkIn = 1;
  static const injection = 2;
  static const analysis = 3;
  static const me = 4;
}

/// R14-17：底部导航标签走 i18n。
///
/// 单独抽成函数是为了让「切语言后壳层文案变化」可以脱离整个 Shell 测试：
/// 真壳里还挂着 5 个业务页（各自要本机库/推送），不适合在 widget 测试里整棵构建。
/// [locale] 为 null（无 Provider 的测试或预览场景）时回落中文。
List<NavigationDestination> shellDestinations(AppLocale? locale) {
  String t(String key) => locale?.t(key) ?? AppLocale.zh(key);
  return [
    NavigationDestination(
      icon: const Icon(Icons.home_outlined),
      selectedIcon: const Icon(Icons.home_rounded),
      label: t('tabHome'),
    ),
    NavigationDestination(
      icon: const Icon(Icons.favorite_outline_rounded),
      selectedIcon: const Icon(Icons.favorite_rounded),
      label: t('tabCheckin'),
    ),
    NavigationDestination(
      icon: const Icon(Icons.vaccines_outlined),
      selectedIcon: const Icon(Icons.vaccines_rounded),
      label: t('tabInjection'),
    ),
    NavigationDestination(
      icon: const Icon(Icons.insights_rounded),
      selectedIcon: const Icon(Icons.insights_rounded),
      label: t('tabAnalysis'),
    ),
    NavigationDestination(
      icon: const Icon(Icons.person_outline_rounded),
      selectedIcon: const Icon(Icons.person_rounded),
      label: t('tabMe'),
    ),
  ];
}

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  int _index = 0;
  final ReminderActionHandler _reminderHandler = ReminderActionHandler();
  late final ReminderIntentListener _reminderListener = _onReminderIntent;

  @override
  void initState() {
    super.initState();
    // 等壳层挂到导航树后再接回调，冷启动点击在 attach 时补发。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        LocalNotifyService.instance.attachIntentListener(_reminderListener);
      }
    });
  }

  @override
  void dispose() {
    LocalNotifyService.instance.detachIntentListener(_reminderListener);
    super.dispose();
  }

  /// G1-MVP-4：本地通知点击 → 直达对应页面；动作按钮 → 写回并重排/延后。
  Future<void> _onReminderIntent(ReminderIntent intent) async {
    if (!mounted) return;
    if (intent.action == ReminderAction.open) {
      _openReminderTarget(intent.kind);
      return;
    }
    try {
      final result = await _reminderHandler.handle(intent);
      if (!mounted) return;
      final fireAt = result.snoozedUntil;
      final message = switch (result.outcome) {
        ReminderOutcome.completed => '已完成并记录，后续提醒已更新',
        ReminderOutcome.snoozed => fireAt == null
            ? '已设为稍后提醒'
            : '已设为稍后提醒 · ${fireAt.hour.toString().padLeft(2, '0')}:${fireAt.minute.toString().padLeft(2, '0')} 再次提醒',
        ReminderOutcome.opened => '',
      };
      if (message.isNotEmpty) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('提醒操作未完成，请打开对应页面手动处理')),
      );
    }
  }

  void _openReminderTarget(ReminderKind kind) {
    switch (kind) {
      case ReminderKind.injection:
        _goTab(ShellTabs.injection);
      case ReminderKind.medication:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
              builder: (_) => const MedicationCheckinPage()),
        );
      case ReminderKind.followup:
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const FollowupPage()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<LocalIdentity>();
    // 可空查找：壳层在测试/预览里可能没有 AppLocale Provider，此时回落中文。
    final locale = context.watch<AppLocale?>();
    final pages = [
      DashboardTab(onOpen: _goTab),
      const SymptomPage(embedded: true),
      const InjectionPage(embedded: true),
      const AnalysisTab(),
      SettingsPage(embedded: true, syncOn: identity.syncOptIn),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: shellDestinations(locale),
      ),
    );
  }

  void _goTab(int i) => setState(() => _index = i);
}
