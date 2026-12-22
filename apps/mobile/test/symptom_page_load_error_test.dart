import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/features/symptom/symptom_page.dart';

import 'fake_ibd_repos.dart';

/// P0-3：前 N 次读今日打卡必抛，之后恢复正常，用于验证「错误态 → 重试 → 恢复」。
class _FlakySymptomRepository extends FakeSymptomRepository {
  _FlakySymptomRepository(super.store, this.failuresLeft);

  int failuresLeft;

  @override
  Future<Map<String, dynamic>?> getByDate(String date) async {
    if (failuresLeft > 0) {
      failuresLeft--;
      throw StateError('模拟数据库读取失败（测试注入）');
    }
    return super.getByDate(date);
  }
}

Future<void> _pumpPage(WidgetTester tester, SymptomRepository symptoms, BathroomRepository bathroom) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SymptomPage(
        embedded: true,
        symptomRepo: symptoms,
        bathroomRepo: bathroom,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('读取失败：显示错误态与重试入口，保存条与表单都不渲染', (tester) async {
    final store = InMemoryIbdStore();
    await _pumpPage(
      tester,
      _FlakySymptomRepository(store, 1),
      FakeBathroomRepository(store),
    );

    expect(find.text('今日打卡读取失败'), findsOneWidget);
    expect(find.text('无法读取本机打卡数据，暂时不能填写。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    // 保存条必须隐藏：upsert 是整行 replace，空壳表单保存会覆盖当天真实记录。
    expect(find.text('保存今日打卡'), findsNothing);
    expect(find.text('已保存到本机'), findsNothing);
    // 表单本身也不得渲染，否则用户会在看不到的表单上误操作。
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('点重试：错误态清空并渲染表单与保存条', (tester) async {
    final store = InMemoryIbdStore();
    await _pumpPage(
      tester,
      _FlakySymptomRepository(store, 1),
      FakeBathroomRepository(store),
    );
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    // _loadError 必须在重试开始时就清空，否则重试成功也仍停在错误页。
    expect(find.text('今日打卡读取失败'), findsNothing);
    expect(find.text('重试'), findsNothing);
    expect(find.byType(Slider), findsWidgets);
    expect(find.text('保存今日打卡'), findsOneWidget);
  });

  testWidgets('重试仍失败：继续停留在错误态，不白屏', (tester) async {
    final store = InMemoryIbdStore();
    await _pumpPage(
      tester,
      _FlakySymptomRepository(store, 5),
      FakeBathroomRepository(store),
    );

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('今日打卡读取失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('保存今日打卡'), findsNothing);
  });
}