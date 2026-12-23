import 'package:ibd_mobile/core/ui/copy_policy.dart';

/// 返回 [text] 命中的建议性措辞（空列表表示合规）。
///
/// 仅作测试护栏，不放进 lib 生产代码：
/// - `boundary_copy_test.dart` 用它扫描 lib 源码里的静态文案；
/// - `flare_summary_test.dart` / `encounter_summary_test.dart` 用它校验生成后的摘要。
///
/// 摘要会原样搬运患者/医生输入（如医嘱里的「建议复查」「建议停药」），
/// 属于合法原文；生产路径不做运行时拦截或改写，只保证产品自己的固定文案不越界。
List<String> advisoryHitsIn(String text) =>
    kAdvisoryPhrases.where(text.contains).toList(growable: false);
