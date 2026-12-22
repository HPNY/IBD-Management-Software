// P1-1 回归：应用大字体倍率必须与系统缩放「相乘」，而不是整体替换。
//
// 覆盖点：
//   1. 相乘语义（系统 1.5× × 应用 1.25× = 1.875×）
//   2. 应用关闭时不改变系统缩放（返回同一实例，文本不重建）
//   3. 上限夹紧（系统 2.0× × 应用 1.25× 仍为 2.0×）
//   4. 非线性系统缩放不被退化成线性近似（P1-1 裁定 3）
//   5. ComposedTextScaler.clamp / == / hashCode

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/ui/accessibility.dart';

/// 模拟 Android 14+ 的非线性字体缩放：字号越大，增幅越小。
class _NonLinearScaler extends TextScaler {
  const _NonLinearScaler();

  @override
  double scale(double fontSize) {
    // 12sp -> 15sp，24sp -> 27sp，放大比例随字号递减。
    return fontSize + (fontSize <= 16 ? 3 : 1.5);
  }

  @override
  double get textScaleFactor => 1.2;
}

void main() {
  group('composeTextScaler', () {
    test('系统 1.5× × 应用 1.25× = 1.875×', () {
      final s = composeTextScaler(const TextScaler.linear(1.5), 1.25);
      expect(s.scale(10), closeTo(18.75, 1e-9));
      expect(s.scale(13), closeTo(24.375, 1e-9));
      expect(s.textScaleFactor, closeTo(1.875, 1e-9));
    });

    test('系统 1.3× × 应用 1.0× = 1.3×（应用关闭不改变系统缩放）', () {
      final s = composeTextScaler(const TextScaler.linear(1.3), 1.0);
      expect(s.scale(12), closeTo(15.6, 1e-9));
      expect(s.textScaleFactor, closeTo(1.3, 1e-9));
    });

    test('应用关闭时返回系统实例本身，文本不因此重建', () {
      const system = TextScaler.linear(1.3);
      expect(composeTextScaler(system, 1.0), same(system));
      expect(composeTextScaler(TextScaler.noScaling, 1.0), same(TextScaler.noScaling));
    });

    test('系统 1.0× × 应用 1.25× = 1.25×', () {
      final s = composeTextScaler(TextScaler.noScaling, 1.25);
      expect(s.scale(13), closeTo(16.25, 1e-9));
    });

    test('上限夹紧：系统 2.0× × 应用 1.25× 仍是 2.0×', () {
      final s = composeTextScaler(const TextScaler.linear(2.0), 1.25);
      expect(s.scale(10), closeTo(20.0, 1e-9));
      expect(s.textScaleFactor, closeTo(2.0, 1e-9));
    });

    test('下限夹紧：系统 1.0× × 应用 0.5× 不会缩小到 0.5×', () {
      final s = composeTextScaler(TextScaler.noScaling, 0.5);
      expect(s.scale(10), closeTo(10.0, 1e-9));
    });

    test('非线性系统缩放被精确保留（不退化线性近似）', () {
      const system = _NonLinearScaler();
      final s = composeTextScaler(system, 1.25);
      // 12sp × 1.25 = 15sp，再交给非线性系统处理 → 18sp。
      expect(s.scale(12), closeTo(system.scale(15), 1e-9));
      expect(s.scale(12), closeTo(18.0, 1e-9));
      // 24sp × 1.25 = 30sp → 31.5sp。
      expect(s.scale(24), closeTo(31.5, 1e-9));
      // 如果是线性近似，12sp 会得到 15sp，断言会失败。
      expect(s.scale(12), isNot(closeTo(15.0, 1e-9)));
    });

    test('应用关闭时非线性系统缩放原样返回', () {
      const system = _NonLinearScaler();
      final s = composeTextScaler(system, 1.0);
      expect(s, same(system));
      expect(s.scale(12), closeTo(15.0, 1e-9));
    });

    test('极端系统缩放（5×）被夹到 2.0× 上限', () {
      final s = composeTextScaler(const TextScaler.linear(5.0), 1.25);
      expect(s.scale(10), closeTo(20.0, 1e-9));
    });
  });

  group('ComposedTextScaler', () {
    test('clamp 收紧应用倍率', () {
      final s = composeTextScaler(TextScaler.noScaling, 1.25);
      final clamped = s.clamp(minScaleFactor: 0, maxScaleFactor: 1.1);
      expect(clamped.scale(10), closeTo(11.0, 1e-9));
    });

    test('== / hashCode 按 (system, appScale) 判定', () {
      final a = composeTextScaler(const TextScaler.linear(1.3), 1.25);
      final b = composeTextScaler(const TextScaler.linear(1.3), 1.25);
      final c = composeTextScaler(const TextScaler.linear(1.4), 1.25);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });

    test('kMaxTextScale 与 kMinTextScale 为约定值', () {
      expect(kMaxTextScale, 2.0);
      expect(kMinTextScale, 1.0);
    });
  });
}