import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/features/symptom/symptom_backfill_page.dart';
import 'package:ibd_mobile/features/symptom/widgets/checkin_sections.dart';

/// P1-2：补录页从「只能填 4 项」扩到 9 个分区 25 个字段。
///
/// 关键断言不是「控件变多了」，而是**只写触碰过的列**——
/// 补录绝不能把当天已有的腹痛、排便、睡眠记录清成 NULL。
class _FakeSymptomRepo extends SymptomRepository {
  _FakeSymptomRepo({this.row});

  Map<String, dynamic>? row;
  final List<Map<String, Object?>> patches = [];

  @override
  Future<Map<String, dynamic>?> getByDate(String date) async => row;

  @override
  Future<void> upsertPatch({
    required String date,
    required Map<String, Object?> patch,
  }) async {
    patches.add({'date': date, ...patch});
  }
}

void main() {
  Future<_FakeSymptomRepo> pump(
    WidgetTester tester, {
    Map<String, dynamic>? row,
  }) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repo = _FakeSymptomRepo(row: row);
    await tester.pumpWidget(
      MaterialApp(home: SymptomBackfillPage(repo: repo)),
    );
    await tester.pump();
    await tester.pump();
    return repo;
  }

  /// 补录页 9 个分区平铺后远超视口，`ListView` 懒加载，
  /// 视口外的控件根本没被 build，必须先滚到它。
  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 400,
    );
    await tester.pump();
  }

  Future<void> tapSave(WidgetTester tester) async {
    await scrollTo(tester, find.text('保存补录'));
    await tester.tap(find.text('保存补录'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('9 个数据分区全部渲染', (tester) async {
    await pump(tester);

    const titles = [
      '腹痛',
      '排便次数',
      '腹泻次数',
      'Bristol 粪便量表',
      '排便细项',
      '其他症状',
      '体重与体温',
      '睡眠与压力',
      '整体感受',
    ];
    for (final t in titles) {
      await scrollTo(tester, find.text(t));
      expect(find.text(t), findsOneWidget, reason: '缺少分区：$t');
    }
  });

  testWidgets('只点「便血 → 无」保存，补丁只带 date 与 bloody_stool', (tester) async {
    final repo = await pump(tester);

    await scrollTo(tester, find.text('便血'));
    final bloodSection = find.ancestor(
      of: find.text('便血'),
      matching: find.byType(CheckinSectionCard),
    );
    await tester.tap(
      find.descendant(of: bloodSection, matching: find.text('无')),
    );
    await tester.pump();

    await tapSave(tester);

    expect(repo.patches, hasLength(1));
    expect(
      repo.patches.single.keys.toSet(),
      {'date', 'bloody_stool'},
      reason: '没碰过的分区一列都不能进补丁',
    );
    expect(repo.patches.single['bloody_stool'], 'none');
  });

  testWidgets('当天已有记录时，什么都不碰直接保存不会清空任何字段', (tester) async {
    final repo = await pump(
      tester,
      row: {
        'id': 'r1',
        'date': '2026-12-20',
        'pain_level': 6,
        'bowel_count': 3,
        'stool_type': 4,
        'bloody_stool': 'trace',
        'bloating': 4,
        'sleep_hours': 6.5,
        'sleep_quality': 2,
        'weight_kg': 60.0,
        'fever_c': 36.8,
        'flare_flag': 1,
        'nocturnal_symptom': 0,
      },
    );

    // 打开页面（fromRow 预填）后不碰任何控件直接保存。
    await tapSave(tester);

    expect(repo.patches, hasLength(1));
    expect(
      repo.patches.single.keys.toSet(),
      {'date'},
      reason: '补录不是整行 replace，未触碰的列必须保持原值',
    );
  });
}
