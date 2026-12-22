import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可用性偏好：大字体 / 简洁模式（PRD 4.4）。
class AccessibilityPrefs extends ChangeNotifier {
  static const _kLargeFont = 'ibd_large_font';
  static const _kSimpleMode = 'ibd_simple_mode';

  bool _largeFont = false;
  bool _simpleMode = false;

  bool get largeFont => _largeFont;
  bool get simpleMode => _simpleMode;

  /// 字体缩放：大字体 1.25×
  double get textScale => _largeFont ? 1.25 : 1.0;

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    _largeFont = sp.getBool(_kLargeFont) ?? false;
    _simpleMode = sp.getBool(_kSimpleMode) ?? false;
    notifyListeners();
  }

  Future<void> setLargeFont(bool v) async {
    _largeFont = v;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kLargeFont, v);
    notifyListeners();
  }

  Future<void> setSimpleMode(bool v) async {
    _simpleMode = v;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kSimpleMode, v);
    notifyListeners();
  }
}

/// 应用内字体放大的上限（P1-1 裁定 4）。
///
/// 1.25× 应用倍率 × 系统最大 2.0× 会得到 2.5×，设置页这类密集页面必然溢出；
/// 2.0× 是「尊重系统无障碍设置」与「页面仍可用」的折中。
const double kMaxTextScale = 2.0;

/// 应用内字体放大的下限：不缩小系统字号。
const double kMinTextScale = 1.0;

/// 反推系统缩放等效倍率时使用的基准字号（Material 正文 14sp）。
const double _kReferenceFontSize = 14.0;

/// 把应用倍率叠加在系统缩放之上（P1-1 裁定 3）。
///
/// 组合语义是「先按应用倍率放大字号，再交给系统缩放处理」，因此非线性系统
/// 缩放（Android 14+ 的 FontScaleConverter）不会被退化成线性近似。
///
/// 有效倍率按 [kMinTextScale, kMaxTextScale] 夹紧，见 [kMaxTextScale]。
class ComposedTextScaler extends TextScaler {
  const ComposedTextScaler(this.system, this.appScale);

  /// 系统下发的缩放（可能线性，也可能非线性）。
  final TextScaler system;

  /// 已经按上下限夹紧后的应用倍率。
  final double appScale;

  @override
  double scale(double fontSize) => system.scale(fontSize * appScale);

  @override
  double get textScaleFactor => system.scale(appScale);

  @override
  TextScaler clamp({
    double minScaleFactor = 0,
    double maxScaleFactor = double.infinity,
  }) =>
      ComposedTextScaler(system, appScale.clamp(minScaleFactor, maxScaleFactor));

  @override
  bool operator ==(Object other) =>
      other is ComposedTextScaler &&
      other.system == system &&
      other.appScale == appScale;

  @override
  int get hashCode => Object.hash(system, appScale);

  @override
  String toString() => 'composed(system=$system, app=${appScale}x)';
}

/// 组合系统缩放与应用倍率。
///
/// 有效倍率等于系统缩放本身时直接返回 [systemScaler]，不额外包一层，
/// 文本不会因此重建。
TextScaler composeTextScaler(TextScaler systemScaler, double appScale) {
  // 用 14sp（Material 正文基准字号）反推系统缩放的等效倍率。
  // 不能用 scale(1.0)：非线性系统缩放对 1sp 的放大是固定的 +N，
  // 反推出来的「倍率」会是 4.0 这种没有意义的数。
  final base = systemScaler.scale(_kReferenceFontSize) / _kReferenceFontSize;
  final safeBase = base > 0 && base.isFinite ? base : 1.0;
  final target = (safeBase * appScale).clamp(kMinTextScale, kMaxTextScale);
  final effective = target / safeBase;
  if (effective == 1.0) return systemScaler;
  return ComposedTextScaler(systemScaler, effective);
}
