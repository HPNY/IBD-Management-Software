// M-27 食谱字典库的只读模型（纯 Dart，不依赖 Flutter 与数据库）。
//
// 分工：
//   recipe_query.dart —— 列表 / 筛选 / 搜索的读模型 `RecipeQueryDoc` 与纯函数；
//   recipe_models.dart —— 详情页与字典的读模型（本文件）。
//
// 每个模型都有 `fromBundle`：既能直接吃内容包 JSON，也能吃内容表读出来的同结构
// Map，因此数据层换实现（内置资产包 / 本地库）不需要改模型与 UI。

/// 冲突标记的严重度：过敏原型（甲壳类、坚果、麸质、大豆…）。
const String kRecipeConflictLevelAllergen = 'allergen';

/// 冲突标记的严重度：偏好型（无脂、无酒精、无红肉…）。
const String kRecipeConflictLevelPreference = 'preference';

/// 标签与配料冲突标记（M-27.11）。打包阶段离线算好，运行时只读、不重算。
class RecipeConflictFlag {
  const RecipeConflictFlag({
    required this.tagId,
    required this.level,
    this.evidence = const <String>[],
  });

  factory RecipeConflictFlag.fromBundle(Map<String, dynamic> json) {
    final raw = json['evidence'];
    return RecipeConflictFlag(
      tagId: '${json['tag_id'] ?? ''}',
      level: '${json['level'] ?? kRecipeConflictLevelPreference}',
      evidence: <String>[
        if (raw is List)
          for (final item in raw)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      ],
    );
  }

  final String tagId;

  /// [kRecipeConflictLevelAllergen] / [kRecipeConflictLevelPreference]。
  final String level;

  /// 命中的配料原文（需求 5.8 字段规则：`evidence`）。
  final List<String> evidence;

  /// 过敏原型比偏好型更严重，UI 据此决定角标强调程度。
  bool get isAllergen => level == kRecipeConflictLevelAllergen;
}

/// 一条配料（照录原文，不做单位归一，需求 5.6 / 数据字典）。
class RecipeIngredient {
  const RecipeIngredient({
    this.quantity,
    this.unit,
    this.grams,
    this.text,
    this.textZh,
  });

  factory RecipeIngredient.fromBundle(Map<String, dynamic> json) {
    double? asDouble(Object? value) {
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value.trim());
      return null;
    }

    String? asText(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return RecipeIngredient(
      quantity: asDouble(json['quantity']),
      unit: asText(json['unit']),
      grams: asDouble(json['grams']),
      text: asText(json['text']),
      textZh: asText(json['text_zh']),
    );
  }

  /// 数量；`0` 表示「适量/少许」，源数据如此，不做换算。
  final double? quantity;

  /// 原始单位。源数据里有 756 条是占位符 `<unit>`、485 条为空、21 条误填食物名词。
  final String? unit;

  final double? grams;

  /// 配料原文（英文）。
  final String? text;

  /// 配料原文（中文）。
  final String? textZh;

  /// 占位符单位（源数据缺陷 DF-06），不参与拼接。
  static const String kPlaceholderUnit = '<unit>';

  /// 主展示文本：中文优先，缺中文回落英文（需求 5.6「按原文顺序列出」）。
  String get displayText {
    if (textZh != null && textZh!.isNotEmpty) return textZh!;
    return text ?? '';
  }

  /// 数量与单位能否拼成可读前缀。
  ///
  /// 源数据里单位大量是占位符或缺失（DF-06/07/11），此时**不拼**，
  /// 直接展示 [displayText] 这一整行原文——既满足「如实展示原文」，
  /// 又不会把 `<unit>` 这种占位符显示给用户。
  bool get hasUsableAmount =>
      quantity != null &&
      quantity! > 0 &&
      unit != null &&
      unit != kPlaceholderUnit;

  /// 详情页/打印卡用的一整行展示文本。
  ///
  /// 源数据的 `text` / `text_zh` 本身就是**含数量的整行原文**（如 `2个番茄`），
  /// 所以只有原文里看不到数量时才补前缀，否则会出现「2 个 2个番茄」这种重复。
  String get displayLine {
    final text = displayText;
    final amount = amountLabel;
    if (amount.isEmpty) return text;
    if (text.isEmpty) return amount;
    final value = quantity!;
    final number = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();
    if (text.startsWith(number)) return text;
    return '$amount $text';
  }

  /// 数量与单位前缀（如 `1 茶匙`）；不可用时返回空串。
  String get amountLabel {
    if (!hasUsableAmount) return '';
    final value = quantity!;
    final number = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();
    return '$number $unit';
  }
}

/// 一步做法（中英一一对应）。
class RecipeStep {
  const RecipeStep({this.textZh, this.textEn});

  factory RecipeStep.fromBundle(Map<String, dynamic> json) {
    String? asText(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return RecipeStep(
      textZh: asText(json['text_zh']),
      textEn: asText(json['text_en']),
    );
  }

  final String? textZh;
  final String? textEn;

  /// 主展示文本：中文优先，缺中文回落英文。
  String get displayText {
    if (textZh != null && textZh!.isNotEmpty) return textZh!;
    return textEn ?? '';
  }
}

/// 一项营养（每份口径，需求 5.6 字段规则：标题必须写明「每份」）。
class RecipeNutrient {
  const RecipeNutrient({required this.key, required this.value, this.unit});

  factory RecipeNutrient.fromBundle(String key, Map<String, dynamic> json) {
    num? value;
    final raw = json['value'];
    if (raw is num) {
      value = raw;
    } else if (raw is String) {
      value = num.tryParse(raw.trim());
    }
    final rawUnit = json['unit'];
    return RecipeNutrient(
      key: key,
      value: value,
      unit: rawUnit is String && rawUnit.trim().isNotEmpty
          ? rawUnit.trim()
          : null,
    );
  }

  final String key;

  /// 每份数值；为 null 表示该项缺失（UI 整行不显示，不显示 0 或「未知」）。
  final num? value;

  final String? unit;

  /// 展示用数值：整数不带小数点，其余保留两位。
  String get valueLabel {
    final v = value;
    if (v == null) return '';
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(2);
  }
}

/// 一道食谱的完整详情（详情页读模型）。
class RecipeDetail {
  const RecipeDetail({
    required this.id,
    required this.nameZh,
    required this.nameEn,
    required this.labelIds,
    this.slug,
    this.sourceUrl,
    this.servings,
    this.totalMinutes,
    this.imageUrl,
    this.sourceName,
    this.provider,
    this.notesHtml,
    this.notesZh,
    this.ingredients = const <RecipeIngredient>[],
    this.steps = const <RecipeStep>[],
    this.nutrients = const <RecipeNutrient>[],
    this.conflictFlags = const <RecipeConflictFlag>[],
    this.contentVersion,
  });

  factory RecipeDetail.fromBundle(Map<String, dynamic> json) {
    List<Map<String, dynamic>> mapList(Object? value) {
      if (value is! List) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        for (final item in value)
          if (item is Map)
            <String, dynamic>{
              for (final entry in item.entries) '${entry.key}': entry.value,
            },
      ];
    }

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

    final rawLabels = json['label_ids'];
    final rawNutrients = json['nutrients'];
    final nutrients = <RecipeNutrient>[];
    if (rawNutrients is Map) {
      for (final entry in rawNutrients.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        nutrients.add(RecipeNutrient.fromBundle(
          '${entry.key}',
          <String, dynamic>{
            for (final e in value.entries) '${e.key}': e.value,
          },
        ));
      }
    }

    return RecipeDetail(
      id: '${json['id'] ?? ''}',
      nameZh: '${json['name_zh'] ?? ''}',
      nameEn: '${json['name_en'] ?? ''}',
      labelIds: <String>[
        if (rawLabels is List)
          for (final tag in rawLabels) '$tag',
      ],
      slug: asText(json['slug']),
      sourceUrl: asText(json['source_url']),
      servings: asNum(json['servings']),
      totalMinutes: asNum(json['total_minutes']),
      imageUrl: asText(json['image_url']),
      sourceName: asText(json['source_name']),
      provider: asText(json['provider']),
      notesHtml: asText(json['notes_html']),
      notesZh: asText(json['notes_zh']),
      ingredients: <RecipeIngredient>[
        for (final item in mapList(json['ingredients']))
          RecipeIngredient.fromBundle(item),
      ],
      steps: <RecipeStep>[
        for (final item in mapList(json['steps'])) RecipeStep.fromBundle(item),
      ],
      nutrients: nutrients,
      conflictFlags: <RecipeConflictFlag>[
        for (final item in mapList(json['conflict_flags']))
          RecipeConflictFlag.fromBundle(item),
      ],
      contentVersion: asText(json['content_version']),
    );
  }

  final String id;
  final String nameZh;
  final String nameEn;
  final List<String> labelIds;
  final String? slug;

  /// 官网原文链接（需求 5.6 验收：id 与 slug 必须正确）。
  final String? sourceUrl;

  final num? servings;
  final num? totalMinutes;
  final String? imageUrl;
  final String? sourceName;
  final String? provider;

  /// 备注英文原文，可能含 HTML（291 道有备注，其中 119 道含标签）。
  final String? notesHtml;

  /// 备注中文。
  final String? notesZh;

  final List<RecipeIngredient> ingredients;
  final List<RecipeStep> steps;
  final List<RecipeNutrient> nutrients;
  final List<RecipeConflictFlag> conflictFlags;
  final String? contentVersion;

  /// 需求 5.3：无标签显示「标签整理中」。
  bool get hasNoLabels => labelIds.isEmpty;

  /// 需求 5.6：备注含 HTML 时走白名单渲染，否则按换行分段。
  bool get notesAreHtml {
    // 判定对象是**实际要渲染的那份文本**：中文备注是英文的机器翻译，
    // 源数据里的 HTML 标签被一并翻译保留了（119 道富文本、172 道纯文本），
    // 只看 notesHtml 会漏掉「中文带标签」的情况。
    final raw = notesDisplay;
    if (raw == null) return false;
    return RegExp(r'<[a-zA-Z][^>]*>').hasMatch(raw);
  }

  /// 展示用备注（中文优先，缺中文回落英文原文）。
  String? get notesDisplay {
    if (notesZh != null && notesZh!.isNotEmpty) return notesZh;
    return notesHtml;
  }

  /// 份数是否超过 12（需求 5.6：照录并标注「共 N 份」，避免被误读为单人份）。
  bool get servingsAboveTwelve => servings != null && servings! > 12;

  /// 总时长是否超过 1 天（需求 5.6：显示「超过 1 天」）。
  bool get durationAboveOneDay => totalMinutes != null && totalMinutes! > 1440;
}

/// 一个标签分类（6 类）。
class RecipeLabelCategory {
  const RecipeLabelCategory({
    required this.id,
    required this.zh,
    required this.en,
    required this.sortOrder,
  });

  factory RecipeLabelCategory.fromBundle(Map<String, dynamic> json) =>
      RecipeLabelCategory(
        id: '${json['id'] ?? ''}',
        zh: '${json['zh'] ?? ''}',
        en: '${json['en'] ?? ''}',
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String zh;
  final String en;
  final int sortOrder;
}

/// 一个标签（53 项之一，字典的索引骨架）。
class RecipeLabelEntry {
  const RecipeLabelEntry({
    required this.tagId,
    required this.categoryId,
    required this.zh,
    required this.en,
    required this.explainerZh,
    required this.polarity,
    required this.recipeCount,
    required this.sortOrder,
    required this.inSourceFilter,
  });

  factory RecipeLabelEntry.fromBundle(Map<String, dynamic> json) =>
      RecipeLabelEntry(
        tagId: '${json['tag_id'] ?? ''}',
        categoryId: '${json['category_id'] ?? ''}',
        zh: '${json['zh'] ?? ''}',
        en: '${json['en'] ?? ''}',
        explainerZh: '${json['explainer_zh'] ?? ''}',
        polarity: '${json['polarity'] ?? kRecipePolarityPositive}',
        recipeCount: (json['recipe_count'] as num?)?.toInt() ?? 0,
        sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
        inSourceFilter: json['in_source_filter'] == true,
      );

  final String tagId;
  final String categoryId;
  final String zh;
  final String en;

  /// 白话说明（需求 5.2：排除类与特殊场景类必填）。
  final String explainerZh;

  /// `positive` / `exclusion`；只影响提示语措辞，不参与筛选逻辑。
  final String polarity;

  final int recipeCount;
  final int sortOrder;
  final bool inSourceFilter;

  bool get isExclusion => polarity == kRecipePolarityExclusion;

  /// 需求 5.2 异常流：覆盖 0 道时置灰且不可点击。
  bool get isEmpty => recipeCount <= 0;
}

const String kRecipePolarityPositive = 'positive';
const String kRecipePolarityExclusion = 'exclusion';

/// 标签字典（6 类 + 53 项）。
class RecipeLabelBook {
  const RecipeLabelBook({
    required this.categories,
    required this.labels,
  });

  factory RecipeLabelBook.fromBundle(Map<String, dynamic> json) {
    List<Map<String, dynamic>> mapList(Object? value) {
      if (value is! List) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        for (final item in value)
          if (item is Map)
            <String, dynamic>{
              for (final entry in item.entries) '${entry.key}': entry.value,
            },
      ];
    }

    final labels = <RecipeLabelEntry>[
      for (final item in mapList(json['labels']))
        RecipeLabelEntry.fromBundle(item),
    ];
    var categories = <RecipeLabelCategory>[
      for (final item in mapList(json['categories']))
        RecipeLabelCategory.fromBundle(item),
    ];
    // 需求 5.2 异常流：分类顺序配置错误 → 按 sort_order 兜底，忽略未知分类。
    // 分类表整体缺失时从标签的 category_id 反推，避免整页只剩空白。
    if (categories.isEmpty && labels.isNotEmpty) {
      final ids = <String>{for (final label in labels) label.categoryId};
      categories = <RecipeLabelCategory>[
        for (final id in ids)
          RecipeLabelCategory(id: id, zh: id, en: id, sortOrder: 0),
      ];
    }
    categories.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return RecipeLabelBook(
      categories: List<RecipeLabelCategory>.unmodifiable(categories),
      labels: List<RecipeLabelEntry>.unmodifiable(labels),
    );
  }

  final List<RecipeLabelCategory> categories;
  final List<RecipeLabelEntry> labels;

  /// 某个分类下的标签，按 `sort_order` 升序（需求 5.2 主流程第 1 条）。
  List<RecipeLabelEntry> labelsOf(String categoryId) {
    final out = <RecipeLabelEntry>[
      for (final label in labels)
        if (label.categoryId == categoryId) label,
    ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return out;
  }

  RecipeLabelEntry? byTagId(String tagId) {
    for (final label in labels) {
      if (label.tagId == tagId) return label;
    }
    return null;
  }
}

/// 来源待补充的展示文案（需求 6.2：8 道无来源显示「来源待补充」）。
const String kRecipeUnknownSourceLabel = '来源待补充';

/// 一条来源（或提供方）的食谱数。
///
/// 需求 6.2：关于页必须展示「内容来源分布」（EDAMAM 430 / MODULIFE 87 /
/// ASPEIN 10）与「提供方分布」（Nestle 527 / Foundation 8），而不只是
/// manifest 里那一个笼统的内容项目名。
class RecipeSourceCount {
  const RecipeSourceCount({required this.name, required this.count});

  /// 来源名或提供方名；为空时由查询侧归到 [kRecipeUnknownSourceLabel]。
  final String name;

  final int count;
}

/// 营养口径文案，固定「每份」（需求 5.6 字段规则：标题必须写明「每份」）。
///
/// 与 `core/recipe/recipe_content_status.dart` 的 `kRecipeDefaultPer` 同值但独立定义，
/// 避免读模型反向依赖内容包加载层。
const String kRecipeNutrientPerLabel = '每份';

/// 一项营养的字典条目（含覆盖率与是否默认展示）。
class RecipeNutrientItem {
  const RecipeNutrientItem({
    required this.key,
    required this.zh,
    this.unit,
    this.coverage = 0,
    this.count = 0,
    this.isDefault = false,
  });

  factory RecipeNutrientItem.fromBundle(Map<String, dynamic> json) =>
      RecipeNutrientItem(
        key: '${json['key'] ?? ''}',
        zh: '${json['zh'] ?? ''}',
        unit: json['unit'] is String ? json['unit'] as String : null,
        coverage: (json['coverage'] as num?)?.toDouble() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
        isDefault: json['default'] == true,
      );

  final String key;
  final String zh;
  final String? unit;

  /// 覆盖率 = 该营养键在食谱中出现的比例（0–1）。
  final double coverage;

  final int count;

  /// 是否属于需求 5.6 的 12 项默认展示。
  final bool isDefault;
}

/// 营养字典（27 项，含 12 默认 + 15 折叠）。
class RecipeNutrientBook {
  const RecipeNutrientBook({
    required this.items,
    this.per = kRecipeNutrientPerLabel,
  });

  factory RecipeNutrientBook.fromBundle(Map<String, dynamic> json) {
    final raw = json['items'];
    final items = <RecipeNutrientItem>[
      if (raw is List)
        for (final item in raw)
          if (item is Map)
            RecipeNutrientItem.fromBundle(<String, dynamic>{
              for (final entry in item.entries) '${entry.key}': entry.value,
            }),
    ];
    return RecipeNutrientBook(
      items: List<RecipeNutrientItem>.unmodifiable(items),
      per: json['per'] is String && (json['per'] as String).isNotEmpty
          ? json['per'] as String
          : kRecipeNutrientPerLabel,
    );
  }

  final List<RecipeNutrientItem> items;

  /// 口径文案，固定「每份」（需求 5.6 字段规则）。
  final String per;

  /// 默认展示的 12 项。
  List<RecipeNutrientItem> get defaultItems => <RecipeNutrientItem>[
        for (final item in items)
          if (item.isDefault) item
      ];

  /// 折叠进「更多营养」的其余项。
  List<RecipeNutrientItem> get foldedItems => <RecipeNutrientItem>[
        for (final item in items)
          if (!item.isDefault) item
      ];

  RecipeNutrientItem? byKey(String key) {
    for (final item in items) {
      if (item.key == key) return item;
    }
    return null;
  }
}
