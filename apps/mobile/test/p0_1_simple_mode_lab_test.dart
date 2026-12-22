import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/identity/local_identity.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/core/ui/cards.dart';
import 'package:ibd_mobile/features/home/dashboard_tab.dart';
import 'package:ibd_mobile/features/lab/lab_entry_page.dart';
import 'package:ibd_mobile/features/lab/lab_records_page.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// P0-1：简洁模式不得砍掉唯一检验入口。
///
/// 背景：`dashboard_tab.dart:223` 的 `if (!simple)` 块曾同时包住「录入检验」
/// （:243）与「本机数据 → 检验记录」（:301-308），而这两条是全仓库仅有的活
/// 路径（`parse_upload_page.dart:11`、`lab_manual_page.dart:15` 无生产引用），
/// 分析 Tab 也无检验入口 → 开简洁模式后检验完全不可达；且检验是活动度三联灯
/// （:199-201，数据来自 :93 `_labs.listAll()`）的唯一输入来源，藏掉即
/// 「卡片能看、数据改不了」。
///
/// 修复（方案 B）：简洁模式下在活动度卡之后、说明行之前补「检验」双卡。

/// 仓库假件：只覆盖仪表盘读取的列表方法，不碰 SQLCipher。
class _FakeInjectionRepo extends InjectionRepository {
  @override
  Future<List<Map<String, dynamic>>> listAll() async => const [];

  @override
  Future<List<Map<String, dynamic>>> listPending({int withinDays = 60}) async =>
      const [];
}

class _FakeLabRepo extends LabRepository {
  _FakeLabRepo(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;
}

class _FakeMedRepo extends MedicationRepository {
  @override
  Future<List<Map<String, dynamic>>> listCurrent() async => const [];

  @override
  Future<List<Map<String, dynamic>>> listAll() async => const [];
}

class _FakeSymptomRepo extends SymptomRepository {
  @override
  Future<List<Map<String, dynamic>>> listAll() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 简洁模式开/关各 pump 一次；[labRows] 决定「检验记录 N 份」的计数。
  Future<void> pumpDashboard(
    WidgetTester tester, {
    required bool simple,
    int labRows = 2,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final identity = LocalIdentity();
    await identity.load();
    final a11y = AccessibilityPrefs();
    await a11y.load();
    await a11y.setSimpleMode(simple);
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<LocalIdentity>.value(value: identity),
          ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: DashboardTab(
              onOpen: (_) {},
              injRepo: _FakeInjectionRepo(),
              labRepo: _FakeLabRepo(
                List.generate(
                  labRows,
                  (i) => {
                    'date': '2026-09-0${i + 1}',
                    'items': const <Map<String, dynamic>>[],
                  },
                ),
              ),
              medRepo: _FakeMedRepo(),
              symptomRepo: _FakeSymptomRepo(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('P0-1 简洁模式开启：检验双卡保留，快捷入口与本机数据隐藏', (tester) async {
    await pumpDashboard(tester, simple: true, labRows: 2);

    // 检验区块标题 + 两张卡
    expect(find.text('检验'), findsOneWidget);
    expect(find.text('录入检验'), findsOneWidget);
    expect(find.text('检验记录'), findsOneWidget);
    // 裁定 5：计数保留，用户能确认数据在不在
    expect(find.text('2 份本机报告'), findsOneWidget);

    // 低频入口仍按简洁模式隐藏
    expect(find.text('快捷入口'), findsNothing);
    expect(find.text('本机数据'), findsNothing);
    // 注意：「注射排期」在今日待办卡里也有同名操作（_TodayCard），
    // 所以用快捷入口卡专属的副标题「本地提醒」做判据。
    for (final hidden in const ['指标趋势', '用药管理', '本地提醒', '应用标识']) {
      expect(find.text(hidden), findsNothing, reason: '简洁模式应隐藏：$hidden');
    }
    // 今日待办与活动度是核心，必须保留
    expect(find.text('今日管理'), findsOneWidget);
  });

  testWidgets('P0-1 简洁模式关闭：6 张快捷入口与本机数据无回归', (tester) async {
    await pumpDashboard(tester, simple: false);

    expect(find.text('快捷入口'), findsOneWidget);
    expect(find.text('本机数据'), findsOneWidget);
    for (final shown in const ['录入检验', '指标趋势', '用药管理', '本地提醒']) {
      expect(find.text(shown), findsOneWidget, reason: '关闭简洁模式应显示：$shown');
    }
    // 关闭时不该出现简洁模式专属的检验双卡副标题
    expect(find.textContaining('份本机报告'), findsNothing);
    // 本机数据里的检验记录计数仍在
    expect(find.text('检验记录'), findsOneWidget);
    expect(find.text('应用标识'), findsOneWidget);
  });

  testWidgets('P0-1 简洁模式：点「录入检验」进入 LabEntryPage 并可返回', (tester) async {
    await pumpDashboard(tester, simple: true);

    await tester.tap(find.text('录入检验'));
    await tester.pumpAndSettle();
    expect(find.byType(LabEntryPage), findsOneWidget);

    Navigator.of(tester.element(find.byType(LabEntryPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(LabEntryPage), findsNothing);
    expect(find.byType(DashboardTab), findsOneWidget);
  });

  testWidgets('P0-1 简洁模式：点「检验记录」进入 LabRecordsPage 并可返回', (tester) async {
    await pumpDashboard(tester, simple: true);

    await tester.tap(find.text('检验记录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(LabRecordsPage), findsOneWidget);

    Navigator.of(tester.element(find.byType(LabRecordsPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(LabRecordsPage), findsNothing);
    expect(find.byType(DashboardTab), findsOneWidget);
  });

  testWidgets('P0-1 简洁模式：检验双卡都有可点击的 IbdCard 外壳', (tester) async {
    await pumpDashboard(tester, simple: true);

    for (final title in const ['录入检验', '检验记录']) {
      final card = tester.widget<IbdCard>(
        find
            .ancestor(of: find.text(title), matching: find.byType(IbdCard))
            .first,
      );
      expect(card.onTap, isNotNull, reason: '$title 卡片必须可点');
    }
  });
}
