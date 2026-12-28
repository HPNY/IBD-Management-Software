import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/identity/local_identity.dart';
import 'package:ibd_mobile/core/ui/accessibility.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/home/activity_detail_page.dart';
import 'package:ibd_mobile/features/home/dashboard_tab.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 仓库假件：只覆盖仪表盘/活动度页读取的列表方法，不碰 SQLCipher。
class _FakeInjectionRepo extends InjectionRepository {
  _FakeInjectionRepo(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;

  @override
  Future<List<Map<String, dynamic>>> listPending({int withinDays = 60}) async {
    final now = DateTime.now();
    return rows.where((r) {
      if (r['actual_date'] != null) return false;
      final planned = DateTime.tryParse('${r['planned_date']}');
      if (planned == null) return false;
      return planned.isBefore(now.add(Duration(days: withinDays)));
    }).toList();
  }
}

class _FakeLabRepo extends LabRepository {
  _FakeLabRepo(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;
}

class _FakeMedRepo extends MedicationRepository {
  _FakeMedRepo(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listCurrent() async => rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;
}

class _FakeSymptomRepo extends SymptomRepository {
  _FakeSymptomRepo();
  // 空实现：首页仅检查今日是否有打卡。
  @override
  Future<List<Map<String, dynamic>>> listAll() async => const [];
}

class _FakeExamRepo extends ExamRepository {
  _FakeExamRepo(this.rows);
  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;
}

/// IbdMetric.status 的语义标签：期望值 = 标签 + 可选值 + 状态 + 可选日期。
Finder _statusSemantics(String label) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == label,
      description: 'IbdMetric.status 语义标签「$label」',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpWithIdentity(
    WidgetTester tester,
    Widget child, {
    List<Map<String, dynamic>> recheckRows = const [],
  }) async {
    SharedPreferences.setMockInitialValues({});
    final identity = LocalIdentity();
    await identity.load();
    final a11y = AccessibilityPrefs();
    await a11y.load();
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<LocalIdentity>.value(value: identity),
          ChangeNotifierProvider<AccessibilityPrefs>.value(value: a11y),
        ],
        child: MaterialApp(
          theme: buildIbdTheme(),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('R14-09：首页显示复查倒计时，无复查提醒时不显示该行', (tester) async {
    final soon = DateTime.now().add(const Duration(days: 3));
    final iso =
        '${soon.year.toString().padLeft(4, '0')}-${soon.month.toString().padLeft(2, '0')}-${soon.day.toString().padLeft(2, '0')}';
    await pumpWithIdentity(
      tester,
      DashboardTab(
        onOpen: (_) {},
        injRepo: _FakeInjectionRepo(const []),
        labRepo: _FakeLabRepo(const []),
        medRepo: _FakeMedRepo(const []),
        symptomRepo: _FakeSymptomRepo(),
        followups: () async => [
          {
            'id': 'f1',
            'date': iso,
            'hour': 9,
            'items': ['肠镜']
          },
        ],
      ),
    );
    expect(find.textContaining('复查倒计时'), findsOneWidget);
    // R14-09：今日卡显示复查倒计时；G1-MVP-3 的本周回顾卡同时展示下次复查。
    expect(find.textContaining('肠镜'), findsWidgets);

    // 换 key 强制重建 State，避免复用上一个实例的倒计时文案。
    await pumpWithIdentity(
      tester,
      DashboardTab(
        key: UniqueKey(),
        onOpen: (_) {},
        injRepo: _FakeInjectionRepo(const []),
        labRepo: _FakeLabRepo(const []),
        medRepo: _FakeMedRepo(const []),
        symptomRepo: _FakeSymptomRepo(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('复查倒计时'), findsNothing);
  });

  testWidgets('首页疾病活动度卡可渲染', (tester) async {
    final soon = DateTime.now().add(const Duration(days: 2));
    final soonIso =
        '${soon.year.toString().padLeft(4, '0')}-${soon.month.toString().padLeft(2, '0')}-${soon.day.toString().padLeft(2, '0')}';
    await pumpWithIdentity(
      tester,
      DashboardTab(
        onOpen: (_) {},
        injRepo: _FakeInjectionRepo([
          {
            'id': 'i1',
            'drug': 'Skyrizi',
            'planned_date': soonIso,
            'actual_date': null,
            'dose': '150mg',
          },
        ]),
        labRepo: _FakeLabRepo([
          {
            'date': '2026-09-01',
            'items': [
              {'nameNorm': '超敏C反应蛋白', 'value': 8.0, 'flag': 'high'},
            ],
          },
        ]),
        medRepo: _FakeMedRepo([
          {
            'drugName': '美沙拉嗪',
            'dosage': '1g',
            'frequency': 'bid',
            'status': 'active'
          },
        ]),
        symptomRepo: _FakeSymptomRepo(),
      ),
    );

    expect(find.text('疾病活动度'), findsOneWidget);
    expect(find.textContaining('注射倒计时'), findsOneWidget);
    expect(find.text('CRP'), findsOneWidget);
    expect(find.textContaining('美沙拉嗪'), findsOneWidget);
  });

  testWidgets('疾病活动度详情页可渲染', (tester) async {
    final soon = DateTime.now().add(const Duration(days: 5));
    final soonIso =
        '${soon.year.toString().padLeft(4, '0')}-${soon.month.toString().padLeft(2, '0')}-${soon.day.toString().padLeft(2, '0')}';
    await pumpWithIdentity(
      tester,
      ActivityDetailPage(
        labRepo: _FakeLabRepo([
          {
            'date': '2026-08-01',
            'items': [
              {'nameNorm': '血沉', 'value': 10.0, 'flag': null, 'unit': 'mm/h'},
            ],
          },
        ]),
        medRepo: _FakeMedRepo([
          {
            'drugName': '阿达木单抗',
            'dosage': '40mg',
            'frequency': 'q2w',
            'status': 'active'
          },
        ]),
        injRepo: _FakeInjectionRepo([
          {
            'id': 'i1',
            'drug': 'Skyrizi',
            'planned_date': soonIso,
            'actual_date': null,
            'dose': '150mg',
          },
        ]),
        examRepo: _FakeExamRepo([
          {
            'date': '2026-05-01',
            'type': '超声',
            'score': 'Limberg II',
            'findings': null,
          },
          {
            'date': '2026-04-01',
            'type': '肠镜',
            'score': 'SES-CD 8',
            'findings': null,
          },
        ]),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('疾病活动度'), findsOneWidget);
    expect(find.text('炎症三联状态灯'), findsOneWidget);
    // V13-13：Limberg 不再单列趋势卡，归入「超声综合评估」分组。
    expect(find.text('超声综合评估'), findsOneWidget);
    expect(find.text('Limberg 血流分级（0–3 / I–IV）'), findsOneWidget);
    expect(find.text('IBUS-SAS（原文 / 数值）'), findsOneWidget);
    expect(find.text('Limberg 分级趋势（超声）'), findsNothing);
    expect(find.text('SES-CD 评分趋势（内镜）'), findsOneWidget);
    // V13-12：值改为「原文 / 数值 · 分段」，文案变长但语义不变。
    expect(find.text('Limberg II'), findsWidgets);
    expect(find.textContaining('8 ·'), findsWidgets);
    expect(find.text('当前用药方案'), findsOneWidget);
    expect(find.textContaining('还有'), findsOneWidget);
    // V13-39：不得对 Limberg 单独下「好转/加重」结论；SES-CD 必须带文献分段。
    expect(find.textContaining('Limberg 好转'), findsNothing);
    expect(find.textContaining('Limberg 加重'), findsNothing);
    expect(find.textContaining('7–15 中度'), findsWidgets);
  });
  testWidgets('S2-F1：首页三灯 — 参考范围内正常值显示「正常」而非「未测」', (tester) async {
    await pumpWithIdentity(
      tester,
      DashboardTab(
        onOpen: (_) {},
        injRepo: _FakeInjectionRepo(const []),
        labRepo: _FakeLabRepo([
          {
            'date': '2026-12-20',
            'items': [
              {
                'name_norm': '超敏C反应蛋白',
                'value': 3.1,
                'value_text': '3.1',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mg/L',
                'flag': null,
              },
              {
                'name_norm': '血沉',
                'value': 10.0,
                'value_text': '10',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mm/h',
                'flag': null,
              },
              {
                'name_norm': '粪便钙卫蛋白',
                'value': 20.0,
                'value_text': '20',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'μg/g',
                'flag': null,
              },
            ],
          },
        ]),
        medRepo: _FakeMedRepo(const []),
        symptomRepo: _FakeSymptomRepo(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('疾病活动度'), findsOneWidget);
    expect(find.text('未测'), findsNothing);
    expect(find.text('偏高'), findsNothing);
    expect(find.text('正常'), findsNWidgets(3));
    expect(_statusSemantics('CRP 正常'), findsOneWidget);
    expect(_statusSemantics('ESR 正常'), findsOneWidget);
    expect(_statusSemantics('钙卫 正常'), findsOneWidget);
  });

  testWidgets('S2-F1：首页三灯 — high→偏高、low→正常、缺项→未测', (tester) async {
    await pumpWithIdentity(
      tester,
      DashboardTab(
        onOpen: (_) {},
        injRepo: _FakeInjectionRepo(const []),
        labRepo: _FakeLabRepo([
          {
            'date': '2026-12-20',
            'items': [
              {
                'name_norm': '超敏C反应蛋白',
                'value': 8.0,
                'value_text': '8',
                'value_qualitative': 0,
                'unit': 'mg/L',
                'flag': 'high',
              },
              {
                'name_norm': '血沉',
                'value': 5.0,
                'value_text': '5',
                'value_qualitative': 0,
                'unit': 'mm/h',
                'flag': 'low',
              },
            ],
          },
        ]),
        medRepo: _FakeMedRepo(const []),
        symptomRepo: _FakeSymptomRepo(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('偏高'), findsOneWidget);
    expect(find.text('正常'), findsOneWidget);
    expect(find.text('未测'), findsOneWidget);
    expect(_statusSemantics('CRP 偏高'), findsOneWidget);
    expect(_statusSemantics('ESR 正常'), findsOneWidget);
    expect(_statusSemantics('钙卫 未测'), findsOneWidget);
  });

  testWidgets('S2-F1：详情页 — 正常值显示「正常」，值与日期取自同一份最新报告', (tester) async {
    // 故意按日期正序传入（与生产倒序不同）：值与日期仍必须来自最新一份报告。
    await pumpWithIdentity(
      tester,
      ActivityDetailPage(
        labRepo: _FakeLabRepo([
          {
            'date': '2026-12-01',
            'items': [
              {
                'name_norm': '超敏C反应蛋白',
                'value': 5.2,
                'value_text': '5.2',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mg/L',
                'flag': 'high',
              },
              {
                'name_norm': '血沉',
                'value': 25.0,
                'value_text': '25',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mm/h',
                'flag': 'high',
              },
              {
                'name_norm': '粪便钙卫蛋白',
                'value': 120.0,
                'value_text': '120',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'μg/g',
                'flag': 'high',
              },
            ],
          },
          {
            'date': '2026-12-20',
            'items': [
              {
                'name_norm': '超敏C反应蛋白',
                'value': 3.1,
                'value_text': '3.1',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mg/L',
                'flag': null,
              },
              {
                'name_norm': '血沉',
                'value': 10.0,
                'value_text': '10',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mm/h',
                'flag': null,
              },
              {
                'name_norm': '粪便钙卫蛋白',
                'value': 20.0,
                'value_text': '20',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'μg/g',
                'flag': null,
              },
            ],
          },
        ]),
        medRepo: _FakeMedRepo(const []),
        injRepo: _FakeInjectionRepo(const []),
        examRepo: _FakeExamRepo(const []),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('炎症三联状态灯'), findsOneWidget);
    expect(find.text('未测'), findsNothing);
    expect(find.text('偏高'), findsNothing);
    expect(find.text('正常'), findsNWidgets(3));
    expect(find.text('3.1 mg/L'), findsOneWidget);
    expect(find.text('10 mm/h'), findsOneWidget);
    expect(find.text('20 μg/g'), findsOneWidget);
    expect(find.text('2026-12-20'), findsNWidgets(3));
    expect(find.text('2026-12-01'), findsNothing);
    expect(_statusSemantics('CRP 3.1 mg/L 正常 2026-12-20'), findsOneWidget);
    expect(_statusSemantics('ESR 10 mm/h 正常 2026-12-20'), findsOneWidget);
    expect(_statusSemantics('钙卫 20 μg/g 正常 2026-12-20'), findsOneWidget);
  });

  testWidgets('S2-F1：详情页 — 无数值/缺项仍为「未测」，值与日期相应展示', (tester) async {
    await pumpWithIdentity(
      tester,
      ActivityDetailPage(
        labRepo: _FakeLabRepo([
          {
            'date': '2026-12-20',
            'items': [
              {
                'name_norm': '超敏C反应蛋白',
                'value': 3.1,
                'value_text': '3.1',
                'value_operator': null,
                'value_qualitative': 0,
                'unit': 'mg/L',
                'flag': null,
              },
              {
                'name_norm': '血沉',
                'value': null,
                'value_text': '>15',
                'value_operator': '>',
                'value_qualitative': 0,
                'unit': 'mm/h',
                'flag': null,
              },
            ],
          },
        ]),
        medRepo: _FakeMedRepo(const []),
        injRepo: _FakeInjectionRepo(const []),
        examRepo: _FakeExamRepo(const []),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('正常'), findsOneWidget);
    expect(find.text('未测'), findsNWidgets(2));
    expect(find.text('偏高'), findsNothing);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('暂无数据'), findsOneWidget);
    expect(_statusSemantics('CRP 3.1 mg/L 正常 2026-12-20'), findsOneWidget);
    expect(_statusSemantics('ESR >15 mm/h 未测 2026-12-20'), findsOneWidget);
    expect(_statusSemantics('钙卫 — 未测 暂无数据'), findsOneWidget);
  });
}
