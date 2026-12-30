// M-27.8 合规署名与免责 + M-27.1「内容与存储」（版本查看、图片缓存清理）。
//
// 需求 6.2：关于页读 manifest 展示来源与提供方；需求 5.1：设置里可看内容包版本、
// 可清理图片缓存（上限 150 MB，按最近使用淘汰）。内容包损坏时给出修复入口。

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../core/recipe/images/recipe_image_cache.dart';
import '../../core/recipe/images/recipe_image_cache_factory.dart';
import '../../core/recipe/recipe_content_status.dart';
import '../../core/recipe/recipe_library.dart';
import '../../core/recipe/recipe_content_repository.dart';
import '../../core/recipe/recipe_manifest.dart';
import '../../core/recipe/recipe_pack_syncer.dart';
import '../../core/recipe/recipe_update.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';

/// 内置内容包清单在资产包里的路径（与 `pubspec.yaml` 的 assets 声明一致）。
const String kRecipeManifestAssetPath = 'assets/recipe/manifest.json';

/// 清单读不到时的兜底文案（与 manifest.translation_note 同值）。
const String kRecipeTranslationNoteFallback = '内容已翻译，如有疑问请以原文为准';

typedef RecipeManifestLoader = Future<RecipeBundleManifest?> Function();

/// 来源分布 + 提供方分布（需求 6.2）。
class RecipeDistributions {
  const RecipeDistributions({
    this.sources = const <RecipeSourceCount>[],
    this.providers = const <RecipeSourceCount>[],
  });

  final List<RecipeSourceCount> sources;
  final List<RecipeSourceCount> providers;

  bool get isEmpty => sources.isEmpty && providers.isEmpty;
}

typedef RecipeDistributionLoader = Future<RecipeDistributions> Function();

/// 生产用的分布装载：按 source / provider 在库里聚合。
Future<RecipeDistributions> loadRecipeDistributions() async {
  try {
    final repository = RecipeContentRepository();
    final sources = await repository.loadSourceDistribution();
    final providers = await repository.loadProviderDistribution();
    return RecipeDistributions(sources: sources, providers: providers);
  } catch (_) {
    // 内容包未就绪时分布读不到：页面仍要显示版本与修复入口。
    return const RecipeDistributions();
  }
}

/// 生产用的清单装载：直接读内置资产包（离线、不依赖数据库）。
Future<RecipeBundleManifest?> loadRecipeManifest() async {
  try {
    final data = await rootBundle.load(kRecipeManifestAssetPath);
    return RecipeBundleManifest.parse(data.buffer.asUint8List());
  } catch (_) {
    // 清单读不到时页面仍要能显示状态与修复入口，不抛异常。
    return null;
  }
}

/// 字节数的人类可读格式（KB / MB）。
String recipeBytesLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// 关于页：内容与存储。
class RecipeAboutPage extends StatefulWidget {
  const RecipeAboutPage({
    super.key,
    this.loadManifest,
    this.loadDistributions,
    this.imageCache,
    this.updateChecker,
    this.onDownloadUpdate,
  });

  final RecipeManifestLoader? loadManifest;

  /// 测试注入；生产走 [loadRecipeDistributions]。
  final RecipeDistributionLoader? loadDistributions;

  /// 测试注入；生产走 [createRecipeImageCache]。
  final RecipeImageCache? imageCache;

  /// 内容包更新检查器（测试注入）。
  ///
  /// 生产默认走 `RecipeLibrary.instance.updateChecker`（M-28 由 App 壳注入真的
  /// `RecipePackUpdateChecker`）；两者都没有时才回落 [NoopRecipeUpdateChecker]。
  final RecipeUpdateChecker? updateChecker;

  /// 用户确认下载后的回调（测试注入）。默认实现只提示「增量包服务未配置」。
  final Future<void> Function(RecipeBundleUpdate update)? onDownloadUpdate;

  @override
  State<RecipeAboutPage> createState() => _RecipeAboutPageState();
}

class _RecipeAboutPageState extends State<RecipeAboutPage> {
  RecipeBundleManifest? _manifest;
  RecipeImageCacheStats? _stats;
  RecipeContentLoadResult? _loadResult;
  bool _loading = true;
  bool _clearing = false;

  RecipeDistributions? _distributions;

  RecipeBundleUpdate? _update;

  /// 「重新导入」进行中：按钮变文案，且重复点击直接忽略。
  bool _repairing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // _load 由 initState、修复、清理缓存三处调用，后两处都在 await 之后；
    // 页面若在这期间被 pop，无条件的 setState 会抛
    // 「setState() called after dispose()」。
    if (!mounted) return;
    setState(() => _loading = true);
    final manifest =
        await (widget.loadManifest?.call() ?? loadRecipeManifest());
    final distributions =
        await (widget.loadDistributions?.call() ?? loadRecipeDistributions());
    // 需求 5.1 主流程第 5 条：有新内容包时提示更新（需用户同意，默认仅 Wi-Fi）。
    RecipeBundleUpdate? update;
    try {
      final checker = widget.updateChecker ??
          RecipeLibrary.instance.updateChecker ??
          const NoopRecipeUpdateChecker();
      final found = await checker.check(manifest?.version ?? '');
      if (found != null &&
          isRecipeUpdateNewer(found, manifest?.version ?? '')) {
        update = found;
      }
    } catch (_) {
      // 检查失败不打扰用户（离线字典，更新是可选增强）。
      update = null;
    }
    final result = RecipeLibrary.instance.lastResult;
    RecipeImageCacheStats? stats;
    try {
      final cache = widget.imageCache ?? await createRecipeImageCache();
      stats = await cache.stats();
    } catch (_) {
      stats = null;
    }
    if (!mounted) return;
    setState(() {
      _manifest = manifest;
      _stats = stats;
      _distributions = distributions;
      _update = update;
      _loadResult = result;
      _loading = false;
    });
  }

  Future<void> _repair() async {
    // 防重复点击：导入是「删表重写」，并发触发没有意义且会互相干扰。
    // 数据层的 repair() 也有单飞，这里是 UI 侧的第二道。
    if (_repairing) return;
    setState(() => _repairing = true);
    try {
      final result = await RecipeLibrary.instance.repair();
      await _load();
      if (!mounted) return;
      // 评审 S1：repair() 可能返回 corrupted / repairFailed（内置包持续损坏）。
      // 无条件提示「已重新导入」就是「UI 显示成功但实际未生效」。
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.isReady
                ? '已重新导入内置内容包'
                : '修复未成功（${result.errorCode.code}）：${result.message}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _repairing = false);
    }
  }

  Future<void> _clearImageCache() async {
    setState(() => _clearing = true);
    try {
      final cache = widget.imageCache ?? await createRecipeImageCache();
      final result = await cache.clearCache();
      if (!mounted) return;
      // 评审 S3：failedFiles > 0 时不能说「已清理」。
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.ok
                ? '已清理 ${recipeBytesLabel(result.freedBytes)} 图片缓存'
                : '清理了 ${recipeBytesLabel(result.freedBytes)}，'
                    '另有 ${result.failedFiles} 个文件未能删除',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('清理失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _clearing = false);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('内容与存储')),
      body: _loading
          ? const IbdLoadingView(label: '正在读取内容包信息')
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _updateCard(context),
                _bundleCard(context),
                _imageCacheCard(context),
                _sourceCard(context),
              ],
            ),
    );
  }

  /// 需求 5.1 主流程第 5 条：有新内容包时提示更新，需用户同意（默认仅 Wi-Fi）。
  Widget _updateCard(BuildContext context) {
    final update = _update;
    if (update == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: IbdCard(
        radius: 16,
        color: context.ibd.brandSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update_alt_rounded,
                  size: 18,
                  color: context.ibd.brandInk,
                ),
                const SizedBox(width: 6),
                Text(
                  '发现新版本 ${update.version}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.ibd.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              update.releaseNote ?? '内容包已更新，包含食谱与标签的修订。',
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: context.ibd.textSecondary,
              ),
            ),
            if (update.sizeBytes > 0) ...[
              const SizedBox(height: 4),
              Text(
                '体积约 ${update.sizeLabel}，需你确认后才会开始下载。',
                style: TextStyle(
                  fontSize: 11,
                  color: context.ibd.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _confirmUpdate(update),
              icon: const Icon(Icons.download_rounded, size: 16),
              label: const Text('下载更新'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmUpdate(RecipeBundleUpdate update) async {
    // 需求 5.1：需用户同意。
    //
    // 如实说明（与需求原文的偏差）：需求写「默认仅 Wi-Fi」，但项目没有
    // connectivity_plus，无法判定当前网络类型——**不假装能判定**，改成如实提示
    // 「请留意流量」。二次确认本身保留。
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: dialogContext.ibd.surface,
        title: Text('下载内容包 ${update.version}？'),
        content: Text(
          '下载后立即生效。'
          '${update.sizeBytes > 0 ? '体积约 ${update.sizeLabel}，' : ''}'
          '请留意移动网络流量。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('以后再说'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('下载'),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;
    final onDownload = widget.onDownloadUpdate;
    if (onDownload != null) {
      await onDownload(update);
      return;
    }
    // M-28 生产实现：真的下载、校验、换源。
    // 同步器未配置时如实说明——不谎称「已下载」或把责任推给 App 商店。
    if (RecipeLibrary.instance.packSyncer == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('内容包同步尚未配置，请通过 App 商店更新到新版本')),
      );
      return;
    }
    final result = await RecipeLibrary.instance.syncPack();
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_syncMessage(result))),
    );
  }

  /// 同步结果的人类可读文案。判定用 [RecipePackSyncResult.status]，不按文案判断。
  static String _syncMessage(RecipePackSyncResult result) {
    switch (result.status) {
      case RecipePackSyncStatus.updated:
        return '已更新到内容包 ${result.version}';
      case RecipePackSyncStatus.upToDate:
        return '已经是最新版本（${result.version ?? '未知'}）';
      case RecipePackSyncStatus.noRelease:
        return '服务端还没有发布内容包';
      case RecipePackSyncStatus.minAppVersionTooHigh:
        return '内容包 ${result.version ?? ''} 需要更高版本的 App';
      case RecipePackSyncStatus.failed:
        return '更新失败：${result.message}';
    }
  }

  Widget _bundleCard(BuildContext context) {
    final manifest = _manifest;
    final result = _loadResult;
    final corrupted = result?.isCorrupted ?? false;
    return _card(
      context,
      title: '食谱内容包',
      children: [
        _row(context, '版本', manifest?.version ?? '未知'),
        _row(context, '食谱数',
            manifest == null ? '未知' : '${manifest.recipeCount} 道'),
        _row(
            context,
            '标签数',
            manifest == null
                ? '未知'
                : '${manifest.labelCount} 项 / ${manifest.labelCategoryCount} 类'),
        _row(
            context,
            '授权模式',
            manifest?.contentMode == 'excerpt'
                ? '仅配料摘要（excerpt）'
                : '内置全文（full）'),
        _row(context, '发布时间', manifest?.publishedAt ?? '未知'),
        if (result != null) ...[
          const SizedBox(height: 6),
          _row(context, '当前状态', _statusLabel(result)),
        ],
        if (corrupted) ...[
          const SizedBox(height: 10),
          IbdInlineError(
            message: '内容包校验未通过，当前不可读。',
            retryLabel: _repairing ? '正在重新导入…' : '重新导入内置内容包',
            onRetry: _repair,
          ),
        ],
      ],
    );
  }

  String _statusLabel(RecipeContentLoadResult result) {
    if (result.isReady && result.fellBackToPreviousVersion) {
      return '就绪（保留上一版本）';
    }
    if (result.isReady) return '就绪';
    if (result.isCorrupted) return '损坏';
    return '不可用（${result.errorCode.code}）';
  }

  Widget _imageCacheCard(BuildContext context) {
    final stats = _stats;
    return _card(
      context,
      title: '图片缓存',
      children: [
        if (stats == null)
          Text(
            '暂时读不到图片缓存信息。',
            style: TextStyle(fontSize: 12.5, color: context.ibd.textSecondary),
          )
        else ...[
          _row(context, '已用',
              '${recipeBytesLabel(stats.totalBytes)} / ${recipeBytesLabel(stats.maxBytes)}'),
          _row(context, '文件数', '${stats.fileCount} 张'),
          const SizedBox(height: 6),
          Text(
            '图片不随 App 内置，首次查看时下载并缓存；超出上限按最近使用时间淘汰，只删图片，不动文字数据。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: context.ibd.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _clearing ? null : _clearImageCache,
            icon: const Icon(Icons.delete_sweep_outlined, size: 16),
            label: Text(_clearing ? '清理中…' : '清理图片缓存'),
          ),
        ],
      ],
    );
  }

  Widget _sourceCard(BuildContext context) {
    final manifest = _manifest;
    return _card(
      context,
      title: '内容与署名',
      children: [
        // 需求 6.2：内容项目名（manifest 的笼统署名）与逐条来源分布是两件事，
        // 都要展示——前者说明「这是谁的内容项目」，后者说明「每条内容来自哪里」。
        _row(context, '内容项目', manifest?.sourceName ?? '未提供'),
        _row(context, '项目提供方', manifest?.provider ?? '未提供'),
        ..._distributionRows(context, '来源分布',
            _distributions?.sources ?? const <RecipeSourceCount>[]),
        ..._distributionRows(context, '提供方分布',
            _distributions?.providers ?? const <RecipeSourceCount>[]),
        if (manifest?.sourceUrl != null)
          _row(context, '官网', manifest!.sourceUrl!),
        const SizedBox(height: 6),
        Text(
          manifest?.translationNote ?? kRecipeTranslationNoteFallback,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.45,
            color: context.ibd.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context, {
    required String title,
    required List<Widget> children,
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
            ...children,
          ],
        ),
      ),
    );
  }

  /// 需求 6.2 的来源/提供方分布：每行「名称  数量 道」，按数量降序（查询侧已排序）。
  List<Widget> _distributionRows(
    BuildContext context,
    String label,
    List<RecipeSourceCount> items,
  ) {
    if (items.isEmpty) return const <Widget>[];
    final total = items.fold<int>(0, (sum, item) => sum + item.count);
    return <Widget>[
      _row(context, label,
          items.map((item) => '${item.name} ${item.count}').join(' · ')),
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          '合计 $total 道（按内容包逐条统计）',
          style: TextStyle(
            fontSize: 11,
            color: context.ibd.textSecondary,
          ),
        ),
      ),
    ];
  }

  Widget _row(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: context.ibd.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: context.ibd.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
