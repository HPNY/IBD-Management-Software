// M-27.10 食谱卡底部抽屉：预览 + 分享 + 复制。
//
// 分享走系统分享面板（`Share.share`，与项目既有用法一致）；测试注入回调。
// 卡片文本本身不含任何用户标识（见 recipe_card.dart 的注释与测试）。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/recipe_query/recipe_models.dart';
import '../../core/ui/theme.dart';
import 'recipe_card.dart';

typedef RecipeShareCallback = Future<void> Function(
    String text, String subject);

/// 打开食谱卡抽屉。
Future<void> showRecipeCardSheet({
  required BuildContext context,
  required RecipeDetail detail,
  required RecipeLabelBook labelBook,
  RecipeShareCallback? onShare,
}) {
  final text = buildRecipeCardText(detail: detail, labelBook: labelBook);
  final subject = recipeCardSubject(detail);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.ibd.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => _RecipeCardSheet(
      text: text,
      subject: subject,
      onShare: onShare,
    ),
  );
}

class _RecipeCardSheet extends StatefulWidget {
  const _RecipeCardSheet({
    required this.text,
    required this.subject,
    this.onShare,
  });

  final String text;
  final String subject;
  final RecipeShareCallback? onShare;

  @override
  State<_RecipeCardSheet> createState() => _RecipeCardSheetState();
}

class _RecipeCardSheetState extends State<_RecipeCardSheet> {
  /// 分享/复制进行中：防连点（连点会弹出两个系统分享面板）。
  bool _busy = false;

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final onShare = widget.onShare;
      if (onShare != null) {
        await onShare(widget.text, widget.subject);
        return;
      }
      await Share.share(widget.text, subject: widget.subject);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Clipboard.setData(ClipboardData(text: widget.text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('食谱卡已复制')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.8;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: context.ibd.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '食谱卡',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.ibd.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '可粘到任意编辑器打印；卡片已含来源与免责声明，不含任何个人信息。',
                style: TextStyle(
                  fontSize: 11,
                  color: context.ibd.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: context.ibd.surfaceAlt,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: context.ibd.divider),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    widget.text,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: context.ibd.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _copy,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('复制'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _share,
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('分享'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
