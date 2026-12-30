// M-27.4 / M-27.5 的纯函数口径（不依赖 Flutter，可单测）。
//
// 只做「按标签缩小范围」与「按名称/配料文本搜索」两件事：不读库、不联网、
// 不产生任何持久化用户数据（M-27 是只读字典，明确不做收藏、最近查看、筛选历史）。
//
// 筛选口径（需求 5.4）：类内 OR 固定、类间 AND 固定，可切全局 OR；
//   某类全不选则该类不参与约束（不是「无结果」）。
// 搜索口径（需求 5.5）：子串匹配、英文不区分大小写、空格拆词且全词 AND；
//   不做分词、拼音与模糊正则——走的是字面子串比较，特殊字符天然安全。

/// 结果过少提示阈值（需求 5.4 异常流：低于 10 道提示「结果较少，可放宽条件」）。
const int kRecipeFewResultsThreshold = 10;

/// 「匹配配料：某某」最多列出的配料条数，超出的用「等」收尾。
const int kRecipeSearchMatchLabelLimit = 2;

/// 无结果空态推荐的食谱条数（需求 5.5 异常流：推荐 3 道高覆盖食谱）。
const int kRecipeSearchRecommendLimit = 3;

/// 「带同样标签的菜」取几道（需求 5.7 / M-27.7）。
const int kRecipeRelatedLimit = 6;

/// conflict_flags 里是否含 allergen 级别。
///
/// 解析失败（非 List / 元素非 Map / 无 level）一律按「不是过敏原型」处理：
/// 宁可弱色提示，也不要把偏好型渲染成过敏警示。
bool _hasAllergenFlag(Object? rawFlags) {
  if (rawFlags is! List) return false;
  for (final flag in rawFlags) {
    if (flag is Map && flag['level'] == 'allergen') return true;
  }
  return false;
}

/// 参与检索的食谱视图：只取检索需要的字段，数据层与 UI 各自映射到它，
/// 避免纯函数依赖具体模型或数据库。
class RecipeQueryDoc {
  const RecipeQueryDoc({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.labelIds,
    this.ingredientsZh = const <String>[],
    this.ingredientsEn = const <String>[],
    this.servings,
    this.totalMinutes,
    this.imageUrl,
    this.sourceName,
    this.provider,
    this.sourceUrl,
    this.hasConflict = false,
    this.hasAllergenConflict = false,
  });

  /// 从内容包字段构造（键名与 `assets/recipe/recipes.json` 一致）。
  factory RecipeQueryDoc.fromBundle(Map<String, dynamic> json) {
    String? asText(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    num? asNum(Object? value) {
      if (value is num) return value;
      if (value is String) return num.tryParse(value.trim());
      return null;
    }

    final zh = <String>[];
    final en = <String>[];
    final raw = json['ingredients'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final textZh = item['text_zh'];
        final textEn = item['text'];
        if (textZh is String && textZh.trim().isNotEmpty) {
          zh.add(textZh.trim());
        }
        if (textEn is String && textEn.trim().isNotEmpty) {
          en.add(textEn.trim());
        }
      }
    }
    final rawLabels = json['label_ids'];
    final rawFlags = json['conflict_flags'];
    return RecipeQueryDoc(
      id: '${json['id'] ?? ''}',
      nameZh: '${json['name_zh'] ?? ''}',
      nameEn: '${json['name_en'] ?? ''}',
      labelIds: <String>[
        if (rawLabels is List)
          for (final tag in rawLabels) '$tag',
      ],
      ingredientsZh: zh,
      ingredientsEn: en,
      servings: asNum(json['servings']),
      totalMinutes: asNum(json['total_minutes']),
      imageUrl: asText(json['image_url']),
      sourceName: asText(json['source_name']),
      provider: asText(json['provider']),
      sourceUrl: asText(json['source_url']),
      // 需求 5.8：冲突食谱带角标，且**不因提示而从结果中移除**。
      hasConflict: rawFlags is List && rawFlags.isNotEmpty,
      // 需求 5.8 主流程第 5 条：冲突分两档（过敏原型 / 偏好型）。
      // 列表卡片必须按真实档位选色——把「无乳糖」这类偏好型渲染成红色
      // 过敏警示属于过度告警，会训练用户忽略角标。
      hasAllergenConflict: _hasAllergenFlag(rawFlags),
    );
  }

  final String id;
  final String nameZh;
  final String nameEn;
  final List<String> labelIds;

  /// 中文配料文本：用于中文检索与「匹配配料」标注。
  final List<String> ingredientsZh;

  /// 英文配料原文：仅用于英文检索，不用于标注。
  final List<String> ingredientsEn;

  /// 份数（照录原文，本版不做换算）。
  final num? servings;

  /// 总时长（分钟）；null 表示「时长未知」（80 道）。
  final num? totalMinutes;

  /// 图片外链；运行时按需下载缓存，不进内容包（C-03）。
  final String? imageUrl;

  final String? sourceName;
  final String? provider;

  /// 官网原文链接。
  final String? sourceUrl;

  /// 是否带标签一致性角标（M-27.11）；带角标不影响是否出现在结果里。
  final bool hasConflict;

  /// 角标里是否含**过敏原型**级别（甲壳类/坚果/麸质/大豆…）。
  ///
  /// 为 false 时即使有角标也只是偏好型（如无乳糖），UI 应用弱色而不是危险色。
  final bool hasAllergenConflict;

  /// 需求 5.3：无时长显示「时长未知」，按时长排序时置底。
  bool get hasNoDuration => totalMinutes == null;

  /// 需求 5.6 / 数据缺陷 DF-12：超过 1 天显示「超过 1 天」。
  bool get durationAboveOneDay => totalMinutes != null && totalMinutes! > 1440;

  /// 需求 5.6：份数超过 12 时照录并标注「共 N 份」，避免被误读为单人份。
  bool get servingsAboveTwelve => servings != null && servings! > 12;

  /// 标签数（需求 5.3：无标签显示「标签整理中」；无结果推荐按覆盖数取）。
  int get labelCount => labelIds.length;

  /// 需求 5.3：4 道无标签食谱在卡片上显示「标签整理中」，仍可打开。
  bool get hasNoLabels => labelIds.isEmpty;

  bool hasLabel(String tagId) => labelIds.contains(tagId);
}

/// 已选条件：分类 ID → 该分类下选中的标签 ID。
///
/// 空集合的分类表示「该类全不选」，不参与约束。
typedef RecipeFilterSelection = Map<String, Set<String>>;

/// 空条件（未筛选）。
RecipeFilterSelection emptyRecipeFilter() => <String, Set<String>>{};

/// 已选标签总数。
int recipeFilterSize(RecipeFilterSelection selection) =>
    selection.values.fold(0, (sum, tags) => sum + tags.length);

/// 勾选 / 取消勾选一个标签，返回新条件（不修改传入对象）。
RecipeFilterSelection recipeFilterWithTag(
  RecipeFilterSelection selection,
  String categoryId,
  String tagId, {
  required bool selected,
}) {
  final next = <String, Set<String>>{
    for (final entry in selection.entries)
      if (entry.value.isNotEmpty) entry.key: {...entry.value},
  };
  final tags = next.putIfAbsent(categoryId, () => <String>{});
  if (selected) {
    tags.add(tagId);
  } else {
    tags.remove(tagId);
    if (tags.isEmpty) next.remove(categoryId);
  }
  return next;
}

/// 移除一个已选标签（结果数应单调不减，需求 5.4 验收第 5 条）。
RecipeFilterSelection recipeFilterWithoutTag(
  RecipeFilterSelection selection,
  String categoryId,
  String tagId,
) =>
    recipeFilterWithTag(selection, categoryId, tagId, selected: false);

/// 清空某一类。
RecipeFilterSelection recipeFilterWithoutCategory(
  RecipeFilterSelection selection,
  String categoryId,
) {
  final next = <String, Set<String>>{
    for (final entry in selection.entries)
      if (entry.key != categoryId && entry.value.isNotEmpty)
        entry.key: {...entry.value},
  };
  return next;
}

/// 是否满足筛选条件。
///
/// 类内 OR、类间 AND；[globalOr] 为 true 时改为「任一满足」。
/// 某类全不选（空集合）则该类不参与约束。
bool recipeMatchesFilter(
  RecipeQueryDoc doc,
  RecipeFilterSelection selection, {
  bool globalOr = false,
}) {
  final active = <Set<String>>[
    for (final tags in selection.values)
      if (tags.isNotEmpty) tags,
  ];
  if (active.isEmpty) return true;

  if (globalOr) {
    for (final tags in active) {
      for (final tag in tags) {
        if (doc.hasLabel(tag)) return true;
      }
    }
    return false;
  }

  for (final tags in active) {
    var hit = false;
    for (final tag in tags) {
      if (doc.hasLabel(tag)) {
        hit = true;
        break;
      }
    }
    if (!hit) return false;
  }
  return true;
}

/// 按条件过滤，保持传入顺序（列表已按中文名排序，需求 5.3）。
List<RecipeQueryDoc> applyRecipeFilter(
  List<RecipeQueryDoc> docs,
  RecipeFilterSelection selection, {
  bool globalOr = false,
}) =>
    <RecipeQueryDoc>[
      for (final doc in docs)
        if (recipeMatchesFilter(doc, selection, globalOr: globalOr)) doc,
    ];

/// 只算结果数（面板底部实时显示「符合条件 N 道」，不构造列表）。
int countRecipeFilter(
  List<RecipeQueryDoc> docs,
  RecipeFilterSelection selection, {
  bool globalOr = false,
}) {
  var count = 0;
  for (final doc in docs) {
    if (recipeMatchesFilter(doc, selection, globalOr: globalOr)) count++;
  }
  return count;
}

/// 一条可放宽项：去掉某个已选标签后的结果数。
class RecipeFilterRelaxation {
  const RecipeFilterRelaxation({
    required this.categoryId,
    required this.tagId,
    required this.count,
  });

  final String categoryId;
  final String tagId;
  final int count;

  /// 去掉该条件后能否查到食谱。
  bool get isUsable => count > 0;
}

/// 逐个移除一个已选条件后的结果数，按结果数降序（并列按分类、标签 ID 稳定排序）。
///
/// 需求 5.4：结果为 0 时「列出『去掉任一条件后的结果数』供一键放宽」。
List<RecipeFilterRelaxation> recipeFilterRelaxations(
  List<RecipeQueryDoc> docs,
  RecipeFilterSelection selection, {
  bool globalOr = false,
}) {
  final out = <RecipeFilterRelaxation>[];
  for (final entry in selection.entries) {
    for (final tag in entry.value) {
      final next = recipeFilterWithoutTag(selection, entry.key, tag);
      out.add(RecipeFilterRelaxation(
        categoryId: entry.key,
        tagId: tag,
        count: countRecipeFilter(docs, next, globalOr: globalOr),
      ));
    }
  }
  out.sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    if (byCount != 0) return byCount;
    final byCategory = a.categoryId.compareTo(b.categoryId);
    if (byCategory != 0) return byCategory;
    return a.tagId.compareTo(b.tagId);
  });
  return out;
}

/// 取第一个结果数大于 0 的放宽方案（需求 5.4 验收第 3 条）；全为 0 返回 null。
RecipeFilterRelaxation? bestRecipeFilterRelaxation(
  List<RecipeQueryDoc> docs,
  RecipeFilterSelection selection, {
  bool globalOr = false,
}) {
  for (final item
      in recipeFilterRelaxations(docs, selection, globalOr: globalOr)) {
    if (item.isUsable) return item;
  }
  return null;
}

/// 结果过少（默认低于 [threshold] 道）时给出最近的一个可放宽项；结果足够则返回 null。
///
/// 需求 5.4 异常流：「结果过少（低于 10 道）→ 提示『结果较少，可放宽条件』，
/// 并给出最近的一个可放宽项」。
RecipeFilterRelaxation? suggestRecipeFilterRelaxation(
  List<RecipeQueryDoc> docs,
  RecipeFilterSelection selection, {
  bool globalOr = false,
  int threshold = kRecipeFewResultsThreshold,
}) {
  final current = countRecipeFilter(docs, selection, globalOr: globalOr);
  if (current >= threshold) return null;
  for (final item
      in recipeFilterRelaxations(docs, selection, globalOr: globalOr)) {
    if (item.isUsable) return item;
  }
  return null;
}

/// 拉丁字母去重音（á→a、í→i、ñ→n …）。
///
/// 需求 5.5 要求「英文不区分大小写」；此处进一步让不带重音的输入
/// （如 `aji`）也能命中 `Ají`，属于子串匹配的宽松化，不改变中文口径。
const Map<String, String> _kLatinFold = <String, String>{
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ą': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ĕ': 'e',
  'ė': 'e',
  'ę': 'e',
  'ě': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ĭ': 'i',
  'į': 'i',
  'ı': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ō': 'o',
  'ŏ': 'o',
  'ő': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ŭ': 'u',
  'ů': 'u',
  'ű': 'u',
  'ų': 'u',
  'ñ': 'n',
  'ń': 'n',
  'ň': 'n',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'š': 's',
  'ś': 's',
  'ş': 's',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
  'ý': 'y',
  'ÿ': 'y',
  'ğ': 'g',
  'ĝ': 'g',
  'ł': 'l',
  'ľ': 'l',
  'ŕ': 'r',
  'ř': 'r',
  'ť': 't',
  'ţ': 't',
  'ď': 'd',
  'đ': 'd',
  'æ': 'ae',
  'œ': 'oe',
  'ß': 'ss',
};

/// 小写 + 去重音，用于不区分大小写与重音的匹配。
String foldForSearch(String input) {
  final buffer = StringBuffer();
  for (final rune in input.toLowerCase().runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_kLatinFold[ch] ?? ch);
  }
  return buffer.toString();
}

/// 空格拆词（全词 AND）：去空、去重、保持输入顺序。
List<String> parseSearchTerms(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'\s+'))) {
    final term = part.trim();
    if (term.isEmpty) continue;
    if (out.contains(term)) continue;
    out.add(term);
  }
  return out;
}

/// 一条搜索命中：名称命中优先，只有配料命中时标注来源（需求 5.5 主流程第 3 条）。
class RecipeSearchHit {
  const RecipeSearchHit({
    required this.doc,
    required this.nameMatched,
    this.ingredientMatches = const <String>[],
  });

  final RecipeQueryDoc doc;

  /// 所有搜索词都在名称（中/英）里命中。
  final bool nameMatched;

  /// 命中的配料原文（仅名称未全命中时填充）。
  final List<String> ingredientMatches;

  /// 只命中配料：卡片需要标注来源，避免用户以为名称包含该词。
  bool get ingredientOnly => !nameMatched && ingredientMatches.isNotEmpty;

  /// 「匹配配料：某某、某某 等」；名称已命中时不返回标注。
  String? get matchLabel {
    if (!ingredientOnly) return null;
    final shown =
        ingredientMatches.take(kRecipeSearchMatchLabelLimit).join('、');
    final more =
        ingredientMatches.length > kRecipeSearchMatchLabelLimit ? ' 等' : '';
    return '匹配配料：$shown$more';
  }
}

bool _containsTerm(String haystack, String term) =>
    foldForSearch(haystack).contains(foldForSearch(term));

/// 按名称或配料文本搜索。
///
/// 匹配范围：中文名、英文名、配料文本（中/英）；每个词都必须在食谱内某处命中
/// （多词 AND）。结果排序：名称命中的在前，仅配料命中的在后，组内保持传入顺序。
/// 空关键词返回空列表（调用方据此显示「空」态而非「无结果」）。
List<RecipeSearchHit> searchRecipes(
  List<RecipeQueryDoc> docs,
  String rawQuery,
) {
  final terms = parseSearchTerms(rawQuery);
  if (terms.isEmpty) return const <RecipeSearchHit>[];

  final nameFirst = <RecipeSearchHit>[];
  final ingredientOnly = <RecipeSearchHit>[];

  for (final doc in docs) {
    var allHit = true;
    var nameHitCount = 0;
    final ingredientHits = <String>[];

    for (final term in terms) {
      final inName =
          _containsTerm(doc.nameZh, term) || _containsTerm(doc.nameEn, term);
      final inIngredients = <String>[];
      for (final text in doc.ingredientsZh) {
        if (_containsTerm(text, term)) inIngredients.add(text);
      }
      for (final text in doc.ingredientsEn) {
        if (_containsTerm(text, term)) inIngredients.add(text);
      }
      if (!inName && inIngredients.isEmpty) {
        allHit = false;
        break;
      }
      if (inName) nameHitCount++;
      for (final text in inIngredients) {
        if (!ingredientHits.contains(text)) ingredientHits.add(text);
      }
    }

    if (!allHit) continue;

    final nameMatched = nameHitCount == terms.length;
    final hit = RecipeSearchHit(
      doc: doc,
      nameMatched: nameMatched,
      ingredientMatches: nameMatched
          ? const <String>[]
          : List<String>.unmodifiable(ingredientHits),
    );
    (nameMatched ? nameFirst : ingredientOnly).add(hit);
  }

  return <RecipeSearchHit>[...nameFirst, ...ingredientOnly];
}

/// 无结果空态的推荐：标签覆盖最多的 N 道（并列按中文名稳定排序）。
List<RecipeQueryDoc> recommendedRecipes(
  List<RecipeQueryDoc> docs, {
  int limit = kRecipeSearchRecommendLimit,
}) {
  if (docs.isEmpty || limit <= 0) return const <RecipeQueryDoc>[];
  final sorted = <RecipeQueryDoc>[...docs]..sort((a, b) {
      final byLabels = b.labelCount.compareTo(a.labelCount);
      if (byLabels != 0) return byLabels;
      return a.nameZh.compareTo(b.nameZh);
    });
  return sorted.take(limit).toList(growable: false);
}

/// 一道相关食谱与它的共同标签数。
class RecipeRelatedHit {
  const RecipeRelatedHit({
    required this.doc,
    required this.sharedLabelCount,
  });

  final RecipeQueryDoc doc;

  /// 与目标食谱共有的标签个数（至少 1，0 的已被过滤掉）。
  final int sharedLabelCount;
}

/// 同标签相关食谱（需求 5.7 / M-27.7）。
///
/// 排序：共同标签数降序 → 中文名升序 → id 升序。后两级是**可复现**的保证：
/// 需求要求「并列时按中文名排序，保证结果可复现」，同名的极端情况再用 id 兜底。
/// 共同标签为 0 的一律不返回，调用方据此不渲染该区块。
List<RecipeRelatedHit> relatedRecipes(
  List<RecipeQueryDoc> docs,
  String recipeId, {
  int limit = kRecipeRelatedLimit,
}) {
  if (limit <= 0) return const <RecipeRelatedHit>[];

  RecipeQueryDoc? source;
  for (final doc in docs) {
    if (doc.id == recipeId) {
      source = doc;
      break;
    }
  }
  if (source == null || source.labelIds.isEmpty) {
    return const <RecipeRelatedHit>[];
  }

  final sourceLabels = source.labelIds.toSet();
  final out = <RecipeRelatedHit>[];
  for (final doc in docs) {
    if (doc.id == recipeId) continue;
    var shared = 0;
    for (final tag in doc.labelIds) {
      if (sourceLabels.contains(tag)) shared++;
    }
    if (shared == 0) continue;
    out.add(RecipeRelatedHit(doc: doc, sharedLabelCount: shared));
  }

  out.sort((a, b) {
    final byShared = b.sharedLabelCount.compareTo(a.sharedLabelCount);
    if (byShared != 0) return byShared;
    final byName = a.doc.nameZh.compareTo(b.doc.nameZh);
    if (byName != 0) return byName;
    return a.doc.id.compareTo(b.doc.id);
  });
  return out.take(limit).toList(growable: false);
}
