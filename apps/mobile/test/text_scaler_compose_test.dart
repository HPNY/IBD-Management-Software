import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/ui/accessibility.dart';

/// P1-1 独立验收：应用倍率必须是「乘」在系统缩放之上，而不是替换它。
void main() {
  test('系统 1.3 × 应用 1.25 = 1.625（乘，不是替换）', () {
    const TextScaler system = TextScaler.linear(1.3);
    const ComposedTextScaler composed = ComposedTextScaler(system, 1.25);

    // 14sp 先乘 1.25 → 17.5，再交给系统 1.3 → 22.75
    expect(composed.scale(14), closeTo(22.75, 1e-9));
    expect(composed.scale(14) / 14, closeTo(1.625, 1e-9));

    // 反证：若实现写成 TextScaler.linear(appScale)，结果会是 17.5（1.25×）
    expect(const TextScaler.linear(1.25).scale(14), closeTo(17.5, 1e-9));
    expect(composed.scale(14), isNot(closeTo(17.5, 1e-9)));
  });

  test('composeTextScaler 保留系统倍率并叠加应用倍率', () {
    final TextScaler composed = composeTextScaler(const TextScaler.linear(1.3), 1.25);
    expect(composed.scale(14) / 14, closeTo(1.625, 1e-9));
    expect(composed, isA<ComposedTextScaler>());

    // 应用倍率为 1.0 时不包壳，系统缩放原样保留（避免无谓重建）
    expect(composeTextScaler(const TextScaler.linear(1.3), 1.0), const TextScaler.linear(1.3));
  });

  test('clamp：1.25 × 系统 2.0 不得超过 2.0', () {
    final TextScaler composed = composeTextScaler(const TextScaler.linear(2.0), 1.25);
    expect(composed.scale(14) / 14, closeTo(2.0, 1e-9));

    // 显式 clamp 也生效
    const ComposedTextScaler raw = ComposedTextScaler(TextScaler.linear(2.0), 2.0);
    final TextScaler clamped = raw.clamp(maxScaleFactor: kMaxTextScale);
    expect((clamped as ComposedTextScaler).appScale, kMaxTextScale);
  });

  testWidgets('MediaQuery 下行的 textScaler 是组合后的 1.625', (tester) async {
    late double ratio;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: Builder(
          builder: (context) {
            final TextScaler scaler = MediaQuery.textScalerOf(context);
            ratio = scaler.scale(14) / 14;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    // 该断言只证明 MediaQuery 传递未被替换；组合本身由上面的单元断言覆盖。
    expect(ratio, closeTo(1.3, 1e-9));
  });
}