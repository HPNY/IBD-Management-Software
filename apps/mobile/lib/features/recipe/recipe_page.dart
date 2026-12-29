// M-27.3 食谱列表与浏览（含 M-27.4 筛选入口、M-27.5 搜索）。
//
// 入口：首页「快捷入口」→ 本页（C-05 已确认不新增底部 Tab）。
// 数据：内容包 → 本地库 → RecipeContentRepository → RecipeQueryDoc 列表；
// 筛选与搜索都是纯函数（core/recipe_query/），页面只负责状态与呈现。

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/recipe/recipe_content_repository.dart';
import '../../core/recipe/recipe_content_status.dart';
import '../../core/recipe/recipe_library.dart';
import '../../core/recipe_query/recipe_query.dart';
import '../../core/ui/cards.dart';
import '../../core/ui/state_views.dart';
import '../../core/ui/theme.dart';
import 'recipe_about_page.dart';
import 'recipe_browse_page.dart';
import 'recipe_detail_page.dart';
import 'recipe_disclaimer.dart';
import 'recipe_filter_sheet.dart';
import 'recipe_widgets.dart';

/// 列表排序方式（需求 5.3 字段规则：名称 / 时长升序 / 标签数降序）。
enum RecipeSort { name, duration, labels }

/// 页面需要的全部数据。
class RecipePageData {
  const RecipePageData({
    required this.docs,
    this.labelBook,
    this.loadResult,
  });

  final List<RecipeQueryDoc> docs;
  final RecipeLabelBook? labelBook;
  final RecipeContentLoadResult? loadResult;

  /// 内容包可读（含「保留上一版本」的情形）。
  bool get isReady => loadResult?.isReady ?? docs.isNotEmpty;
}

/// 生产用的数据装载：启动内容包 → 读检索视图与标签字典。
///
/// 内容包不可读时**不抛异常**，而是返回带 [RecipeContentLoadResult] 的空数据，
/// 由页面展示「损坏 / 未安装」态与修复入口（需求 5.1 状态机）。
Future<RecipePageData> loadRecipePageData() async {
  final result = await RecipeLibrary.instance.bootstrap();
  if (!result.isReady) {
    return RecipePageData(
      docs: const <RecipeQueryDoc>[],
      loadResult: result,
    );
  }
  final repository = RecipeContentRepository();
  return RecipePageData(
    docs: await repository.loadRecipeQueryDocs(),
    labelBook: await repository.loadLabelBook(),
    loadResult: result,
  );
}

typedef RecipePageDataLoader = Future<RecipePageData> Function();

/// 食谱字典首页：列表 + 搜索 + 筛选。
class RecipePage extends StatefulWidget {
  const RecipePage({super.key, this.loadData});

  /// 测试注入；生产为 null，走 [loadRecipePageData]。
  final RecipePageDataLoader? loadData;

  @override
  State<RecipePage> createState() => _RecipePageState();
}

class _RecipePageState extends State<RecipePage> {
  /// 搜索防抖 200 ms（需求 5.5 字段规则）。
  static const Duration _debounceWindow = Duration(milliseconds: 200);

  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  RecipePageData? _data;
  Object? _error;
  bool _loading = true;

  String _query = '';
  RecipeFilterSelection _selection = emptyRecipeFilter();
  bool _globalOr = false;
  RecipeSort _sort = RecipeSort.name;

  /// 图片缓存已满的提示只弹一次（否则几十张卡会各弹一次）。
  bool _storageHintShown = false;

  void _onStorageFull() {
    if (_storageHintShown || !mounted) return;
    _storageHintShown = true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        // 需求 5.1 异常流：存储不足 → 提示清理图片缓存，保留文字数据。
        content: const Text('图片缓存已满，清理后可继续缓存图片（文字内容不受影响）'),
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // 入口守卫：onRetry 在 await repair() 之后调用本方法，页面可能已被 pop。
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data =
          await (widget.loadData?.call() ?? loadRecipePageData());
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

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(_debounceWindow, () {
      if (!mounted) return;
      setState(() => _query = value);
    });
  }

  List<RecipeQueryDoc> get _docs => _data?.docs ?? const <RecipeQueryDoc>[];

  RecipeLabelBook? get _labelBook => _data?.labelBook;

  /// 筛选后的全集（搜索前的底）。
  List<RecipeQueryDoc> get _filtered =>
      applyRecipeFilter(_docs, _selection, globalOr: _globalOr);

  /// 一次算出「当前展示的列表」与「配料命中标注」。
  ///
  /// 评审 S2：这两个量原先都是 getter，而 `itemBuilder` 里每建一张卡就访问一次
  /// `_matchLabels`，等于每张卡都重跑一遍全量搜索。535 道 + 搜索词下单次搜索
  /// 实测 10–14 ms，一帧建 10 张卡就是 100–140 ms（桌面数字），手机端必然掉帧。
  /// 现在每次 build 只算一次，`itemBuilder` 只查表。
  ({List<RecipeQueryDoc> docs, Map<String, String> matchLabels}) _computeView() {
    final filtered = _filtered;
    if (_query.trim().isEmpty) {
      return (docs: _sorted(filtered), matchLabels: const <String, String>{});
    }
    final hits = searchRecipes(filtered, _query);
    return (
      docs: <RecipeQueryDoc>[for (final hit in hits) hit.doc],
      matchLabels: <String, String>{
        for (final hit in hits)
          if (hit.matchLabel != null) hit.doc.id: hit.matchLabel!,
      },
    );
  }

  List<RecipeQueryDoc> _sorted(List<RecipeQueryDoc> input) {
    final out = <RecipeQueryDoc>[...input];
    switch (_sort) {
      case RecipeSort.name:
        out.sort((a, b) {
          final byName = a.nameZh.compareTo(b.nameZh);
          return byName != 0 ? byName : a.id.compareTo(b.id);
        });
      case RecipeSort.duration:
        // 时长未知置底（需求 5.3 异常流）。
        out.sort((a, b) {
          if (a.hasNoDuration && b.hasNoDuration) {
            return a.nameZh.compareTo(b.nameZh);
          }
          if (a.hasNoDuration) return 1;
          if (b.hasNoDuration) return -1;
          final byDuration =
              (a.totalMinutes ?? 0).compareTo(b.totalMinutes ?? 0);
          return byDuration != 0 ? byDuration : a.nameZh.compareTo(b.nameZh);
        });
      case RecipeSort.labels:
        out.sort((a, b) {
          final byLabels = b.labelCount.compareTo(a.labelCount);
          return byLabels != 0 ? byLabels : a.nameZh.compareTo(b.nameZh);
        });
    }
    return out;
  }

  /// 需求 5.3 主流程第 2 条：进入 6 类标签目录，选完把条件带回列表。
  Future<void> _openBrowse() async {
    final labelBook = _labelBook;
    if (labelBook == null) return;
    final result = await showRecipeBrowsePage(
      context: context,
      docs: _docs,
      labelBook: labelBook,
      initialSelection: _selection,
    );
    if (result == null || !mounted) return;
    setState(() {
      _selection = result.selection;
      _globalOr = result.globalOr;
    });
  }
  Future<void> _openFilter() async {
    final labelBook = _labelBook;
    if (labelBook == null) return;
    final result = await showRecipeFilterSheet(
      context: context,
      docs: _docs,
      labelBook: labelBook,
      initialSelection: _selection,
      initialGlobalOr: _globalOr,
    );
    if (result == null || !mounted) return;
    setState(() {
      _selection = result.selection;
      _globalOr = result.globalOr;
    });
  }

  void _openDetail(RecipeQueryDoc doc) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecipeDetailPage(recipeId: doc.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('食谱字典'),
        actions: [
          IconButton(
            tooltip: '内容与存储',
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RecipeAboutPage(),
              ),
            ),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const IbdLoadingView(label: '正在准备食谱字典');
    if (_error != null) {
      return IbdErrorView(
        message: '食谱字典加载失败',
        detail: '$_error',
        onRetry: _load,
      );
    }
    final data = _data;
    if (data == null || !data.isReady) {
      return _buildUnavailable(context, data?.loadResult);
    }
    if (_docs.isEmpty) {
      return IbdEmptyView(
        icon: Icons.menu_book_outlined,
        title: '内容包里还没有食谱',
        message: '可尝试重新导入内置内容包。',
        actionLabel: '重新加载',
        onAction: _load,
      );
    }
    final view = _computeView();
    final visible = view.docs;
    return Column(
      children: [
        _buildSearchBar(context),
        _buildToolbar(context, visible.length),
        if (recipeFilterSize(_selection) > 0) _buildSelectedChips(context),
        Expanded(
          child: visible.isEmpty
              ? _buildNoResult(context)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  // 535 条走 builder，避免一次性构建全部卡片（需求 5.3 主流程第 5 条）。
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final doc = visible[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RecipeCard(
                        doc: doc,
                        labelBook: _labelBook,
                        matchLabel: view.matchLabels[doc.id],
                        onStorageFull: _onStorageFull,
                        onTap: () => _openDetail(doc),
                      ),
                    );
                  },
                ),
        ),
        // 需求 6.1：食谱页底部常驻免责（不随列表滚动消失）。
        const RecipeListDisclaimer(),
      ],
    );
  }

  Widget _buildUnavailable(
    BuildContext context,
    RecipeContentLoadResult? result,
  ) {
    final corrupted = result?.isCorrupted ?? false;
    return IbdErrorView(
      title: corrupted ? '食谱内容已损坏' : '食谱内容不可用',
      message: corrupted
          ? '内容包校验未通过。可以点下面的按钮重新导入内置内容包。'
          : '内容包尚未就绪（${result?.errorCode.code ?? 'unknown'}）。',
      onRetry: () async {
        await RecipeLibrary.instance.repair();
        await _load();
      },
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: TextField(
        controller: _searchController,
        onChanged: _onSearchChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: '搜菜名或配料，如「鸡」「黄油」',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    _debounce?.cancel();
                    setState(() => _query = '');
                  },
                ),
          isDense: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 需求 5.3 主流程第 2 条：顶部必须有「按分类浏览」入口，进入 6 类标签目录。
          // 用 Wrap 而不是 Row + Spacer：两个按钮 + 计数在窄屏/大字体下会溢出。
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _labelBook == null ? null : _openBrowse,
                icon: const Icon(Icons.category_outlined, size: 18),
                label: const Text('按分类浏览'),
              ),
              OutlinedButton.icon(
                onPressed: _labelBook == null ? null : _openFilter,
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(
                  recipeFilterSize(_selection) == 0
                      ? '筛选'
                      : '筛选 ${recipeFilterSize(_selection)}',
                ),
              ),
              Text(
                '共 $count 道',
                style: TextStyle(
                  fontSize: 12,
                  color: context.ibd.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<RecipeSort>(
            segments: const [
              ButtonSegment<RecipeSort>(
                value: RecipeSort.name,
                label: Text('名称'),
              ),
              ButtonSegment<RecipeSort>(
                value: RecipeSort.duration,
                label: Text('时长'),
              ),
              ButtonSegment<RecipeSort>(
                value: RecipeSort.labels,
                label: Text('标签数'),
              ),
            ],
            selected: <RecipeSort>{_sort},
            showSelectedIcon: false,
            onSelectionChanged: (values) =>
                setState(() => _sort = values.first),
          ),
        ],
      ),
    );
  }

  /// 已选条件的分页标签，可逐个移除（需求 5.4 主流程第 4 条）。
  Widget _buildSelectedChips(BuildContext context) {
    final labelBook = _labelBook;
    if (labelBook == null) return const SizedBox.shrink();
    final chips = <Widget>[];
    for (final entry in _selection.entries) {
      for (final tag in entry.value) {
        final name = labelBook.byTagId(tag)?.zh ?? tag;
        chips.add(
          InputChip(
            label: Text(name),
            onDeleted: () => setState(() {
              _selection = recipeFilterWithoutTag(_selection, entry.key, tag);
            }),
          ),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: 6, runSpacing: 6, children: chips),
      ),
    );
  }

  Widget _buildNoResult(BuildContext context) {
    final searching = _query.trim().isNotEmpty;
    final recommended = recommendedRecipes(_docs);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        IbdEmptyInline(
          icon: searching
              ? Icons.search_off_rounded
              : Icons.filter_alt_off_outlined,
          message: searching
              ? '没有找到含「$_query」的食谱。可以换个词，或只搜菜名里的一段。'
              : '当前筛选条件下没有食谱，去掉一个条件试试。',
          actionLabel: '清空',
          onAction: () => setState(() {
            _searchController.clear();
            _debounce?.cancel();
            _query = '';
            _selection = emptyRecipeFilter();
          }),
        ),
        const SizedBox(height: 16),
        if (recommended.isNotEmpty) ...[
          const IbdSectionHeader('可以先看看这些'),
          for (final doc in recommended)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: RecipeCard(
                doc: doc,
                labelBook: _labelBook,
                onTap: () => _openDetail(doc),
              ),
            ),
        ],
      ],
    );
  }
}
