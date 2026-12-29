// M-27.6 食谱详情（含 M-27.8 合规署名、M-27.11 冲突说明）。
//
// 页面结构照需求 5.6 主流程：名称 → 标签区（按 6 类分组）→ 配料 → 步骤 → 营养 →
// 备注 → 来源与原文链接 → 免责声明（强制载体，需求 6.1）。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/recipe/recipe_content_repository.dart';
import '../../core/recipe_query/recipe_query.dart';
import '../../core/ui/cards.dart';
import 'recipe_disclaimer.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';
import 'recipe_about_page.dart';
import 'recipe_card_sheet.dart';
import 'recipe_notes_html.dart';
import 'recipe_widgets.dart';

/// 打开外部链接的接缝。
//
// 项目当前没有 url_launcher 依赖，生产默认实现是「复制链接 + 提示」；
// 接入 url_launcher 后只需替换这个回调，页面与测试不用改。
typedef RecipeLinkOpener = Future<void> Function(String url);

/// 详情页需要的全部数据。
class RecipeDetailData {
  const RecipeDetailData({
    required this.detail,
    required this.labelBook,
    required this.nutrientBook,
    this.related = const <RecipeRelatedHit>[],
  });

  final RecipeDetail detail;
  final RecipeLabelBook labelBook;
  final RecipeNutrientBook nutrientBook;

  /// 同标签相关食谱（需求 5.7）；空列表表示不渲染该区块。
  final List<RecipeRelatedHit> related;
}

typedef RecipeDetailLoader = Future<RecipeDetailData?> Function(String recipeId);

/// 生产用的数据装载。
Future<RecipeDetailData?> loadRecipeDetailData(String recipeId) async {
  final repository = RecipeContentRepository();
  final detail = await repository.loadRecipeDetail(recipeId);
  if (detail == null) return null;
  // 相关食谱按「共同标签数」算，逻辑在 core/recipe_query 的纯函数里，
  // 这里只负责把检索视图取出来喂给它（需求 5.7）。
  final docs = await repository.loadRecipeQueryDocs();
  return RecipeDetailData(
    detail: detail,
    labelBook: await repository.loadLabelBook(),
    nutrientBook: await repository.loadNutrientBook(),
    related: relatedRecipes(docs, recipeId),
  );
}

/// 食谱详情页。
class RecipeDetailPage extends StatefulWidget {
  const RecipeDetailPage({
    super.key,
    required this.recipeId,
    this.loadDetail,
    this.onOpenLink,
    this.onShareCard,
  });

  final String recipeId;
  final RecipeDetailLoader? loadDetail;
  final RecipeLinkOpener? onOpenLink;

  /// 分享回调（测试注入）；为 null 时走系统分享面板。
  final RecipeShareCallback? onShareCard;

  @override
  State<RecipeDetailPage> createState() => _RecipeDetailPageState();
}

class _RecipeDetailPageState extends State<RecipeDetailPage> {
  /// 标签区已展开「更多」的分类。
  final Set<String> _expandedCategories = <String>{};

  bool _showAllNutrients = false;

  /// 图片缓存已满的提示只弹一次。
  bool _storageHintShown = false;

  void _onStorageFull() {
    if (_storageHintShown || !mounted) return;
    _storageHintShown = true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('图片缓存已满，可在「内容与存储」里清理（文字内容不受影响）'),
        action: SnackBarAction(
          label: '去清理',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const RecipeAboutPage(),
            ),
          ),
        ),
      ),
    );
  }
  RecipeDetailData? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 入口守卫：onRetry 在 await 之后调用本方法，页面可能已被 pop。
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await (widget.loadDetail?.call(widget.recipeId) ??
          loadRecipeDetailData(widget.recipeId));
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// 需求 5.6 验收：「点击查看官网原文」要**打开**正确的链接（id 与 slug 正确）。
  ///
  /// 打开失败（设备无浏览器 / URL 非法）时退回复制，并**如实说明**——
  /// 不能静默失败，也不能谎称已打开。
  Future<void> _openLink(String url) async {
    final opener = widget.onOpenLink;
    if (opener != null) {
      await opener(url);
      return;
    }
    final uri = Uri.tryParse(url);
    var opened = false;
    if (uri != null) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (opened) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('无法直接打开浏览器，原文链接已复制')),
    );
  }

  /// M-27.10：打开可打印食谱卡（预览 + 分享 + 复制）。
  Future<void> _openCard() async {
    final data = _data;
    if (data == null) return;
    await showRecipeCardSheet(
      context: context,
      detail: data.detail,
      labelBook: data.labelBook,
      onShare: widget.onShareCard,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_data?.detail.nameZh ?? '食谱详情'),
        actions: [
          if (_data != null)
            IconButton(
              tooltip: '食谱卡',
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: _openCard,
            ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const IbdLoadingView(label: '正在加载食谱');
    if (_error != null) {
      return IbdErrorView(
        message: '食谱详情加载失败',
        detail: '$_error',
        onRetry: _load,
      );
    }
    final data = _data;
    if (data == null) {
      return const IbdEmptyView(
        icon: Icons.menu_book_outlined,
        title: '没有找到这道食谱',
        message: '它可能已被移出内容包。',
      );
    }
    final detail = data.detail;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (detail.imageUrl != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: RecipeImage(
                  imageUrl: detail.imageUrl,
                  size: MediaQuery.of(context).size.width - 32,
                  radius: 16,
                  onStorageFull: _onStorageFull,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                detail.nameZh,
                style: TextStyle(
                  fontSize: 20,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: context.ibd.textPrimary,
                ),
              ),
              if (detail.nameEn.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  detail.nameEn,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                _metaLine(detail),
                style: TextStyle(
                  fontSize: 13,
                  color: context.ibd.textSecondary,
                ),
              ),
              if (detail.conflictFlags.isNotEmpty) ...[
                const SizedBox(height: 10),
                _conflictCard(context, detail),
              ],
            ],
          ),
        ),
        _labelsSection(context, data),
        _ingredientsSection(context, detail),
        _stepsSection(context, detail),
        _nutrientsSection(context, data),
        _notesSection(context, detail),
        _sourceSection(context, detail),
        _relatedSection(context, data),
        const RecipeDetailDisclaimer(),
        const SizedBox(height: 24),
      ],
    );
  }

  String _metaLine(RecipeDetail detail) {
    final servings = recipeServingsLabel(detail.servings);
    final parts = <String>[
      // 需求 5.6 异常流：详情页无时长显示「未标注」；「时长未知」是列表页（5.3）的文案。
      detail.totalMinutes == null
          ? '未标注'
          : recipeDurationLabel(detail.totalMinutes),
      if (servings != null) servings,
    ];
    return parts.join(' · ');
  }

  String _labelName(String tagId) {
    return _data?.labelBook.byTagId(tagId)?.zh ?? tagId;
  }

  /// 冲突说明：点开可见具体是哪一项标签与哪种配料（需求 5.8 主流程第 3 条）。
  Widget _conflictCard(BuildContext context, RecipeDetail detail) {
    final hasAllergen =
        detail.conflictFlags.any((flag) => flag.isAllergen);
    final tone = hasAllergen ? context.ibd.danger : context.ibd.warning;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.report_problem_outlined, size: 16, color: tone),
              const SizedBox(width: 6),
              Text(
                '标签与配料可能不一致',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tone,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final flag in detail.conflictFlags)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                _conflictLine(flag),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: context.ibd.textPrimary,
                ),
              ),
            ),
          Text(
            '这是对内容方标注的静态核对，不是针对你的判断；请自行核对配料表。',
            style: TextStyle(
              fontSize: 11,
              height: 1.4,
              color: context.ibd.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  String _conflictLine(RecipeConflictFlag flag) {
    final evidence = flag.evidence.take(2).join('；');
    final name = _labelName(flag.tagId);
    return '「$name」与配料可能冲突：$evidence';
  }

  Widget _labelsSection(BuildContext context, RecipeDetailData data) {
    final detail = data.detail;
    final book = data.labelBook;
    if (detail.hasNoLabels) {
      return _section(
        context,
        title: '标签',
        child: const RecipeNoLabelBadge(),
      );
    }
    final children = <Widget>[];
    for (final category in book.categories) {
      final entries = <RecipeLabelEntry>[
        for (final label in book.labelsOf(category.id))
          if (detail.labelIds.contains(label.tagId)) label,
      ];
      if (entries.isEmpty) continue;
      final expanded = _expandedCategories.contains(category.id);
      final shown = expanded
          ? entries
          : entries.take(kRecipeDetailMaxLabelsPerCategory).toList();
      final overflow = entries.length - shown.length;
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category.zh,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.ibd.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final label in shown)
                    _labelPill(context, label),
                  if (overflow > 0)
                    TextButton(
                      onPressed: () => setState(() {
                        _expandedCategories.add(category.id);
                      }),
                      child: Text('更多 $overflow 项'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return _section(
      context,
      title: '标签',
      child: Column(children: children),
    );
  }

  Widget _labelPill(BuildContext context, RecipeLabelEntry label) {
    final tone =
        label.isExclusion ? context.ibd.warning : context.ibd.brandInk;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label.zh,
        style: TextStyle(fontSize: 12, color: tone),
      ),
    );
  }

  Widget _ingredientsSection(BuildContext context, RecipeDetail detail) {
    if (detail.ingredients.isEmpty) return const SizedBox.shrink();
    return _section(
      context,
      title: '配料（共 ${detail.ingredients.length} 项）',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < detail.ingredients.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}.',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.ibd.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _ingredientLine(detail.ingredients[i]),
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: context.ibd.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// 配料整行：原文已含数量时不重复前置（逻辑见 RecipeIngredient.displayLine）。
  String _ingredientLine(RecipeIngredient ingredient) =>
      ingredient.displayLine;

  Widget _stepsSection(BuildContext context, RecipeDetail detail) {
    if (detail.steps.isEmpty) return const SizedBox.shrink();
    return _section(
      context,
      title: '做法（共 ${detail.steps.length} 步）',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < detail.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _stepBadge(context, i + 1),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      detail.steps[i].displayText,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: context.ibd.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _stepBadge(BuildContext context, int number) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.ibd.brandSoft,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$number',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: context.ibd.brandInk,
        ),
      ),
    );
  }

  Widget _nutrientsSection(BuildContext context, RecipeDetailData data) {
    final detail = data.detail;
    final book = data.nutrientBook;
    if (detail.nutrients.isEmpty) return const SizedBox.shrink();
    final defaultRows = _nutrientRows(context, detail, book.defaultItems);
    final foldedRows = _nutrientRows(context, detail, book.foldedItems);
    return _section(
      context,
      title: '营养（${book.per}）',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...defaultRows,
          const RecipeDisclaimerText(text: kRecipeNutrientDisclaimer),
          if (foldedRows.isNotEmpty) ...[
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => setState(() {
                _showAllNutrients = !_showAllNutrients;
              }),
              child: Text(
                _showAllNutrients
                    ? '收起更多营养'
                    : '更多营养（${book.foldedItems.length} 项）',
              ),
            ),
            if (_showAllNutrients) ...foldedRows,
          ],
        ],
      ),
    );
  }

  List<Widget> _nutrientRows(
    BuildContext context,
    RecipeDetail detail,
    List<RecipeNutrientItem> items,
  ) {
    final out = <Widget>[];
    for (final item in items) {
      RecipeNutrient? found;
      for (final nutrient in detail.nutrients) {
        if (nutrient.key == item.key) {
          found = nutrient;
          break;
        }
      }
      // 需求 5.6：缺失项整行不显示，不显示 0 或「未知」。
      if (found == null || found.value == null) continue;
      // 评审 S3：单位优先取该食谱自己的值（库里存了 per-recipe nutrient.unit），
      // 字典的 unit 只作兜底。当前 bundle 两者一致，但用错来源是潜在量纲错配。
      final unitText = found.unit ?? item.unit;
      final unit = unitText == null ? '' : ' $unitText';
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  item.zh,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.ibd.textPrimary,
                  ),
                ),
              ),
              Text(
                '${found.valueLabel}$unit',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.ibd.textPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return out;
  }

  Widget _notesSection(BuildContext context, RecipeDetail detail) {
    final notes = detail.notesDisplay;
    if (notes == null || notes.isEmpty) return const SizedBox.shrink();
    final baseStyle = TextStyle(
      fontSize: 13.5,
      height: 1.55,
      color: context.ibd.textPrimary,
    );
    return _section(
      context,
      title: '备注',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (detail.notesAreHtml)
            // 富文本走白名单解析，脚本与样式结构上不可能执行（需求 5.6）。
            Text.rich(
              TextSpan(
                children: renderRecipeNotesHtml(notes, baseStyle: baseStyle),
              ),
            )
          else
            Text(notes, style: baseStyle),
          // 需求 6.1：备注区补充免责。
          const RecipeDisclaimerText(text: kRecipeNotesDisclaimer),
        ],
      ),
    );
  }

  /// 「带同样标签的菜」（需求 5.7 / M-27.7）。
  ///
  /// 无共同标签时整块不渲染（需求：无共同标签时不显示该区块）。
  Widget _relatedSection(BuildContext context, RecipeDetailData data) {
    if (data.related.isEmpty) return const SizedBox.shrink();
    return _section(
      context,
      title: '带同样标签的菜',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final hit in data.related)
            InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RecipeDetailPage(
                    recipeId: hit.doc.id,
                    loadDetail: widget.loadDetail,
                    onOpenLink: widget.onOpenLink,
                  ),
                ),
              ),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        hit.doc.nameZh,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: context.ibd.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '共同标签 ${hit.sharedLabelCount}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.ibd.textSecondary,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: context.ibd.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sourceSection(BuildContext context, RecipeDetail detail) {
    final source = detail.sourceName ?? '来源待补充';
    final provider = detail.provider;
    return _section(
      context,
      title: '来源',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            provider == null ? '来源：$source' : '来源：$source · 提供方：$provider',
            style: TextStyle(
              fontSize: 13,
              color: context.ibd.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            kRecipeTranslationNote,
            style: TextStyle(
              fontSize: 11.5,
              color: context.ibd.textSecondary,
            ),
          ),
          if (detail.sourceUrl != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _openLink(detail.sourceUrl!),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('查看官网原文'),
            ),
            const SizedBox(height: 4),
            SelectableText(
              detail.sourceUrl!,
              style: TextStyle(
                fontSize: 11,
                color: context.ibd.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: IbdCard(
        radius: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.ibd.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
