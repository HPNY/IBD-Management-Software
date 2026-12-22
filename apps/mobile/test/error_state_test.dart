// P1-5 回归：错误态必须可见、可重试，错误文案必须经 ibdErrorMessage 单点转换。
//
// 覆盖点：
//   1. ibdErrorMessage 的四条清洗规则（前缀 / DatabaseException 包装 / 折行 / 截断）
//   2. IbdInlineError 的渲染与重试回调
//   3. IbdErrorView 既有行为不变（决策硬约束 4）

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/ui/state_views.dart';

void main() {
  group('ibdErrorMessage', () {
    test('去掉 Dart 的 Exception: 前缀', () {
      expect(ibdErrorMessage(Exception('库打不开了')), '库打不开了');
    });

    test('去掉 DatabaseException 包装，只留内部异常', () {
      final msg = ibdErrorMessage(
        'DatabaseException(SqliteException(26, file is not a database), null)',
      );
      expect(msg, isNot(contains('DatabaseException')));
      expect(msg, startsWith('SqliteException'));
      expect(msg, contains('file is not a database'));
      expect(msg, isNot(endsWith('null')));
    });

    test('多行压成单行，错误条不会被撑高', () {
      expect(
        ibdErrorMessage('第一行\n第二行\r\n第三行'),
        '第一行 第二行 第三行',
      );
    });

    test('超长截断到 120 字符 + 省略号', () {
      final msg = ibdErrorMessage('x' * 300);
      expect(msg.length, kMaxErrorMessageLength + 1);
      expect(msg.endsWith('…'), isTrue);
    });

    test('空串 / 纯空白回落「未知错误」', () {
      expect(ibdErrorMessage(''), '未知错误');
      expect(ibdErrorMessage('   '), '未知错误');
    });

    test('String 输入按原文处理，不再套 toString', () {
      expect(ibdErrorMessage('短文案'), '短文案');
    });

    test('末尾残留标点被去掉', () {
      expect(ibdErrorMessage('读取失败，'), '读取失败');
    });
  });

  group('IbdInlineError', () {
    testWidgets('渲染文案 + 重试按钮，点击触发 onRetry', (tester) async {
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: IbdInlineError(
              message: '检验记录读取失败',
              onRetry: () => retried++,
            ),
          ),
        ),
      );
      expect(find.text('检验记录读取失败'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      await tester.tap(find.text('重试'));
      expect(retried, 1);
    });

    testWidgets('onRetry 为 null 时不渲染重试按钮', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: IbdInlineError(message: '读取失败')),
        ),
      );
      expect(find.text('读取失败'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('detail 作为 tooltip 暴露原始异常，便于复制反馈', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: IbdInlineError(
              message: '读取失败',
              detail: 'DatabaseException(SqliteException(14))',
            ),
          ),
        ),
      );
      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
      expect(tooltip.message, 'DatabaseException(SqliteException(14))');
    });

    testWidgets('自定义重试文案', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: IbdInlineError(
              message: '读取失败',
              retryLabel: '重新加载',
              onRetry: null,
            ),
          ),
        ),
      );
      // onRetry 为 null 时整颗按钮都不出现，自定义文案不生效。
      expect(find.text('重新加载'), findsNothing);
    });
  });

  group('IbdErrorView 既有行为不变（决策硬约束 4）', () {
    testWidgets('标题 / 文案 / 重试三者都在', (tester) async {
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: IbdErrorView(
              title: '加载失败',
              message: '网络不可用',
              onRetry: () => retried++,
            ),
          ),
        ),
      );
      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('网络不可用'), findsOneWidget);
      await tester.tap(find.text('重试'));
      expect(retried, 1);
    });

    testWidgets('detail 折叠展示原始信息', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: IbdErrorView(message: '读取失败', detail: '原始异常文本'),
          ),
        ),
      );
      expect(find.text('原始异常文本'), findsOneWidget);
    });
  });
}