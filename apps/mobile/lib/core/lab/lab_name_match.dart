/// V13-25：指标名匹配规则（全词/边界 + 排除清单）。
///
/// 设计要点：
/// 1. 规则全部由 [MetricNameRuleSet] 的参数决定（最小长度、拉丁词边界开关、
///    是否最长优先），指标侧的排除词来自字典 `LabMetricSpec.conflicts`，
///    两处都可配置；匹配函数里不出现任何具体指标名。
/// 2. 拉丁别名必须整词命中（`CR` 不命中 `CRP`、`P` 不命中 `PLT`）；中文词
///    没有空格分词，靠「排除清单 + 最长匹配」避免子串误命中
///    （`碱性磷酸酶` 不命中 `磷`、`钙卫蛋白` 不命中 `钙`）。
/// 3. 多候选时优先取命中更长的那个（更具体），长度并列才交解析层进待核对。
library;

/// 匹配规则参数。默认值即 PRD §2.1.7 规则 2/3 的落地口径。
class MetricNameRuleSet {
  const MetricNameRuleSet({
    this.minCjkTermLength = 1,
    this.minLatinTermLength = 2,
    this.requireLatinBoundary = true,
    this.preferLongestMatch = true,
  });

  /// 中文词最少字数。单字名（磷/钙/钾/钠）允许参与，是否误命中由排除清单决定。
  final int minCjkTermLength;

  /// 拉丁别名最少字符数；单字母别名（如 `P`）只做精确匹配，不参与包含匹配。
  final int minLatinTermLength;

  /// 拉丁别名必须整词：前后不能紧邻 ASCII 字母或数字。
  final bool requireLatinBoundary;

  /// 多候选时只保留命中长度最长的那些（更具体的名称优先）。
  final bool preferLongestMatch;

  static const MetricNameRuleSet standard = MetricNameRuleSet();

  /// 命中长度：0 表示不命中。
  ///
  /// 两个方向都算，避免只支持一种写法：
  /// 1) 词在文本中（常见：报告里写「血清超敏C反应蛋白 8.2」）；
  /// 2) 文本是词的片段（只写了半截，如「胆红素」→ 总/直接/间接胆红素）。
  /// 拉丁词两个方向都要过整词边界，所以「CR」不会命中「CRP」。
  int matchLength(String text, String rawTerm) {
    final term = rawTerm.trim();
    if (term.isEmpty || text.isEmpty) return 0;
    final latinTerm = isLatinTerm(term);
    final latinText = isLatinTerm(text);
    if (latinTerm
        ? term.length >= minLatinTermLength
        : term.length >= minCjkTermLength) {
      final at = _indexOfWithBoundary(text, term, latinTerm);
      if (at >= 0) return term.length;
    }
    if (latinText
        ? text.length >= minLatinTermLength
        : text.length >= minCjkTermLength) {
      if (term.contains(text)) {
        final at = term.indexOf(text);
        if (!latinText ||
            !requireLatinBoundary ||
            hasLatinBoundary(term, at, text.length)) {
          // 片段命中按「输入长度」计分：输入越具体越优先，
          // 不能因为某指标别名更长就抢走（否则「胆红素」只命中 IBIL）。
          return text.length;
        }
      }
    }
    return 0;
  }

  int _indexOfWithBoundary(String text, String term, bool latin) {
    var from = 0;
    while (from <= text.length - term.length) {
      final at = text.indexOf(term, from);
      if (at < 0) return -1;
      if (!latin ||
          !requireLatinBoundary ||
          hasLatinBoundary(text, at, term.length)) {
        return at;
      }
      from = at + 1;
    }
    return -1;
  }

  /// 排除清单：文本命中任一排除词即淘汰该指标。
  /// [ownTerms] 是本指标自己的名字/别名；排除词若被自己的名字包含
  /// （如「前白蛋白」含「白蛋白」），不得反过来淘汰自己。
  bool excludedBy({
    required List<String> conflicts,
    required String text,
    required List<String> ownTerms,
  }) {
    if (conflicts.isEmpty) return false;
    for (final raw in conflicts) {
      final term = raw.trim();
      if (term.isEmpty) continue;
      if (ownTerms.any((own) => own.contains(term))) continue;
      if (text.contains(term)) return true;
    }
    return false;
  }

  /// 多候选取最长；长度并列则全部返回（交由解析层进待核对）。
  List<int> selectLongest(Iterable<int> lengths) {
    final list = lengths.toList(growable: false);
    if (list.isEmpty || !preferLongestMatch) return list;
    var top = list.first;
    for (final len in list) {
      if (len > top) top = len;
    }
    return [
      for (final len in list)
        if (len == top) len
    ];
  }

  static bool isLatinTerm(String term) =>
      RegExp(r'^[A-Za-z0-9+\-.]+$').hasMatch(term);

  static bool hasLatinBoundary(String text, int start, int length) {
    final before = start > 0 ? text.codeUnitAt(start - 1) : -1;
    final after =
        start + length < text.length ? text.codeUnitAt(start + length) : -1;
    return !_isLatinCodeUnit(before) && !_isLatinCodeUnit(after);
  }

  static bool _isLatinCodeUnit(int code) =>
      (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x5A) ||
      (code >= 0x61 && code <= 0x7A);
}
