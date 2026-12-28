// M-27.10 可打印食谱卡 / 分享文本（纯函数，不依赖 widget）。
//
// 需求 5.7（M-27.10）：生成可打印食谱卡；分享为文本或链接。
// 验收要点：**打印件含来源与免责声明**；**分享不携带任何用户标识**。
//
// 「不含用户标识」是结构性的：本函数只接收内容包数据（RecipeDetail + 标签字典），
// 签名里没有任何用户/设备/会话参数，因此不可能带出身份信息。

import '../../core/recipe_query/recipe_models.dart';
import 'recipe_disclaimer.dart';
import 'recipe_notes_html.dart';
import 'recipe_widgets.dart';

/// 分享时的邮件/消息主题。
String recipeCardSubject(RecipeDetail detail) => '食谱卡 · ${detail.nameZh}';

/// 生成纯文本食谱卡。
//
// 纯文本是刻意的选择：可直接粘进任何编辑器打印，也不需要额外的 PDF 依赖。
// 打印件必须含来源与免责声明（需求 5.7 验收），所以这两段无条件写入。
String buildRecipeCardText({
  required RecipeDetail detail,
  required RecipeLabelBook labelBook,
  int maxLabelsPerCategory = kRecipeCardMaxLabels,
}) {
  final buffer = StringBuffer();

  buffer.writeln(detail.nameZh);
  if (detail.nameEn.isNotEmpty) buffer.writeln(detail.nameEn);
  buffer.writeln();

  final meta = <String>[
    recipeDurationLabel(detail.totalMinutes),
    if (recipeServingsLabel(detail.servings) != null)
      recipeServingsLabel(detail.servings)!,
  ];
  buffer.writeln(meta.join(' · '));
  buffer.writeln();

  if (detail.labelIds.isNotEmpty) {
    buffer.writeln('【标签】');
    for (final category in labelBook.categories) {
      final names = <String>[
        for (final label in labelBook.labelsOf(category.id))
          if (detail.labelIds.contains(label.tagId)) label.zh,
      ];
      if (names.isEmpty) continue;
      final shown = names.take(maxLabelsPerCategory).toList();
      final rest = names.length - shown.length;
      buffer.writeln(
        '${category.zh}：${shown.join('、')}${rest > 0 ? ' 等 $rest 项' : ''}',
      );
    }
    buffer.writeln();
  } else {
    buffer.writeln('【标签】标签整理中');
    buffer.writeln();
  }

  if (detail.ingredients.isNotEmpty) {
    buffer.writeln('【配料】');
    for (var i = 0; i < detail.ingredients.length; i++) {
      // 原文已含数量时不重复前置（见 RecipeIngredient.displayLine）。
      buffer.writeln('${i + 1}. ${detail.ingredients[i].displayLine}');
    }
    buffer.writeln();
  }

  if (detail.steps.isNotEmpty) {
    buffer.writeln('【做法】');
    for (var i = 0; i < detail.steps.length; i++) {
      buffer.writeln('${i + 1}. ${detail.steps[i].displayText}');
    }
    buffer.writeln();
  }

  // 备注里的 HTML 标签要剥掉，否则打印出来全是尖括号。
  final notes = detail.notesDisplay;
  if (notes != null && notes.isNotEmpty) {
    buffer.writeln('【备注】');
    buffer.writeln(stripRecipeNotesHtml(notes));
    buffer.writeln();
  }

  // 需求 5.7 验收：打印件必须含来源与免责声明。
  final source = detail.sourceName ?? '来源待补充';
  final provider = detail.provider;
  buffer.writeln(
    provider == null ? '来源：$source' : '来源：$source · 提供方：$provider',
  );
  if (detail.sourceUrl != null) {
    buffer.writeln('原文：${detail.sourceUrl}');
  }
  buffer.writeln(kRecipeTranslationNote);
  buffer.writeln();
  buffer.writeln(kRecipeDetailDisclaimer);
  return buffer.toString().trimRight();
}

/// 分享文本：与打印卡同一份内容（需求：分享为文本或链接）。
String buildRecipeShareText({
  required RecipeDetail detail,
  required RecipeLabelBook labelBook,
}) =>
    buildRecipeCardText(detail: detail, labelBook: labelBook);
