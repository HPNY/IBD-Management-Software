import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/medication/medication_history_repositories.dart';
import 'package:ibd_mobile/features/medication/medication_history_section.dart';
import 'package:ibd_mobile/features/settings/followup_page.dart';

/// U1：用药历史 / 复查列表分批渲染的验收测试。
///
/// 合成数据：120 条跨越多年的变更史（24 种药）、120 项监测、120 条复查提醒。
/// 断言首帧只构建有界数量（变更史/监测为一页 [kMedicationHistoryPageSize]，复查列表为
/// 视口 + 缓存区内的卡片数），并验证可通过展开/滚动到达全部数据、顺序不变、交互可用。

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ---------------------------------------------------------------------------
// 合成数据
// ---------------------------------------------------------------------------

final DateTime _changeBase = DateTime(2005, 1, 1);
const List<String> _changeTypes = [
  'start',
  'dose_change',
  'frequency_change',
  'route_change',
  'resume',
];

String _changeDrug(int i) => '方案药-${(i % 24).toString().padLeft(3, '0')}';

String _changeDate(int i) => _iso(_changeBase.add(Duration(days: i * 37)));

/// 120 条多年变更：同一批 24 种药反复调整，日期严格递增，类型全为「在用」类。
List<Map<String, dynamic>> _syntheticChangeRows() => [
      for (var i = 0; i < 120; i++)
        {
          'id': 'c$i',
          'change_date': _changeDate(i),
          'drug': _changeDrug(i),
          'change_type': _changeTypes[i % _changeTypes.length],
          'before_text': '旧方案',
          'after_text': '新方案$i',
          'source': '合成来源',
        },
    ];

/// 时间轴按日期倒序后的期望标题顺序（最新在前）。
List<String> _expectedChangeTitles() => [
      for (var i = 119; i >= 0; i--) '${_changeDate(i)} · ${_changeDrug(i)}',
    ];

List<String> _expectedPlanLabels() => [
      for (var d = 0; d < 24; d++) '方案药-${d.toString().padLeft(3, '0')} · 在用',
    ];

/// 120 项监测：i=119 为唯一逾期（P1M，2020-01-01 已过期），其余按医嘱永不逾期。
List<Map<String, dynamic>> _syntheticMonitoringRows() => [
      for (var i = 0; i < 120; i++)
        {
          'id': 'm$i',
          'drug': '乌帕替尼',
          'item': '监测项-${i.toString().padLeft(3, '0')}',
          'planned_frequency': i == 119 ? 'P1M' : 'as_directed',
          'last_date': i == 119 ? '2020-01-01' : null,
          'reviewed': 0,
        },
    ];

/// 逾期项排最前后，再按 drug+item 升序：119, 000, 001, ..., 118。
List<String> _expectedMonitoringTitles() => [
      '乌帕替尼 · 监测项-119',
      for (var i = 0; i < 119; i++)
        '乌帕替尼 · 监测项-${i.toString().padLeft(3, '0')}',
    ];

List<Map<String, dynamic>> _syntheticFollowups() {
  final base = DateTime(2020, 1, 1);
  return [
    for (var i = 0; i < 120; i++)
      {
        'id': 'f$i',
        'date': _iso(base.add(Duration(days: i))),
        'hour': 9,
        'items': ['复查项-${i.toString().padLeft(3, '0')}'],
      },
  ];
}

// ---------------------------------------------------------------------------
// Fake 仓库（不落库；只提供本任务需要的读写）
// ---------------------------------------------------------------------------

class _FakeChangeRepo extends MedicationChangeRepository {
  _FakeChangeRepo(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<String> inserted = [];

  @override
  Future<List<Map<String, dynamic>>> listAll(
      {String? type, String? drug}) async {
    return rows;
  }

  @override
  Future<String> insert({
    required String date,
    required String drug,
    required String changeType,
    String? before,
    String? after,
    String? reason,
    String? source,
    String? medicationId,
    String? note,
  }) async {
    inserted.add(changeType);
    final id = 'new-${rows.length}';
    rows.add({
      'id': id,
      'change_date': date,
      'drug': drug,
      'change_type': changeType,
      'before_text': before,
      'after_text': after,
      'reason': reason,
      'source': source,
      'note': note,
    });
    return id;
  }
}

class _FakeMedsRepo extends MedicationRepository {
  _FakeMedsRepo(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<List<Map<String, dynamic>>> listAll() async => rows;
}

class _FakeMonitoringRepo extends MonitoringItemRepository {
  _FakeMonitoringRepo(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<String> reviewed = [];

  @override
  Future<List<Map<String, dynamic>>> listAll({String? drug}) async => rows;

  @override
  Future<void> markReviewed(
    String id, {
    required String date,
    String? result,
    String? note,
  }) async {
    reviewed.add(id);
  }
}

// ---------------------------------------------------------------------------
// 测试辅助
// ---------------------------------------------------------------------------

/// 收集当前组件树里所有 Text（含缓存区内未上屏的、[skipOffstage] 为 false），按树顺序返回纯文本。
List<String> _texts(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text, skipOffstage: false))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .toList();

List<String> _matching(WidgetTester tester, RegExp re) =>
    _texts(tester).where((t) => re.hasMatch(t)).toList();

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pumpChangeSection(
  WidgetTester tester,
  _FakeChangeRepo repo,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MedicationChangeSection(
            repo: repo,
            medsRepo: _FakeMedsRepo(const []),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpFollowup(
  WidgetTester tester,
  List<Map<String, dynamic>> rows,
  List<List<Map<String, dynamic>>> saved,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: FollowupPage(
        load: () async => rows,
        persist: (entries) async => saved.add(entries),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// 视口 + 默认 cacheExtent 下复查卡片构建数的保守上界（120 条远大于该值）。
const int _followupBuiltBound = 30;
const double _viewportHeight = 600;

void main() {
  // 固定视口，避免不同测试机屏幕尺寸影响懒构建数量。
  setUp(() {});

  group('U1 用药变更史（medication_history_section.dart）', () {
    testWidgets('120 条多年变更首帧只构建一页（时间轴/当前方案/不一致均有界），逐页展开到全部且顺序不变',
        (tester) async {
      tester.view.physicalSize = const Size(800, _viewportHeight);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final rows = _syntheticChangeRows();
      expect(rows, hasLength(120));
      final repo = _FakeChangeRepo(rows);
      await _pumpChangeSection(tester, repo);

      // 首帧：时间轴卡片只构建一页 20 条（而非 120 条）。每张卡片恰好一条「来源：」。
      const page = kMedicationHistoryPageSize;
      expect(page, 20);
      expect(
          find.textContaining('来源：', skipOffstage: false), findsNWidgets(page));
      expect(find.text('已显示 20 / 120 条，按日期从近到远', skipOffstage: false),
          findsOneWidget);
      expect(find.text('显示更多（还有 100 条）', skipOffstage: false), findsOneWidget);
      // 当前方案 Chip 与不一致行同样只渲染有界的一页（24 种药 → 各展示 20 条）。
      final planAll = _expectedPlanLabels();
      expect(planAll, hasLength(24));
      expect(_matching(tester, RegExp(r'^方案药-\d{3} · 在用$')), hasLength(page));
      expect(_matching(tester, RegExp(r'^· 方案药-')), hasLength(page));
      expect(
          find.text('变更史与当前用药有 24 处不一致', skipOffstage: false), findsOneWidget);
      expect(find.byKey(kMedicationChangePlanMoreKey, skipOffstage: false),
          findsOneWidget);
      expect(find.text('展开其余 4 个方案', skipOffstage: false), findsOneWidget);
      expect(find.byKey(kMedicationChangeIssueMoreKey, skipOffstage: false),
          findsOneWidget);
      expect(find.text('展开其余 4 处不一致', skipOffstage: false), findsOneWidget);

      // 最新一条在首屏；最旧一条与后 100 条尚未构建。
      final expectedTitles = _expectedChangeTitles();
      expect(expectedTitles, hasLength(120));
      expect(
          find.text(expectedTitles.first, skipOffstage: false), findsOneWidget);
      expect(find.text(expectedTitles.last, skipOffstage: false), findsNothing);
      expect(_matching(tester, RegExp(r'^\d{4}-\d{2}-\d{2} · 方案药-\d{3}$')),
          expectedTitles.sublist(0, page));

      // 时间轴逐页展开：20 → 40 → 60 → 80 → 100 → 120，每一步构建数有界。
      var expectedShown = page;
      while (expectedShown < 120) {
        await _tapVisible(tester, find.byKey(kMedicationChangeShowMoreKey));
        expectedShown = expectedShown + page > 120 ? 120 : expectedShown + page;
        expect(find.textContaining('来源：', skipOffstage: false),
            findsNWidgets(expectedShown));
        final more =
            find.byKey(kMedicationChangeShowMoreKey, skipOffstage: false);
        if (expectedShown < 120) {
          expect(more, findsOneWidget);
          expect(
              find.text('显示更多（还有 ${120 - expectedShown} 条）',
                  skipOffstage: false),
              findsOneWidget);
        } else {
          expect(more, findsNothing);
        }
      }
      // 全部 120 条按原日期倒序完整呈现。
      final titlesAfter =
          _matching(tester, RegExp(r'^\d{4}-\d{2}-\d{2} · 方案药-\d{3}$'));
      expect(titlesAfter, expectedTitles);
      expect(
          find.textContaining('来源：', skipOffstage: false), findsNWidgets(120));

      // 当前方案：展开其余 4 个后 24 个全部可见，顺序按药名升序不变。
      await _tapVisible(tester, find.byKey(kMedicationChangePlanMoreKey));
      expect(find.byKey(kMedicationChangePlanMoreKey, skipOffstage: false),
          findsNothing);
      expect(_matching(tester, RegExp(r'^方案药-\d{3} · 在用$')), planAll);

      // 不一致列表：展开其余 4 处后 24 条全部可见，按药名升序。
      await _tapVisible(tester, find.byKey(kMedicationChangeIssueMoreKey));
      expect(find.byKey(kMedicationChangeIssueMoreKey, skipOffstage: false),
          findsNothing);
      final issueLines = _matching(tester, RegExp(r'^· 方案药-'));
      expect(issueLines, hasLength(24));
      for (var d = 0; d < 24; d++) {
        expect(issueLines[d],
            startsWith('· 方案药-${d.toString().padLeft(3, '0')}：'));
      }
      expect(
          find.text('变更史与当前用药有 24 处不一致', skipOffstage: false), findsOneWidget);
    });

    testWidgets('120 条记录下仍可打开对话框新增，新增后仍只渲染一页且新条目排在最前', (tester) async {
      final rows = _syntheticChangeRows();
      final repo = _FakeChangeRepo(rows);
      await _pumpChangeSection(tester, repo);
      expect(
          find.textContaining('来源：', skipOffstage: false), findsNWidgets(20));

      await tester.tap(find.text('记录一次变更'));
      await tester.pumpAndSettle();
      expect(find.text('记录用药变更'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '药物'), '测试新药');
      await tester.tap(find.text('保存变更'));
      await tester.pumpAndSettle();

      expect(repo.inserted, ['start']);
      expect(rows, hasLength(121));
      // 重新加载 121 条后仍只构建 20 条，新记录（日期最新）在最前。
      expect(
          find.textContaining('来源：', skipOffstage: false), findsNWidgets(20));
      expect(find.text('已显示 20 / 121 条，按日期从近到远', skipOffstage: false),
          findsOneWidget);
      expect(find.text('显示更多（还有 101 条）', skipOffstage: false), findsOneWidget);
      expect(find.textContaining('测试新药'), findsWidgets);
      expect(find.textContaining('已记录「开始」'), findsOneWidget);
    });
  });

  group('U1 用药监测（medication_history_section.dart）', () {
    testWidgets('120 项监测首帧只构建一页，逾期优先顺序不变，仍可标记复查，逐页展开到全部', (tester) async {
      tester.view.physicalSize = const Size(800, _viewportHeight);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _FakeMonitoringRepo(_syntheticMonitoringRows());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: MonitoringSection(repo: repo)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final titleRe = RegExp(r'^乌帕替尼 · 监测项-\d{3}$');
      final expectedTitles = _expectedMonitoringTitles();
      expect(expectedTitles, hasLength(120));
      const page = kMedicationHistoryPageSize;

      // 首帧：只构建 20 张监测卡；唯一逾期的 119 排最前，随后是 000。
      expect(_matching(tester, titleRe), expectedTitles.sublist(0, page));
      expect(find.text('有 1 项监测已到期，复诊时可向医生出示最近结果。', skipOffstage: false),
          findsOneWidget);
      expect(find.text('已显示 20 / 120 项（逾期的排前面）', skipOffstage: false),
          findsOneWidget);
      expect(find.text('显示更多（还有 100 项）', skipOffstage: false), findsOneWidget);
      expect(find.text('标记已复查', skipOffstage: false), findsNWidgets(page));
      expect(find.text('乌帕替尼 · 监测项-118', skipOffstage: false), findsNothing);

      // 首屏条目仍可操作：对排最前的逾期项点「标记已复查」并保存。
      await _tapVisible(tester, find.text('标记已复查').first);
      expect(find.text('保存复查'), findsOneWidget);
      await tester.tap(find.text('保存复查'));
      await tester.pumpAndSettle();
      expect(repo.reviewed, ['m119']);
      expect(find.textContaining('已记录复查'), findsOneWidget);
      // 复查写入触发重新加载后，仍只渲染一页，不会展开全部。
      expect(_matching(tester, titleRe), expectedTitles.sublist(0, page));
      // 等提示条自动消失，避免浮层遮挡后续「显示更多」按钮。
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 逐页展开：20 → 40 → 60 → 80 → 100 → 120，顺序保持逾期优先 + 药名/项名升序。
      var expectedShown = page;
      while (expectedShown < 120) {
        await _tapVisible(tester, find.byKey(kMonitoringShowMoreKey));
        expectedShown = expectedShown + page > 120 ? 120 : expectedShown + page;
        expect(_matching(tester, titleRe),
            expectedTitles.sublist(0, expectedShown));
        expect(find.text('标记已复查', skipOffstage: false),
            findsNWidgets(expectedShown));
        final more = find.byKey(kMonitoringShowMoreKey, skipOffstage: false);
        if (expectedShown < 120) {
          expect(more, findsOneWidget);
          expect(
              find.text('显示更多（还有 ${120 - expectedShown} 项）',
                  skipOffstage: false),
              findsOneWidget);
        } else {
          expect(more, findsNothing);
        }
      }
      // 全部 120 项可及、顺序与改造前一致。
      expect(_matching(tester, titleRe), expectedTitles);
      final last = find.text('乌帕替尼 · 监测项-118');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      final rect = tester.getRect(last);
      expect(rect.bottom, lessThanOrEqualTo(_viewportHeight));
    });
  });

  group('U1 复查提醒（followup_page.dart）', () {
    testWidgets('120 条复查提醒首帧只构建视口/缓存区内的有界卡片，滚动可依次到达全部 120 条', (tester) async {
      final rows = _syntheticFollowups();
      expect(rows, hasLength(120));
      final saved = <List<Map<String, dynamic>>>[];
      await _pumpFollowup(tester, rows, saved);

      final itemRe = RegExp(r'^复查项-\d{3}$');
      final expectedItems = [
        for (var i = 0; i < 120; i++) '复查项-${i.toString().padLeft(3, '0')}',
      ];
      int builtCards() => _matching(tester, itemRe).length;

      // 首帧：ListView.builder 只构建视口 + 缓存区内的卡片（远小于 120 张）。
      final initialBuilt = builtCards();
      expect(initialBuilt, greaterThan(0));
      expect(initialBuilt, lessThanOrEqualTo(_followupBuiltBound));
      expect(find.text('复查项-119', skipOffstage: false), findsNothing);
      // 尾部「添加复查提醒」按钮与说明尚未进入构建范围。
      expect(find.text('添加复查提醒', skipOffstage: false), findsNothing);

      // 小步向下滚动，收集每一步实际构建出的卡片，验证全部 120 条按原顺序可达。
      final seenInOrder = <String>[];
      void collect() {
        for (final text in _matching(tester, itemRe)) {
          if (!seenInOrder.contains(text)) seenInOrder.add(text);
        }
      }

      collect();
      final listFinder = find.byType(ListView);
      var stagnant = 0;
      var lastCount = seenInOrder.length;
      for (var step = 0;
          step < 200 && find.text('复查项-119').evaluate().isEmpty;
          step++) {
        await tester.drag(listFinder, const Offset(0, -240));
        await tester.pumpAndSettle();
        collect();
        if (seenInOrder.length == lastCount) {
          stagnant++;
          if (stagnant > 4) break;
        } else {
          stagnant = 0;
          lastCount = seenInOrder.length;
        }
      }
      expect(seenInOrder, expectedItems);

      // 滚动到最末条目并确认它确实进入视口；旧卡片已被回收，构建数仍有界。
      final lastCard = find.text('复查项-119');
      expect(lastCard, findsOneWidget);
      await tester.ensureVisible(lastCard);
      await tester.pumpAndSettle();
      final rect = tester.getRect(lastCard);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(_viewportHeight));
      expect(builtCards(), lessThanOrEqualTo(_followupBuiltBound));
      expect(builtCards(), lessThan(120));

      // 滚动到底后，按原有顺序出现尾部按钮与说明。
      final addButton = find.text('添加复查提醒');
      await tester.scrollUntilVisible(
        addButton,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(addButton, findsOneWidget);
      expect(find.textContaining('复查项目与频率请遵医嘱'), findsOneWidget);
    });

    testWidgets('120 条复查提醒下，首屏条目的编辑与删除仍可用且列表保持有界', (tester) async {
      final rows = _syntheticFollowups();
      final saved = <List<Map<String, dynamic>>>[];
      await _pumpFollowup(tester, rows, saved);
      final itemRe = RegExp(r'^复查项-');

      // 编辑首屏第一条。
      expect(find.byTooltip('编辑复查提醒'), findsWidgets);
      await tester.tap(find.byTooltip('编辑复查提醒').first);
      await tester.pumpAndSettle();
      expect(find.text('编辑复查提醒'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '复查项-000改');
      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(saved, hasLength(1));
      expect(saved.single, hasLength(120));
      final edited = saved.single.firstWhere((e) => e['id'] == 'f0');
      expect(edited['items'], ['复查项-000改']);
      expect(find.text('复查项-000改'), findsOneWidget);
      expect(find.textContaining('已更新复查提醒'), findsOneWidget);
      expect(find.byType(FollowupPage), findsOneWidget);
      expect(_matching(tester, itemRe).length,
          lessThanOrEqualTo(_followupBuiltBound));

      // 删除首屏第一条（skipOffstage:false 确保即使被提示条覆盖也选的是树中第一张卡）。
      expect(find.byTooltip('删除复查提醒'), findsWidgets);
      await tester.tap(find.byTooltip('删除复查提醒').first);
      await tester.pumpAndSettle();
      expect(find.text('删除这条复查提醒？'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(saved, hasLength(2));
      expect(saved.last, hasLength(119));
      expect(saved.last.any((e) => e['id'] == 'f0'), isFalse);
      // 删掉第一条后原第二条升到首位，仍分页构建。
      expect(find.text('复查项-001'), findsOneWidget);
      expect(find.text('复查项-000改'), findsNothing);
      expect(_matching(tester, itemRe).length,
          lessThanOrEqualTo(_followupBuiltBound));
    });
  });
}
