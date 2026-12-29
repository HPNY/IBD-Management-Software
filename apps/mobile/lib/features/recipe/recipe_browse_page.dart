// M-27.2 分类浏览（6 类目录）——需求 11.1 必须产出的第 2 个页面。
//
// 与筛选面板的分工：本页是**目录**（6 类全展开、每项显示覆盖数、可折叠），
// 用于「直接翻」；筛选面板是**检索**（类内 OR / 类间 AND / 放宽建议）。
// 两者共用 RecipeLabelBook 与 countRecipeFilter，口径一致。

import 'package:flutter/material.dart';

import '../../core/recipe_query/recipe_models.dart';
import '../../core/recipe_query/recipe_query.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';
import 'recipe_filter_sheet.dart';

/// 打开分类浏览页；返回 null 表示用户未选择直接返回。
Future<RecipeFilterResult?> showRecipeBrowsePage({
  required BuildContext context,
  required List<RecipeQueryDoc> docs,
  required RecipeLabelBook labelBook,
  required RecipeFilterSelection initialSelection,
}) {
  return Navigator.of(context).push<RecipeFilterResult>(
    MaterialPageRoute<RecipeFilterResult>(
      builder: (_) => RecipeBrowsePage(
        docs: docs,
        labelBook: labelBook,
        initialSelection: initialSelection,
      ),
    ),
  );
}

/// 分类浏览页：6 类目录。
class RecipeBrowsePage extends StatefulWidget {
  const RecipeBrowsePage({
    super.key,
    required this.docs,
    required this.labelBook,
    this.initialSelection = const <String, Set<String>>{},
  });

  final List<RecipeQueryDoc> docs;
  final RecipeLabelBook labelBook;
  final RecipeFilterSelection initialSelection;

  @override
  State<RecipeBrowsePage> createState() => _RecipeBrowsePageState();
}

class _RecipeBrowsePageState extends State<RecipeBrowsePage> {
  late RecipeFilterSelection _selection;

  /// 6 类默认**全部展开**：这是「目录」，不是「筛选面板」（后者默认展开前 3 类）。
  late Set<String> _expanded;

  @override
  void initState() {
    super.initState();
    _selection = <String, Set<String>>{
      for (final entry in widget.initialSelection.entries)
        if (entry.value.isNotEmpty) entry.key: {...entry.value},
    };
    // 需求 5.2 主流程第 5 条：分类可折叠，**默认展开前 3 类**。
    // （6 类全展开会让首屏只剩两三个分类标题，与筛选面板口径也不一致。）
    _expanded = <String>{
      for (final category in widget.labelBook.categories.take(3)) category.id,
    };
  }

  int get _count => countRecipeFilter(widget.docs, _selection);

  bool _isSelected(String categoryId, String tagId) =>
      _selection[categoryId]?.contains(tagId) ?? false;

  void _toggle(String categoryId, String tagId) {
    setState(() {
      _selection = recipeFilterWithTag(
        _selection,
        categoryId,
        tagId,
        selected: !_isSelected(categoryId, tagId),
      );
    });
  }

  void _apply() => Navigator.of(context).pop(
        RecipeFilterResult(selection: _selection, globalOr: false),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('按分类浏览'),
        actions: [
          if (recipeFilterSize(_selection) > 0)
            TextButton(
              onPressed: () => setState(() => _selection = emptyRecipeFilter()),
              child: const Text('清空'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          Text(
            '6 类目录，点标签可多选；同类多选为「或」，不同类之间为「且」。',
            style: TextStyle(
              fontSize: 11.5,
              color: context.ibd.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final category in widget.labelBook.categories)
            _categoryCard(context, category),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _count == 0 ? '符合条件 0 道' : '符合条件 $_count 道',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _count == 0
                        ? context.ibd.danger
                        : context.ibd.textPrimary,
                  ),
                ),
              ),
              FilledButton(
                onPressed: _apply,
                child: const Text('查看结果'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryCard(BuildContext context, RecipeLabelCategory category) {
    final labels = widget.labelBook.labelsOf(category.id);
    final expanded = _expanded.contains(category.id);
    final selectedCount = _selection[category.id]?.length ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: IbdCard(
        radius: 16,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => setState(() {
                if (expanded) {
                  _expanded.remove(category.id);
                } else {
                  _expanded.add(category.id);
                }
              }),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 20,
                      color: context.ibd.textSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      category.zh,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: context.ibd.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${labels.length} 项',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                    if (selectedCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: context.ibd.brandInk.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '已选 $selectedCount',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.ibd.brandInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (expanded)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final label in labels)
                      Opacity(
                        opacity: label.isEmpty ? 0.45 : 1,
                        child: IbdChoiceChip(
                          // 需求 5.2 异常流：覆盖 0 道置灰并写明原因。
                          label: label.isEmpty
                              ? '${label.zh}（暂无可查食谱）'
                              : '${label.zh} · ${label.recipeCount}',
                          selected:
                              _isSelected(category.id, label.tagId),
                          onTap: label.isEmpty
                              ? _noop
                              : () => _toggle(category.id, label.tagId),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _noop() {}
}
