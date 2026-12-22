/// V13-17：记录级去重键（PRD §2.1.6.3 / §4.2.7）。
///
/// 检验＝日期 + 项目；检查＝日期 + 类型。
///
/// 去重键只用于「这条记录是否已经存在」的判定，不写入业务表、也不覆盖旧行：
/// 命中已有记录时不新增行，由调用方提示用户（清单侧同时落 skipped_duplicate）。
library;

/// 归一化一个 token：去首尾空白、压缩内部空白，避免手工录入的空格差异
/// 让同一份报告算出两个键。
String normalizeDedupeToken(String? raw) =>
    (raw ?? '').trim().replaceAll(RegExp(r'\s+'), '');

/// 检验记录去重键：`lab|<日期>|<项目名排序去重后用 + 连接>`。
///
/// 排序去重保证同一份报告因解析顺序不同不会算出两个键。
String buildLabRecordKey({
  required String date,
  required Iterable<String> names,
}) {
  final set = <String>{
    for (final n in names)
      if (n.trim().isNotEmpty) n.trim(),
  };
  final list = set.toList()..sort();
  return 'lab|${normalizeDedupeToken(date)}|${list.join('+')}';
}

/// 检查记录去重键：`exam|<日期>|<类型编码>`。
///
/// 类型用六值编码（V13-14），「肠镜」与「结肠镜」这类同义原文因此判为同一类型。
String buildExamRecordKey({required String date, required String type}) =>
    'exam|${normalizeDedupeToken(date)}|${normalizeDedupeToken(type)}';

/// 从录入条目里取规范名（兼容 camelCase 录入、snake_case 备份回写与旧字段）。
List<String> labRecordNamesOfItems(Iterable<Map<String, dynamic>> items) => [
      for (final it in items)
        (it['nameNorm'] ?? it['name_norm'] ?? it['name'] ?? '').toString(),
    ];

/// 记录级写入结果：新增成功，或命中已有记录（旧行原样保留）。
class RecordInsertResult {
  const RecordInsertResult.created(this.id)
      : duplicate = false,
        itemCount = null,
        hint = null;

  const RecordInsertResult.duplicate({
    required this.id,
    this.itemCount,
    this.hint,
  }) : duplicate = true;

  /// 新增时的记录 id；重复时是**已存在**记录的 id。
  final String id;

  final bool duplicate;

  /// 已存在记录的项数（仅重复时有值）。
  final int? itemCount;

  /// 已存在记录的补充说明（医院名等），用于提示文案。
  final String? hint;

  bool get created => !duplicate;
}

/// 重复提示文案：不新增行、不覆盖旧行。
String labDuplicateMessage(RecordInsertResult r) {
  final who = (r.hint ?? '').isEmpty ? '本机' : r.hint!;
  final count = r.itemCount == null ? '' : '（${r.itemCount} 项）';
  return '同一日期已有相同项目的检验记录$count：$who。'
      '本次未新增行，旧记录保持不变。';
}

String examDuplicateMessage(RecordInsertResult r) {
  final who = (r.hint ?? '').isEmpty ? '本机' : r.hint!;
  return '同一日期已有相同类型的检查记录：$who。'
      '本次未新增行，旧记录保持不变。';
}
