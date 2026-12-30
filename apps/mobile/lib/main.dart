import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/api/api_config.dart';
import 'core/api/ibd_api_client.dart';
import 'core/auth/auth_session.dart';
import 'core/auth/token_store.dart';
import 'core/diagnostics/diagnostics_prefs.dart';
import 'core/i18n/app_locale.dart';
import 'core/identity/local_identity.dart';
import 'core/notify/local_notify.dart';
import 'core/recipe/recipe_library.dart';
import 'core/recipe/recipe_pack_syncer.dart';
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

  // M-27.1：启动即校验并导入食谱内容包（离线只读）。
  // 不 await：首启导入 535 道食谱不应拖慢启动，食谱页会自己 await bootstrap()
  // （加载器单飞，两处拿到同一个 Future）。失败也不阻断启动——页面据 status
  // 展示「损坏」态与修复入口。
  unawaited(_warmRecipeContent());

  // M-28：内置种子包就绪后，异步同步服务端发布的内容包（拿到就换源）。
  // 不 await：同步失败/离线都不该拖慢启动，食谱页仍读内置内容。
  unawaited(_syncRecipeContent(auth));

  // G1-MVP-4：应用启动只注册通知回调并读取冷启动点击，不主动请求系统权限。
  // 权限由提醒调度或用户在添加药物时显式同意后再请求。
  try {
    await LocalNotifyService.instance
        .init(requestPermission: false)
        .timeout(const Duration(seconds: 3));
  } catch (_) {
    // 通知初始化失败不影响主流程；后续调度会再次尝试初始化。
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

/// 预热食谱内容包；任何失败都吞掉（食谱字典不可用不影响其他功能）。
Future<void> _warmRecipeContent() async {
  try {
    await RecipeLibrary.instance.bootstrap();
  } catch (_) {
    // 页面会据 RecipeLibrary.status 展示修复入口。
  }
}

/// M-28：同步服务端发布的内容包，成功则切到本地副本并重新导入。
///
/// 为什么先 await [RecipeLibrary.bootstrap]：内容包导入是「删表重写」，
/// 必须等首启那次导入结束，否则新旧两个加载器会并发写同一批内容表。
///
/// 任何失败都吞掉：离线 / 服务端未部署 / 校验不通过时，内置种子包继续可用，
/// 同步只是可选增强，不该打扰用户。
Future<void> _syncRecipeContent(AuthSession auth) async {
  try {
    await RecipeLibrary.instance.bootstrap();
    // 客户端刻意不 dispose：关于页的「下载更新」要复用它（App 生命周期内长期存在）。
    final api = IbdApiClient(ApiConfig.dev(), auth);
    final syncer = await RecipePackSyncer.create(client: api);
    final library = RecipeLibrary.instance;
    library.packSyncer = syncer;
    // 关于页的「检查更新」走同一个 manifest 接口，不额外造一份 HTTP 逻辑。
    library.updateChecker = RecipePackUpdateChecker(syncer.remote);
    await library.syncPack();
  } catch (_) {
    // 保持内置种子包可用。
  }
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
