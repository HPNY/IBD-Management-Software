// M-27.4 标签筛选面板（底部抽屉）。
//
// 口径：类内 OR、类间 AND，可切全局 OR；某类全不选则该类不参与约束。
// 结果为 0 时列出「去掉任一条件后的结果数」供一键放宽；结果过少（<10）给最近的可放宽项。
// 白话说明用长按查看（需求 5.2 主流程第 3 条）。

import 'package:flutter/material.dart';

import '../../core/recipe_query/recipe_models.dart';
import '../../core/recipe_query/recipe_query.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';

/// 打开筛选面板；返回 null 表示用户取消（不改动条件）。
Future<RecipeFilterResult?> showRecipeFilterSheet({
  required BuildContext context,
  required List<RecipeQueryDoc> docs,
  required RecipeLabelBook labelBook,
  required RecipeFilterSelection initialSelection,
  required bool initialGlobalOr,
}) {
  return showModalBottomSheet<RecipeFilterResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.ibd.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _RecipeFilterSheet(
      docs: docs,
      labelBook: labelBook,
      initialSelection: initialSelection,
      initialGlobalOr: initialGlobalOr,
    ),
  );
}

/// 面板的返回值：筛选条件 + 是否全局 OR。
class RecipeFilterResult {
  const RecipeFilterResult({
    required this.selection,
    required this.globalOr,
  });

  final RecipeFilterSelection selection;
  final bool globalOr;
}

class _RecipeFilterSheet extends StatefulWidget {
  const _RecipeFilterSheet({
    required this.docs,
    required this.labelBook,
    required this.initialSelection,
    required this.initialGlobalOr,
  });

  final List<RecipeQueryDoc> docs;
  final RecipeLabelBook labelBook;
  final RecipeFilterSelection initialSelection;
  final bool initialGlobalOr;

  @override
  State<_RecipeFilterSheet> createState() => _RecipeFilterSheetState();
}

class _RecipeFilterSheetState extends State<_RecipeFilterSheet> {
  late RecipeFilterSelection _selection;
  late bool _globalOr;

  /// 默认展开前 3 类（需求 5.2 主流程第 5 条）。
  late Set<String> _expanded;

  @override
  void initState() {
    super.initState();
    _selection = <String, Set<String>>{
      for (final entry in widget.initialSelection.entries)
        entry.key: {...entry.value},
    };
    _globalOr = widget.initialGlobalOr;
    _expanded = <String>{
      for (final category in widget.labelBook.categories.take(3)) category.id,
    };
  }

  int get _count =>
      countRecipeFilter(widget.docs, _selection, globalOr: _globalOr);

  bool _isSelected(String categoryId, String tagId) =>
      _selection[categoryId]?.contains(tagId) ?? false;

  /// 覆盖 0 道的标签置灰且点击无响应（需求 5.2 异常流）。
  /// 用命名空方法而不是 `() {}`：三元表达式里的空函数体容易被解析成集合字面量。
  void _noop() {}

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

  void _applyRelaxation(RecipeFilterRelaxation relaxation) {
    setState(() {
      _selection = recipeFilterWithoutTag(
        _selection,
        relaxation.categoryId,
        relaxation.tagId,
      );
    });
  }

  Future<void> _showExplainer(RecipeLabelEntry label) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: dialogContext.ibd.surface,
        title: Text('${label.zh}（${label.en}）'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              // 需求 5.2 异常流：白话说明缺失 → 显示英文原名，不显示空白气泡。
              label.explainerZh.isNotEmpty ? label.explainerZh : label.en,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: dialogContext.ibd.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '覆盖 ${label.recipeCount} 道食谱',
              style: TextStyle(
                fontSize: 12,
                color: dialogContext.ibd.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.86;
    final count = _count;
    final needRelaxation = count == 0 || count < kRecipeFewResultsThreshold;
    final relaxations = needRelaxation
        ? recipeFilterRelaxations(
            widget.docs,
            _selection,
            globalOr: _globalOr,
          )
        : const <RecipeFilterRelaxation>[];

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
                    '按标签筛选',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.ibd.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _selection.isEmpty
                      ? null
                      : () => setState(() => _selection = emptyRecipeFilter()),
                  child: const Text('清空'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '长按标签可看说明；同类多选为「或」，不同类之间为「且」',
                style: TextStyle(
                  fontSize: 11,
                  color: context.ibd.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Text(
                  '匹配方式',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.ibd.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(value: false, label: Text('全部满足')),
                      ButtonSegment<bool>(value: true, label: Text('任一满足')),
                    ],
                    selected: <bool>{_globalOr},
                    showSelectedIcon: false,
                    onSelectionChanged: (values) =>
                        setState(() => _globalOr = values.first),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              children: [
                for (final category in widget.labelBook.categories)
                  _categorySection(category),
                if (relaxations.isNotEmpty)
                  _relaxationSection(relaxations, count),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      count == 0 ? '符合条件 0 道' : '符合条件 $count 道',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: count == 0
                            ? context.ibd.danger
                            : context.ibd.textPrimary,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(
                      RecipeFilterResult(
                        selection: _selection,
                        globalOr: _globalOr,
                      ),
                    ),
                    child: const Text('应用'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categorySection(RecipeLabelCategory category) {
    final labels = widget.labelBook.labelsOf(category.id);
    final expanded = _expanded.contains(category.id);
    final selectedCount = _selection[category.id]?.length ?? 0;
    return Column(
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
            padding: const EdgeInsets.symmetric(vertical: 10),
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
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.ibd.textPrimary,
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
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in labels)
                  GestureDetector(
                    onLongPress: () => _showExplainer(label),
                    child: Opacity(
                      opacity: label.isEmpty ? 0.45 : 1,
                      child: IbdChoiceChip(
                        // 需求 5.2 异常流：覆盖 0 道要置灰**并显示「暂无可查食谱」**，
                        // 不可点击。只置灰不写文案等于没说清为什么点不动。
                        label: label.isEmpty
                            ? '${label.zh}（暂无可查食谱）'
                            : '${label.zh} · ${label.recipeCount}',
                        selected: _isSelected(category.id, label.tagId),
                        onTap: label.isEmpty
                            ? _noop
                            : () => _toggle(category.id, label.tagId),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _relaxationSection(
    List<RecipeFilterRelaxation> relaxations,
    int count,
  ) {
    final usable = relaxations.where((item) => item.isUsable).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: IbdCard(
        radius: 14,
        color: context.ibd.surfaceAlt,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              count == 0
                  ? (usable.isEmpty ? '当前条件下无食谱' : '去掉任一条件后的结果数')
                  : '结果较少，可放宽条件',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.ibd.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (usable.isEmpty)
              Text(
                '保留条件都查不到食谱，可以清空筛选重新选。',
                style: TextStyle(
                  fontSize: 12,
                  color: context.ibd.textSecondary,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in usable.take(4))
                    ActionChip(
                      label: Text(
                        '去掉 ${widget.labelBook.byTagId(item.tagId)?.zh ?? item.tagId} 后 ${item.count} 道',
                      ),
                      onPressed: () => _applyRelaxation(item),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
