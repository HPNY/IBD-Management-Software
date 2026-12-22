import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/api/api_config.dart';
import 'core/auth/auth_session.dart';
import 'core/auth/token_store.dart';
import 'core/diagnostics/diagnostics_prefs.dart';
import 'core/i18n/app_locale.dart';
import 'core/identity/local_identity.dart';
import 'core/ui/accessibility.dart';
import 'core/db/local_db.dart';
import 'core/ui/theme.dart';
import 'features/recovery/db_failure_page.dart';
import 'features/shell_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final identity = LocalIdentity();
  await identity.load();
  final auth = AuthSession(ApiConfig.dev(), TokenStore());
  await auth.restore();
  final a11y = AccessibilityPrefs();
  await a11y.load();
  final locale = AppLocale();
  await locale.load();
  final diagnostics = DiagnosticsPrefs();
  await diagnostics.load();

  // U16：启动即探测本地库。打不开时进恢复页，而不是让每个页面各自渲染成空白。
  Object? dbError;
  try {
    await LocalDb.instance.database.timeout(const Duration(seconds: 10));
  } catch (e) {
    dbError = e;
  }

  runApp(
    _buildRoot(
      identity: identity,
      auth: auth,
      a11y: a11y,
      locale: locale,
      diagnostics: diagnostics,
      dbError: dbError,
    ),
  );
}

/// 根组件：库正常则进 App，异常则进恢复页；恢复成功后原地重建。
Widget _buildRoot({
  required LocalIdentity identity,
  required AuthSession auth,
  required AccessibilityPrefs a11y,
  required AppLocale locale,
  required DiagnosticsPrefs diagnostics,
  required Object? dbError,
}) {
  return MultiProvider(
    providers: [
      Provider<LocalIdentity>.value(value: identity),
      ChangeNotifierProvider<AuthSession>.value(value: auth),
      ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
      ChangeNotifierProvider<AppLocale>.value(value: locale),
      ChangeNotifierProvider<DiagnosticsPrefs>.value(value: diagnostics),
    ],
    child: dbError == null
        ? const IbdApp()
        : MaterialApp(
            title: 'IBDers',
            debugShowCheckedModeBanner: false,
            // R14-17：库损坏恢复页同样跟随用户在设置页选定的语言（system → null）。
            locale: locale.locale,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh'), Locale('en')],
            theme: buildIbdTheme(),
            darkTheme: buildIbdDarkTheme(),
            themeMode: ThemeMode.system,
            // P1-1：库损坏恢复页同样要叠加系统字号 × 应用大字体倍率，
            // 否则用户在恢复页看到的仍是系统默认字号。
            builder: (context, child) {
              final appScale = context.watch<AccessibilityPrefs>().textScale;
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: composeTextScaler(
                    MediaQuery.textScalerOf(context),
                    appScale,
                  ),
                ),
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: DbFailurePage(
              error: dbError,
              onRecovered: () => runApp(
                _buildRoot(
                  identity: identity,
                  auth: auth,
                  a11y: a11y,
                  locale: locale,
                  diagnostics: diagnostics,
                  dbError: null,
                ),
              ),
            ),
          ),
  );
}

class IbdApp extends StatelessWidget {
  const IbdApp({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<AppLocale>();
    return MaterialApp(
      title: 'IBDers',
      debugShowCheckedModeBanner: false,
      locale: locale.locale,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh'), Locale('en')],
      theme: buildIbdTheme(),
      darkTheme: buildIbdDarkTheme(),
      themeMode: ThemeMode.system,
      builder: (context, child) {
        // P1-1：应用倍率与系统缩放相乘（不是替换），并夹紧到最大 2 倍。
        final appScale = context.watch<AccessibilityPrefs>().textScale;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: composeTextScaler(
              MediaQuery.textScalerOf(context),
              appScale,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const ShellPage(),
    );
  }
}
