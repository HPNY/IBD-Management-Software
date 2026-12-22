import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/flare/flare_repository.dart';
import 'package:ibd_mobile/core/flare/flare_service.dart';
import 'package:ibd_mobile/core/ui/theme.dart';
import 'package:ibd_mobile/features/analysis/flare_page.dart';

class _FakeFlareService extends FlareService {
  _FakeFlareService(this.result);

  final FlareResult result;
  int calls = 0;

  @override
  Future<FlareResult> assess() async {
    calls++;
    return result;
  }
}

class _FakeFlareRepo extends FlareAssessmentRepository {
  _FakeFlareRepo();

  final List<FlareAssessment> items = [];
  bool failInsert = false;

  @override
  Future<String> insert({
    required String level,
    required String headline,
    required List<String> reasons,
    required String advice,
    DateTime? at,
  }) async {
    if (failInsert) throw Exception('db locked');
    final id = 'a${items.length + 1}';
    items.insert(
      0,
      FlareAssessment(
        id: id,
        assessedAt: (at ?? DateTime.now()).toIso8601String(),
        level: level,
        headline: headline,
        reasons: reasons,
        advice: advice,
      ),
    );
    return id;
  }

  @override
  Future<List<FlareAssessment>> listAll({int limit = 20}) async =>
      items.take(limit).toList();
}

FlareResult _red() => FlareResult(
      level: FlareLevel.red,
      headline: '警告 · 请尽快联系医生/就医',
      reasons: const ['出现便血（日记/排便）', '腹痛 ≥8 分'],
      advice: '请携带就诊摘要与检验数据，按需急诊/门诊。本应用不替代医生。',
    );

Future<void> _pump(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(theme: buildIbdTheme(), home: page));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('R14-11：评估后落库，摘要可复制', (tester) async {
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final service = _FakeFlareService(_red());
    final repo = _FakeFlareRepo();
    String? copied;
    final page = FlarePage(
      service: service,
      repo: repo,
      now: () => DateTime(2026, 12, 22, 14, 5),
      copy: (text) async => copied = text,
      share: (text) async {},
    );
    await _pump(tester, page);

    expect(service.calls, 1);
    expect(repo.items, hasLength(1));
    expect(repo.items.single.level, 'red');
    expect(repo.items.single.reasons, hasLength(2));

    final copyBtn = find.text('复制摘要');
    await tester.scrollUntilVisible(copyBtn, 300);
    await tester.ensureVisible(copyBtn);
    await tester.pump();
    await tester.tap(copyBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(copied, isNotNull);
    expect(copied, contains('级别：警告'));
    expect(copied, contains('1. 出现便血（日记/排便）'));
    expect(find.textContaining('摘要已复制'), findsOneWidget);

    final history = find.text('评估记录（近 1 次）');
    await tester.scrollUntilVisible(history, 300);
    expect(history, findsOneWidget);
    expect(find.textContaining('12-22 14:05 · 警告 · 2 条依据'), findsOneWidget);
  });

  testWidgets('R14-11：落库失败只提示，不影响本次评估展示', (tester) async {
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _FakeFlareRepo()..failInsert = true;
    await _pump(
      tester,
      FlarePage(
        service: _FakeFlareService(_red()),
        repo: repo,
        now: () => DateTime(2026, 12, 22, 14, 5),
        copy: (text) async {},
        share: (text) async {},
      ),
    );

    expect(find.textContaining('未能写入本机记录'), findsOneWidget);
    expect(find.text('评估记录（近 1 次）'), findsNothing);
    expect(find.text('重新评估'), findsOneWidget);
  });
}
