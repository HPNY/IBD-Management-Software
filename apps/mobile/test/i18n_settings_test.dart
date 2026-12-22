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
import 'package:ibd_mobile/features/settings/settings_page.dart';

/// P1-6 验收：设置页在英文下不残留中文，切回中文后文案复原。
///
/// 只断言「开关级」文案（大字体 / 简洁模式 / 语言分组），
/// 业务文案仍接受中文（B8-决策.md 裁定 7）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppLocale> pumpSettings(WidgetTester tester, String code) async {
    tester.view.physicalSize = const Size(390, 4200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final identity = LocalIdentity();
    await identity.load();
    final auth = AuthSession(ApiConfig.dev(), TokenStore());
    final a11y = AccessibilityPrefs();
    await a11y.load();
    final locale = AppLocale();
    await locale.setLocale(code);
    final diag = DiagnosticsPrefs();
    await diag.load();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<LocalIdentity>.value(value: identity),
          ChangeNotifierProvider<AuthSession>.value(value: auth),
          ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
          ChangeNotifierProvider<AppLocale>.value(value: locale),
          ChangeNotifierProvider<DiagnosticsPrefs>.value(value: diag),
        ],
        child: const MaterialApp(home: SettingsPage(embedded: true)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    return locale;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('英文下设置页开关文案为英文，且不出现中文开关名', (tester) async {
    await pumpSettings(tester, 'en');

    expect(find.text('Language / 语言', skipOffstage: false), findsWidgets);
    expect(find.text('Large text', skipOffstage: false), findsWidgets);
    expect(find.text('Simple mode', skipOffstage: false), findsWidgets);
    expect(find.text('Accessibility', skipOffstage: false), findsWidgets);

    expect(find.text('大字体模式', skipOffstage: false), findsNothing);
    expect(find.text('简洁模式', skipOffstage: false), findsNothing);
    expect(find.text('可用性（大字/简洁）', skipOffstage: false), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切回中文后开关文案复原', (tester) async {
    final locale = await pumpSettings(tester, 'en');
    expect(find.text('Large text', skipOffstage: false), findsWidgets);

    await locale.setLocale('zh');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('大字体模式', skipOffstage: false), findsWidgets);
    expect(find.text('简洁模式', skipOffstage: false), findsWidgets);
    expect(find.text('Large text', skipOffstage: false), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}