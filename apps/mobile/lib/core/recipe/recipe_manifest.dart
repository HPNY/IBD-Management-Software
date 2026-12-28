import 'dart:convert';

import 'recipe_content_status.dart';

/// 版本比较：点分数字（`0.3.0` / `0.3.0+1` / `2026.12.28`）。
///
/// 返回 >0 表示 [a] 比 [b] 新，<0 表示更旧，0 表示相等。
/// 非数字段按 0 处理（内容包版本可能带构建号，不猜、不抛）。
int compareAppVersions(String a, String b) {
  final left = _versionParts(a);
  final right = _versionParts(b);
  final len = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < len; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l > r ? 1 : -1;
  }
  return 0;
}

List<int> _versionParts(String raw) {
  final head = raw.trim().split('+').first;
  if (head.isEmpty) return const <int>[];
  return head
      .split('.')
      .map((seg) => int.tryParse(RegExp(r'^\d+').stringMatch(seg) ?? '') ?? 0)
      .toList();
}

/// 内容包清单（`manifest.json`）。契约见 `docs/recipe-library/M27-内容包契约-v1.md` §2。
class RecipeBundleManifest {
  const RecipeBundleManifest({
    required this.version,
    required this.checksum,
    required this.checksumAlgorithm,
    required this.checksumCovers,
    required this.recipeCount,
    required this.labelCount,
    required this.labelCategoryCount,
    required this.nutrientCount,
    required this.minAppVersion,
    required this.publishedAt,
    required this.contentMode,
    required this.sourceName,
    required this.sourceUrl,
    required this.provider,
    required this.translationNote,
  });

  /// 内容包版本，形如 `2026.12.28`。
  final String version;

  /// SHA-256（hex，小写）。
  final String checksum;

  /// 校验算法，当前只接受 `sha256`。
  final String checksumAlgorithm;

  /// 校验覆盖范围（按序拼接后取哈希），**加载器按它校验，不写死**。
  final List<String> checksumCovers;

  /// 声明条数，必须等于实际加载条数（需求 5.1）。
  final int recipeCount;

  final int labelCount;
  final int labelCategoryCount;
  final int nutrientCount;

  /// 最低可用 App 版本；为空表示不限制。
  final String? minAppVersion;

  final String publishedAt;

  /// `full`（内置全文）/ `excerpt`（仅配料摘要），受 C-04 法务结论约束。
  final String contentMode;

  final String? sourceName;
  final String? sourceUrl;
  final String? provider;

  /// 机器翻译强制标注文案（需求 C-06）。
  final String? translationNote;

  static final RegExp _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  /// 解析并校验 manifest 必需字段。
  ///
  /// 抛 [RecipeContentException]：缺文件之外的「清单不合法」都归为
  /// [RecipeContentErrorCode.manifestInvalid]，由加载器转成状态与错误码。
  factory RecipeBundleManifest.parse(List<int> bytes) {
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (e) {
      throw RecipeContentException(
        RecipeContentErrorCode.manifestInvalid,
        'manifest.json 不是合法 JSON',
        detail: '$e',
      );
    }
    if (decoded is! Map) {
      throw const RecipeContentException(
        RecipeContentErrorCode.manifestInvalid,
        'manifest.json 顶层必须是对象',
      );
    }
    final map = <String, dynamic>{
      for (final entry in decoded.entries) '${entry.key}': entry.value,
    };

    final version = _requiredText(map, 'version');
    final checksum = _requiredText(map, 'checksum').toLowerCase();
    if (!_hex64.hasMatch(checksum)) {
      throw const RecipeContentException(
        RecipeContentErrorCode.manifestInvalid,
        'manifest.checksum 不是 64 位 hex',
      );
    }
    final algorithm =
        _requiredText(map, 'checksum_algorithm', fallback: 'sha256');
    if (algorithm.toLowerCase() != 'sha256') {
      // 不认识就拒绝：宁可报损坏，也不要用一个自己算不出的算法「校验通过」。
      throw RecipeContentException(
        RecipeContentErrorCode.manifestInvalid,
        '不支持的校验算法 $algorithm',
      );
    }
    final covers = map['checksum_covers'];
    if (covers is! List || covers.isEmpty) {
      throw const RecipeContentException(
        RecipeContentErrorCode.manifestInvalid,
        'manifest.checksum_covers 缺失或为空',
      );
    }
    final coverNames = <String>[];
    for (final name in covers) {
      if (name is! String || name.trim().isEmpty) {
        throw const RecipeContentException(
          RecipeContentErrorCode.manifestInvalid,
          'manifest.checksum_covers 含非法文件名',
        );
      }
      coverNames.add(name.trim());
    }

    final contentMode = _requiredText(map, 'content_mode', fallback: 'full');
    if (contentMode != 'full' && contentMode != 'excerpt') {
      throw RecipeContentException(
        RecipeContentErrorCode.manifestInvalid,
        'manifest.content_mode 必须是 full 或 excerpt，实际 $contentMode',
      );
    }

    return RecipeBundleManifest(
      version: version,
      checksum: checksum,
      checksumAlgorithm: algorithm.toLowerCase(),
      checksumCovers: List<String>.unmodifiable(coverNames),
      recipeCount: _requiredInt(map, 'recipe_count'),
      labelCount: _optionalInt(map, 'label_count'),
      labelCategoryCount: _optionalInt(map, 'label_category_count'),
      nutrientCount: _optionalInt(map, 'nutrient_count'),
      minAppVersion: _optionalText(map, 'min_app_version'),
      publishedAt: _requiredText(map, 'published_at', fallback: ''),
      contentMode: contentMode,
      sourceName: _optionalText(map, 'source_name'),
      sourceUrl: _optionalText(map, 'source_url'),
      provider: _optionalText(map, 'provider'),
      translationNote: _optionalText(map, 'translation_note'),
    );
  }

  static String _requiredText(Map<String, dynamic> map, String key,
      {String? fallback}) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (fallback != null) return fallback;
    throw RecipeContentException(
      RecipeContentErrorCode.manifestInvalid,
      'manifest.$key 缺失或不是非空字符串',
    );
  }

  static int _requiredInt(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    throw RecipeContentException(
      RecipeContentErrorCode.manifestInvalid,
      'manifest.$key 缺失或不是整数',
    );
  }

  static int _optionalInt(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  static String? _optionalText(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is String) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }
}
