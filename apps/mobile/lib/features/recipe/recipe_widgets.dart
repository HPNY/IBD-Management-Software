// M-27 食谱字典库的共享展示件：时长/份数文案、图片（走缓存）、冲突角标、列表卡片。
//
// 口径来源：需求 5.3（列表卡片）、5.6（详情字段规则）、5.8（冲突角标）。
// 大字体降级：需求 5.3 异常流「大字体模式 → 卡片降级：隐藏份数与标签数，只留名称与时长」。

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/recipe/images/recipe_image_cache.dart';
import '../../core/recipe/images/recipe_image_cache_factory.dart';
import '../../core/recipe_query/recipe_models.dart';
import '../../core/recipe_query/recipe_query.dart';
import '../../core/ui/accessibility.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/theme.dart';

/// 卡片上最多展示的标签数，超出的折叠成「+N」（需求 5.3 字段规则）。
const int kRecipeCardMaxLabels = 3;

/// 详情页标签区每类最多展示几项，超出收起为「更多」（需求 5.6 主流程第 2 条）。
const int kRecipeDetailMaxLabelsPerCategory = 6;

/// 时长文案：缺失「时长未知」；超过 1 天「超过 1 天」（需求 5.3 / 数据缺陷 DF-12）。
String recipeDurationLabel(num? minutes) {
  if (minutes == null) return '时长未知';
  if (minutes > 1440) return '超过 1 天';
  final value = minutes == minutes.roundToDouble()
      ? minutes.toInt().toString()
      : minutes.toStringAsFixed(1);
  return '$value 分钟';
}

/// 份数文案：照录原文，超过 12 份标注「共 N 份」避免被误读为单人份（需求 5.6）。
/// 缺失返回 null（不显示这一项）。
String? recipeServingsLabel(num? servings) {
  if (servings == null) return null;
  final value = servings == servings.roundToDouble()
      ? servings.toInt().toString()
      : servings.toStringAsFixed(1);
  return servings > 12 ? '共 $value 份' : '$value 份';
}

/// 食谱图片：走内容包外的按需缓存（C-03）。
//
/// 失败或无网一律显示占位图，**不阻塞文字与筛选**（需求 5.1 异常流）。
/// [cache] 可注入，便于测试与复用同一实例。
class RecipeImage extends StatefulWidget {
  const RecipeImage({
    super.key,
    required this.imageUrl,
    this.size = 76,
    this.radius = 14,
    this.cache,
    this.onStorageFull,
  });

  final String? imageUrl;
  final double size;
  final double radius;
  final RecipeImageCache? cache;

  /// 图片缓存已满（`storageFull`）时通知调用方一次，由页面提示「清理图片缓存」。
  /// 需求 5.1 异常流：存储不足 → 提示清理图片缓存，保留文字数据。
  final VoidCallback? onStorageFull;

  @override
  State<RecipeImage> createState() => _RecipeImageState();
}

class _RecipeImageState extends State<RecipeImage> {
  /// 生产用的单例缓存；测试通过 [RecipeImage.cache] 注入。
  static Future<RecipeImageCache>? _sharedCache;

  String? _filePath;

  /// 是否已失败（决定是否显示「重试」）。
  bool _failed = false;

  /// 是否已就 storageFull 通知过调用方（避免几十张卡各弹一次）。
  bool _storageFullNotified = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(RecipeImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _filePath = null;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final url = widget.imageUrl;
    if (url == null || url.trim().isEmpty) return;
    try {
      final injected = widget.cache;
      final cache =
          injected ?? await (_sharedCache ??= createRecipeImageCache());
      final result = await cache.ensure(url);
      if (!mounted) return;
      if (result.needsCacheCleanup && !_storageFullNotified) {
        _storageFullNotified = true;
        widget.onStorageFull?.call();
      }
      setState(() {
        _filePath = result.isReady ? result.filePath : null;
        _failed = !result.isReady;
      });
    } catch (_) {
      // 图片失败绝不影响文字：安静回落占位图。
      // 清掉失败的共享实例，下次进入页面还能重试（例如缓存目录暂时不可用）。
      _sharedCache = null;
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  /// 需求 5.1 / 5.6 异常流：图片失败要给「重试」，而不只是占位图。
  void _retry() {
    setState(() {
      _filePath = null;
      _failed = false;
    });
    _resolve();
  }

  @override
  Widget build(BuildContext context) {
    final radiusValue = BorderRadius.circular(widget.radius);
    final path = _filePath;
    return ClipRRect(
      borderRadius: radiusValue,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: path != null
            ? Image.file(
                File(path),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _placeholder(
                  context,
                  onRetry: _retry,
                ),
              )
            : _placeholder(context, onRetry: _failed ? _retry : null),
      ),
    );
  }

  /// 占位图。加载中与失败用同一个**静态**占位（列表里几十张卡同时转圈既吵，
  /// 也会让 `pumpAndSettle` 永远不收敛）；失败时叠加一个「重试」角标。
  ///
  /// 需求 5.1 / 5.6 异常流：图片失败 → 占位图 **+ 重试**，且不得影响文字与筛选。
  Widget _placeholder(BuildContext context, {VoidCallback? onRetry}) {
    final icon = Icon(
      Icons.restaurant_menu_rounded,
      size: widget.size * 0.42,
      color: context.ibd.brandInk,
    );
    if (onRetry == null) {
      return Container(
        color: context.ibd.brandSoft,
        alignment: Alignment.center,
        child: icon,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Container(
            color: context.ibd.brandSoft,
            alignment: Alignment.center,
            child: icon),
        Positioned(
          right: 2,
          bottom: 2,
          child: Semantics(
            button: true,
            label: '图片加载失败，点按重试',
            child: InkWell(
              onTap: onRetry,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: context.ibd.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.refresh_rounded,
                  size: 14,
                  color: context.ibd.brandInk,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 列表卡片的展示密度。
///
/// 需求 5.3 原本写「一屏渲染 8 至 12 条 / 大字体 5 至 8 条」——那是按某一台
/// 机器估的死数字：5 英寸小屏会溢出、平板上又浪费空间。改为**按实际尺寸自适应**，
/// 不再约束「一屏几条」，让每屏条数随视口与字号自然变化。
enum RecipeCardDensity { compact, normal, wide }

/// 按可用宽度 + 字号缩放决定卡片密度。
///
/// 降级优先级：大字号 / 窄屏 → compact（每行字数骤减，卡片必须让位）；
/// 宽屏 → wide（放开更多标签与更大的图）。
RecipeCardDensity recipeCardDensity(
  BuildContext context, {
  bool forceCompact = false,
}) {
  if (forceCompact) return RecipeCardDensity.compact;
  final width = MediaQuery.sizeOf(context).width;
  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  if (scale >= 1.3 || width < 360) return RecipeCardDensity.compact;
  if (width >= 720) return RecipeCardDensity.wide;
  return RecipeCardDensity.normal;
}

/// 「标签与配料可能不一致」角标（M-27.11）。
//
/// 过敏原型用危险色、偏好型用警示色；**带角标不影响是否出现在结果里**。
class RecipeConflictBadge extends StatelessWidget {
  const RecipeConflictBadge({super.key, required this.isAllergen});

  final bool isAllergen;

  @override
  Widget build(BuildContext context) {
    final tone = isAllergen ? context.ibd.danger : context.ibd.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.report_problem_outlined, size: 12, color: tone),
          const SizedBox(width: 3),
          Text(
            '标签与配料可能不一致',
            style: TextStyle(
              fontSize: 11,
              color: tone,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「标签整理中」角标：4 道无标签食谱（需求 5.3 异常流）。
class RecipeNoLabelBadge extends StatelessWidget {
  const RecipeNoLabelBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final tone = context.ibd.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.ibd.surfaceAlt,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.label_off_outlined, size: 12, color: tone),
          const SizedBox(width: 3),
          Text(
            '标签整理中',
            style: TextStyle(
              fontSize: 11,
              color: tone,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// 列表卡片（需求 5.3）。
class RecipeCard extends StatelessWidget {
  const RecipeCard({
    super.key,
    required this.doc,
    required this.onTap,
    this.labelBook,
    this.imageCache,
    this.matchLabel,
    this.onStorageFull,
  });

  final RecipeQueryDoc doc;
  final VoidCallback onTap;

  /// 搜索命中配料时的标注（需求 5.5 主流程第 3 条），如「匹配配料：1茶匙无盐黄油」。
  final String? matchLabel;

  /// 标签字典，用于把 tag_id 换成中文名；为 null 时只显示「N 个标签」。
  final RecipeLabelBook? labelBook;

  final RecipeImageCache? imageCache;

  /// 图片缓存已满时通知页面（需求 5.1：提示清理图片缓存）。
  final VoidCallback? onStorageFull;

  @override
  Widget build(BuildContext context) {
    // 密度按实际尺寸决定（见 recipeCardDensity）：应用大字体开关强制 compact。
    final largeFont = context.watch<AccessibilityPrefs?>()?.largeFont ?? false;
    final density = recipeCardDensity(context, forceCompact: largeFont);
    final compact = density == RecipeCardDensity.compact;
    final wide = density == RecipeCardDensity.wide;

    final servings = compact ? null : recipeServingsLabel(doc.servings);
    final meta = <String>[
      recipeDurationLabel(doc.totalMinutes),
      if (servings != null) servings,
      if (!compact && doc.labelCount > 0) '${doc.labelCount} 个标签',
    ].join(' · ');

    final labels = <RecipeLabelEntry>[];
    if (!compact && labelBook != null) {
      for (final tag in doc.labelIds) {
        final entry = labelBook!.byTagId(tag);
        if (entry != null) labels.add(entry);
      }
    }
    // 宽屏多放一个标签；紧凑模式一个都不放（只留名称与时长）。
    final maxLabels = wide ? kRecipeCardMaxLabels + 1 : kRecipeCardMaxLabels;
    final shown = labels.take(maxLabels).toList();
    final overflow = labels.length - shown.length;

    return IbdCard(
      radius: 16,
      padding: EdgeInsets.all(compact ? 10 : (wide ? 14 : 12)),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RecipeImage(
            imageUrl: doc.imageUrl,
            size: compact ? 56 : (wide ? 96 : 76),
            cache: imageCache,
            onStorageFull: onStorageFull,
          ),
          SizedBox(width: compact ? 10 : 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc.nameZh,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: context.ibd.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.ibd.textSecondary,
                  ),
                ),
                if (matchLabel != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    matchLabel!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: context.ibd.brandInk,
                    ),
                  ),
                ],
                if (shown.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final label in shown) _MiniTag(text: label.zh),
                      if (overflow > 0) _MiniTag(text: '+$overflow'),
                    ],
                  ),
                ],
                if (doc.hasNoLabels || doc.hasConflict) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (doc.hasNoLabels) const RecipeNoLabelBadge(),
                      if (doc.hasConflict)
                        RecipeConflictBadge(
                          isAllergen: doc.hasAllergenConflict,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.ibd.surfaceAlt,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          color: context.ibd.textSecondary,
        ),
      ),
    );
  }
}
