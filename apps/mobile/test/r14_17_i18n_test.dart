import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibd_mobile/core/i18n/app_locale.dart';
import 'package:ibd_mobile/features/shell_page.dart';

/// R14-17 i18n 基础设施：取值 / 持久化 / 壳层导航文案。
///
/// 只测壳层（导航与通用短语），业务页文案仍是中文——见 docs/audit-evidence/R14-17.md。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppLocale 取值与持久化', () {
    test('默认中文，t() 命中中文表', () async {
      final loc = AppLocale();
      await loc.load();
      expect(loc.code, 'zh');
      expect(loc.isZh, isTrue);
      expect(loc.t('tabHome'), '首页');
      expect(loc.t('analysisTitle'), '分析与病程');
      expect(loc.t('simpleModeNote'), '隐藏快捷入口、次要卡片与次要记录入口；仅检验录入与检验记录保留');
      expect(loc.t('simpleModeDesc'), contains('检验录入与检验记录'));
      expect(loc.t('simpleModeDesc'), isNot(contains('检验录入与记录')));
      expect(loc.t('simpleModeOnNote'), contains('检验录入与检验记录'));
      await loc.setLocale('en');
      expect(loc.t('simpleModeNote'),
          'Hides shortcut entries, secondary cards and secondary record entries; only lab entry and lab records stay available');
      expect(loc.t('simpleModeDesc'), contains('lab records stay available'));
      expect(loc.t('simpleModeDesc'), isNot(contains('lab entry/records')));
      expect(loc.t('simpleModeOnNote'),
          contains('lab entry and lab records stay available'));
      expect(loc.t('simpleModeOnNote'), isNot(contains('and lab are shown')));
    });

    test('normalize 只接受 zh/en/system，脏数据回落 zh', () {
      expect(AppLocale.normalize('zh'), 'zh');
      expect(AppLocale.normalize('en'), 'en');
      expect(AppLocale.normalize('system'), 'system');
      expect(AppLocale.normalize('fr'), 'zh');
      expect(AppLocale.normalize(''), 'zh');
    });

    test('setLocale(en) 后文案切换，并能从 SharedPreferences 恢复', () async {
      final loc = AppLocale();
      await loc.setLocale('en');
      expect(loc.code, 'en');
      expect(loc.isZh, isFalse);
      expect(loc.t('tabHome'), 'Home');
      expect(loc.t('tabAnalysis'), 'Trends');

      // 冷启动：新实例 load() 应读回 en
      final restored = AppLocale();
      await restored.load();
      expect(restored.code, 'en');
      expect(restored.t('analysisTitle'), 'Analysis & history');
    });

    test('setLocale(system)：locale 为 null，文案按平台区域切换', () async {
      // flutter_test 默认平台区域是 en_US，必须显式设定，否则断言随环境漂移。
      final dispatcher =
          TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
      addTearDown(dispatcher.clearAllTestValues);

      dispatcher.localeTestValue = const Locale('zh', 'CN');
      SharedPreferences.setMockInitialValues({'ibd_locale': 'system'});
      final zhSys = AppLocale();
      await zhSys.load();
      expect(zhSys.followsSystem, isTrue);
      expect(zhSys.locale, isNull);
      expect(zhSys.isZh, isTrue);
      expect(zhSys.t('tabHome'), '首页');

      dispatcher.localeTestValue = const Locale('en', 'US');
      final enSys = AppLocale();
      await enSys.load();
      expect(enSys.followsSystem, isTrue);
      expect(enSys.isZh, isFalse);
      expect(enSys.t('tabHome'), 'Home');

      await enSys.setLocale('zh');
      expect(enSys.locale, const Locale('zh'));
    });

    test('缺 key 时回落 key 本身（便于发现漏配）', () async {
      final loc = AppLocale();
      await loc.load();
      expect(loc.t('no_such_key'), 'no_such_key');
      await loc.setLocale('en');
      expect(loc.t('another_missing_key'), 'another_missing_key');
    });

    test('AppLocale.zh() 静态查表可用于无 Provider 场景', () {
      expect(AppLocale.zh('tabHome'), '首页');
      expect(AppLocale.zh('tabMe'), '我的');
      expect(AppLocale.zh('simpleModeNote'), '隐藏快捷入口、次要卡片与次要记录入口；仅检验录入与检验记录保留');
    });
  });

  group('壳层导航文案', () {
    test('中文：底部导航五项', () async {
      final loc = AppLocale();
      await loc.setLocale('zh');
      expect(
        shellDestinations(loc).map((d) => d.label).toList(),
        <String>['首页', '打卡', '注射', '分析', '我的'],
      );
    });

    test('英文：底部导航五项', () async {
      final loc = AppLocale();
      await loc.setLocale('en');
      expect(
        shellDestinations(loc).map((d) => d.label).toList(),
        <String>['Home', 'Check-in', 'Shots', 'Trends', 'Me'],
      );
    });

    test('locale 为 null（无 Provider）时回落中文且仍是五项', () {
      final dests = shellDestinations(null);
      expect(dests.length, 5);
      expect(dests.first.label, '首页');
      expect(dests.last.label, '我的');
    });
  });
}
