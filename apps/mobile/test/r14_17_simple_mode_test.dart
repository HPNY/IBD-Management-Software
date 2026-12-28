import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibd_mobile/core/api/api_config.dart';
import 'package:ibd_mobile/core/auth/auth_session.dart';
import 'package:ibd_mobile/core/auth/token_store.dart';
import 'package:ibd_mobile/core/diagnostics/diagnostics_prefs.dart';
import 'package:ibd_mobile/core/i18n/app_locale.dart';
import 'package:ibd_mobile/core/identity/local_identity.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/features/analysis/analysis_tab.dart';
import 'package:ibd_mobile/features/settings/settings_page.dart';

/// R14-17 简洁模式：分析页隐藏次要入口、设置页隐藏次要分组。
///
/// 关键约束：开关关闭时行为与改造前一致（无 Provider 也能渲染），
/// 因此 AnalysisTab 用可空 Provider 查找。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<AccessibilityPrefs> prefs({required bool simple}) async {
    final a11y = AccessibilityPrefs();
    await a11y.load();
    await a11y.setSimpleMode(simple);
    return a11y;
  }

  Future<AppLocale> locale() async {
    final loc = AppLocale();
    await loc.load();
    return loc;
  }

  /// 分析页 22 个入口 + 4 个分组标题，需要足够高的视口让 ListView 一次建完。
  Future<void> pumpAnalysis(
    WidgetTester tester, {
    required bool simple,
    bool withProviders = true,
  }) async {
    tester.view.physicalSize = const Size(390, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final a11y = await prefs(simple: simple);
    final loc = await locale();
    await tester.pumpWidget(
      withProviders
          ? MultiProvider(
              providers: [
                ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
                ChangeNotifierProvider<AppLocale>.value(value: loc),
              ],
              child: const MaterialApp(home: AnalysisTab()),
            )
          : const MaterialApp(home: AnalysisTab()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pumpSettings(
    WidgetTester tester, {
    required bool simple,
  }) async {
    // 设置页是长 ListView，懒加载只构建可视区 + cacheExtent；放大视口一次建完。
    tester.view.physicalSize = const Size(390, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final identity = LocalIdentity();
    await identity.load();
    final auth = AuthSession(ApiConfig.dev(), TokenStore());
    final a11y = await prefs(simple: simple);
    final loc = await locale();
    final diag = DiagnosticsPrefs();
    await diag.load();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<LocalIdentity>.value(value: identity),
          ChangeNotifierProvider<AuthSession>.value(value: auth),
          ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
          ChangeNotifierProvider<AppLocale>.value(value: loc),
          ChangeNotifierProvider<DiagnosticsPrefs>.value(value: diag),
        ],
        child: const MaterialApp(home: SettingsPage(embedded: true)),
      ),
    );
    // 设置页有异步初始化，不用 pumpAndSettle（FakeAsync 下会挂起）
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('分析页入口', () {
    testWidgets('简洁模式关闭：22 个入口全部显示（无 Provider 也不回归）', (tester) async {
      await pumpAnalysis(tester, simple: false, withProviders: false);

      for (final title in kAnalysisSimpleKeptTitles) {
        expect(find.text(title), findsOneWidget, reason: '保留入口缺失：$title');
      }
      for (final title in kAnalysisSimpleHiddenTitles) {
        expect(find.text(title), findsOneWidget, reason: '关闭简洁模式后应显示：$title');
      }
      for (final header in const [
        '趋势与时间线',
        '记录与明细',
        '就诊与报告',
        '分析与参考',
      ]) {
        expect(find.text(header), findsOneWidget, reason: '分组标题缺失：$header');
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('简洁模式开启：隐藏 13 个次要入口，保留 9 个高频入口', (tester) async {
      await pumpAnalysis(tester, simple: true);

      expect(kAnalysisSimpleHiddenTitles.length, 13);
      expect(kAnalysisSimpleKeptTitles.length, 9);
      // S6-9=A（2026-12-23 已确认）：简洁模式隐藏的次要记录入口是预期行为，
      // 不改变隐藏逻辑；用固定清单锁定用户确认的 5 项，防未来误恢复或误删。
      for (final title in const [
        '疾病事件',
        '不良反应',
        '营养状态',
        '心理筛查',
        '就诊摘要',
      ]) {
        expect(kAnalysisSimpleHiddenTitles, contains(title),
            reason: 'S6-9 已确认隐藏：$title');
      }
      for (final title in kAnalysisSimpleHiddenTitles) {
        expect(find.text(title), findsNothing, reason: '应被隐藏：$title');
      }
      for (final title in kAnalysisSimpleKeptTitles) {
        expect(find.text(title), findsOneWidget, reason: '应保留：$title');
      }
      // 四个分组都至少剩一项，不能出现空卡片。
      expect(find.text('趋势与时间线'), findsOneWidget);
      expect(find.text('记录与明细'), findsOneWidget);
      expect(find.text('就诊与报告'), findsOneWidget);
      expect(find.text('分析与参考'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('设置页分组', () {
    testWidgets('简洁模式关闭：次要分组全部显示（与改造前一致）', (tester) async {
      await pumpSettings(tester, simple: false);

      for (final title in const [
        'AI 解析（可选）',
        '解析待核对队列',
        '已处理 PDF 清单',
        '数据体检',
        '允许匿名诊断上报',
        '系统推送（可选）',
        '应用标识（本机）',
        '注射提醒（本地）',
        '语言 / Language',
        '密文备份 / 恢复（可选）',
      ]) {
        expect(find.text(title, skipOffstage: false), findsWidgets,
            reason: '应显示：$title');
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('简洁模式开启：隐藏次要分组，保留语言/可用性/备份', (tester) async {
      await pumpSettings(tester, simple: true);

      for (final title in const [
        'AI 解析（可选）',
        '解析待核对队列',
        '已处理 PDF 清单',
        '数据体检',
        '允许匿名诊断上报',
        '系统推送（可选）',
        '应用标识（本机）',
      ]) {
        expect(find.text(title, skipOffstage: false), findsNothing,
            reason: '应被隐藏：$title');
      }
      for (final title in const [
        '注射提醒（本地）',
        '语言 / Language',
        '可用性（大字/简洁）',
        '密文备份 / 恢复（可选）',
        '简洁模式',
        '隐藏快捷入口、次要卡片与次要记录入口；仅检验录入与检验记录保留',
      ]) {
        expect(find.text(title, skipOffstage: false), findsWidgets,
            reason: '应保留：$title');
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
