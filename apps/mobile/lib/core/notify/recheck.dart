// R14-09：复查提醒的纯函数口径（不依赖 Flutter，可单测）。
//
// 复查项目由用户自己填写（合规约束：不自动生成医疗建议，
// 文案一律注明「请遵医嘱」）；本模块只做解析、倒计时与排序。

/// 常用复查项目建议词（只作输入提示，不自动替用户决定）。
const List<String> kRecheckSuggestions = [
  '肠镜',
  '粪便钙卫蛋白',
  '超敏C反应蛋白',
  '血常规',
  '肝肾功能',
  '复诊面诊',
];

/// 复查条目日期格式：YYYY-MM-DD。
final RegExp kRecheckDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool isRecheckDate(String raw) => kRecheckDatePattern.hasMatch(raw);

/// 把用户输入的复查项目文本拆成条目（按中英文逗号/顿号/分号/换行）。
/// 去空、去重、保持输入顺序。
List<String> parseRecheckItems(String raw) {
  final out = <String>[];
  for (final part in raw.split(RegExp(r'[,，、;；\n\r]'))) {
    final t = part.trim();
    if (t.isEmpty) continue;
    if (out.contains(t)) continue;
    out.add(t);
  }
  return out;
}

/// 条目的项目列表（兼容旧条目：没有 items 字段时返回空列表）。
List<String> recheckItemsOf(Map<String, dynamic> entry) {
  final raw = entry['items'];
  if (raw is List) {
    return [
      for (final e in raw)
        if ('$e'.trim().isNotEmpty) '$e'.trim(),
    ];
  }
  if (raw is String) return parseRecheckItems(raw);
  return const [];
}

/// 条目的展示文案：`2026-12-25 · 肠镜、钙卫蛋白`；无项目只显示日期。
String recheckSummary(Map<String, dynamic> entry) {
  final date = '${entry['date'] ?? ''}';
  final items = recheckItemsOf(entry);
  return items.isEmpty ? date : '$date · ${items.join('、')}';
}

/// 距离该日期还有几天（负数 = 已过期天数）；日期无效返回 null。
int? recheckDays(String date, {DateTime? now}) {
  if (!isRecheckDate(date)) return null;
  final parsed = DateTime.tryParse(date);
  if (parsed == null) return null;
  final base = now ?? DateTime.now();
  final today = DateTime(base.year, base.month, base.day);
  return DateTime(parsed.year, parsed.month, parsed.day)
      .difference(today)
      .inDays;
}

/// 倒计时文案：`逾期 3 天` / `今天` / `n 天`。
String recheckCountdownLabel(int days) {
  if (days < 0) return '逾期 ${-days} 天';
  if (days == 0) return '今天';
  return '$days 天';
}

/// 条目倒计时文案；日期无效返回「日期待确认」。
String recheckCountdownOf(Map<String, dynamic> entry, {DateTime? now}) {
  final days = recheckDays('${entry['date'] ?? ''}', now: now);
  return days == null ? '日期待确认' : recheckCountdownLabel(days);
}

bool recheckOverdue(Map<String, dynamic> entry, {DateTime? now}) {
  final days = recheckDays('${entry['date'] ?? ''}', now: now);
  return days != null && days < 0;
}

/// 选一条「最值得看」的复查：优先最近的未到期条目；
/// 全部已过期时返回最近的那条（逾期只提示，不阻断、不隐藏）。
Map<String, dynamic>? nearestRecheck(
  Iterable<Map<String, dynamic>> entries, {
  DateTime? now,
}) {
  final valid =
      entries.where((e) => isRecheckDate('${e['date'] ?? ''}')).toList();
  if (valid.isEmpty) return null;
  valid.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  final base = now ?? DateTime.now();
  final today = DateTime(base.year, base.month, base.day);
  for (final e in valid) {
    final d = DateTime.parse('${e['date']}');
    if (!d.isBefore(today)) return e;
  }
  return valid.last;
}

/// 首页用的一句话：`肠镜 · 3 天`；无条目返回空串。
String recheckHeadline(List<Map<String, dynamic>> entries, {DateTime? now}) {
  final next = nearestRecheck(entries, now: now);
  if (next == null) return '';
  final items = recheckItemsOf(next);
  final who = items.isEmpty ? '复查' : items.first;
  return '$who · ${recheckCountdownOf(next, now: now)}';
}
