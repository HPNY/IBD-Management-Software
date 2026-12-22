import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/i18n/app_locale.dart';
import '../core/identity/local_identity.dart';
import 'analysis/analysis_tab.dart';
import 'home/dashboard_tab.dart';
import 'injection/injection_page.dart';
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
