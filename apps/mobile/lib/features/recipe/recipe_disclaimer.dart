// M-27 食谱字典库的免责声明（需求 6.1）。
//
// **与 `core/ui/disclaimer.dart` 的「非诊断、非治疗」页脚不是同一个东西**：
// 那个只挂在 `copy_policy.dart` 的 `kInterpretationPages` 清单（6 个解读页）上，
// 由 `boundary_copy_test` 守护「挂载集合与清单一致」；M-27 是内容查阅工具，
// 用的是需求 6.1 自己定义的内容免责文案。混用会让那条守卫测试失败。
//
// 需求 6.1 明确「唯一强制载体是详情页底部」，营养区与备注区只是补充。

import 'package:flutter/material.dart';

import '../../core/ui/theme.dart';

/// 食谱页底部常驻（需求 6.1）。
const String kRecipeListDisclaimer = '食谱内容仅供参考，不能替代医嘱。';

/// 详情页底部常驻——**唯一强制载体**（需求 6.1）。
const String kRecipeDetailDisclaimer =
    '食谱内容仅供参考，不能替代医嘱；标签来自内容方标注，请以实际配料为准。';

/// 详情页营养区补充（需求 6.1）。
const String kRecipeNutrientDisclaimer = '为每份含量，个体需求不同，请遵医嘱。';

/// 详情页备注区补充（需求 6.1）。
const String kRecipeNotesDisclaimer = '个体反应差异大，请结合自身情况。';

/// 来源区的翻译标注（需求 C-06 已确认；与内容包 manifest 同文案）。
///
/// 放在这里而不是详情页，是因为打印卡（recipe_card.dart）也要用它，
/// 放详情页会造成 recipe_card → recipe_detail_page 的循环依赖。
const String kRecipeTranslationNote = '内容已翻译，如有疑问请以原文为准';

/// 一段居中、小字号的免责文案。
class RecipeDisclaimerText extends StatelessWidget {
  const RecipeDisclaimerText({
    super.key,
    required this.text,
    this.padding = const EdgeInsets.fromLTRB(16, 10, 16, 10),
  });

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.4,
          color: context.ibd.textSecondary,
        ),
      ),
    );
  }
}

/// 食谱页（列表）底部常驻免责。
class RecipeListDisclaimer extends StatelessWidget {
  const RecipeListDisclaimer({super.key});

  @override
  Widget build(BuildContext context) =>
      const RecipeDisclaimerText(text: kRecipeListDisclaimer);
}

/// 详情页底部常驻免责（唯一强制载体）。
class RecipeDetailDisclaimer extends StatelessWidget {
  const RecipeDetailDisclaimer({super.key});

  @override
  Widget build(BuildContext context) => const RecipeDisclaimerText(
        text: kRecipeDetailDisclaimer,
        padding: EdgeInsets.fromLTRB(16, 20, 16, 16),
      );
}
