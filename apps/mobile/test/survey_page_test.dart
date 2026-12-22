import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/features/analysis/survey_page.dart';

/// 内存假件：widget 测试跑在 FakeAsync 里，真实 sqflite I/O 永远不会完成。
class _FakeSurveyRepo extends QualitySurveyRepository {
  final List<Map<String, dynamic>> rows = [];

  @override
  Future<String> save({
    required String date,
    required String kind,
    required int total,
    Map<String, dynamic>? detail,
  }) async {
    rows.add({
      'id': 's${rows.length + 1}',
      'date': date,
      'kind': kind,
      'total': total,
      'detail_json': detail == null ? null : jsonEncode(detail),
      'created_at': DateTime.now().toIso8601String(),
    });
    return 's${rows.length}';
  }

  @override
  Future<List<Map<String, dynamic>>> listAll({String? kind}) async {
    final out = [
      for (final r in rows)
        if (kind == null || r['kind'] == kind) r,
    ];
    out.sort((a, b) {
      final c = '${b['date']}'.compareTo('${a['date']}');
      return c != 0 ? c : '${b['created_at']}'.compareTo('${a['created_at']}');
    });
    return out;
  }
}

/// V13-39：量表呈现口径——默认只显示各量表最近一次，历史与 8 域趋势折叠。
void main() {
  late _FakeSurveyRepo repo;

  setUp(() {
    repo = _FakeSurveyRepo();
  });

  Future<void> seed(
    String date,
    String kind,
    int total, {
    Map<String, dynamic>? detail,
  }) {
    return repo.save(
      date: date,
      kind: kind,
      total: total,
      detail: detail ?? {'band': '测试档'},
    );
  }

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SurveyPage(repo: repo)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('默认只显示各量表最近一次，历史需展开才出现', (tester) async {
    await seed('2026-01-01', 'PHQ9', 4);
    await seed('2026-02-01', 'PHQ9', 8);
    await seed('2026-03-01', 'PHQ9', 12);
    await pumpPage(tester);

    // 历史区在长表单下方：先滚到「各量表最近一次」。
    await tester.scrollUntilVisible(find.text('各量表最近一次'), 300);
    await tester.pump();
    expect(find.text('各量表最近一次'), findsOneWidget);
    expect(find.textContaining('2026-03-01'), findsWidgets);
    // 折叠态：只有「查看全部」入口，更早记录尚未渲染。
    expect(find.text('查看全部 3 条历史'), findsOneWidget);
    expect(find.textContaining('2026-02-01'), findsNothing);

    await tester.tap(find.text('查看全部 3 条历史'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(find.textContaining('2026-01-01'), 300);
    await tester.pump();
    expect(find.textContaining('2026-02-01'), findsOneWidget);
    expect(find.textContaining('2026-01-01'), findsOneWidget);
    expect(find.text('收起历史'), findsOneWidget);
  });

  testWidgets('8 域趋势默认折叠，点按后才渲染', (tester) async {
    const domains = {
      'pf': 60,
      'rp': 50,
      'bp': 40,
      'gh': 30,
      'vt': 55,
      'sf': 65,
      're': 45,
      'mh': 35,
    };
    for (final d in ['2026-01-10', '2026-02-10']) {
      await repo.save(
        date: d,
        kind: 'SF36',
        total: 100,
        detail: {'band': '简化档', 'domains': domains, 'stdAverage': 47},
      );
    }
    await pumpPage(tester);

    // 切到 SF36 才有 8 域趋势入口。
    await tester.tap(find.text('生活质量自评').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('8 维均分'), findsNothing);
    final toggle = find.textContaining('查看 8 域趋势（近 2 次）');
    await tester.scrollUntilVisible(toggle, 300);
    await tester.pump();
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(find.textContaining('8 维均分'), 300);
    await tester.pump();
    expect(find.textContaining('8 维均分'), findsOneWidget);
  });

  testWidgets('SF-36 标签为「生活质量自评」，页面无「SF-36 得分」', (tester) async {
    await pumpPage(tester);
    expect(find.text('生活质量自评'), findsWidgets);
    expect(find.text('通用 SF-36'), findsNothing);

    await tester.tap(find.text('生活质量自评').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('SF-36 得分'), findsNothing);
    expect(find.textContaining('标准 8 维'), findsNothing);
    expect(find.textContaining('非授权简化版'), findsOneWidget);
  });
}
