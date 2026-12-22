import 'package:flutter/material.dart';

import 'theme.dart';

/// P1-4 / P2-B / P2-C：六类记录页共用的「删除 + 二次确认 + 撤销」与「编辑入口」。

/// 设计取舍（对应 B3-决策.md §1 U3 / §3 硬约束 6）：
/// 1. 只做**可见的 ⋮ 菜单**，不做长按菜单、不做 `Dismissible` 侧滑——
///    侧滑删除在医疗记录场景下误触代价高，且与「二次确认」重复。
/// 2. 撤销走 SnackBar + `SnackBarAction`（5 秒，U3），不引入全局撤销栈：
///    一次只可能删一条，栈是过度设计。
/// 3. 删除走 repository 的 `deleteById`（返回快照），撤销走 `restoreRow`，
///    页面层不碰 SQL。

/// 撤销窗口（U3）。
const Duration kRecordUndoWindow = Duration(seconds: 5);

/// 二次确认：返回 true 表示用户确认删除。
///
/// [label] 会出现在标题与确认按钮里，例如「疾病事件」。
/// [detail] 是具体到这一行的描述（日期 + 类型 / 项目名…），让用户确认删的是哪一条。
Future<bool> confirmDeleteRecord(
  BuildContext context, {
  required String label,
  required String detail,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('删除这条$label？'),
      content: Text(
        '$detail\n\n删除后 5 秒内可以撤销；超过 5 秒需要重新录入。',
        style: const TextStyle(fontSize: 13.5, height: 1.6),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: ctx.ibd.danger,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// 统一的删除流程：确认 → 删除 → 刷新 → 5 秒内可撤销。
///
/// [delete] 必须返回被删行的快照（`_RecordRepoBase.deleteById` 的契约）；
/// 返回 null 表示行已不存在（例如已被别处删掉），此时只提示、不弹撤销。
/// [restore] 用同一快照写回（`restoreRow` 用 `ConflictAlgorithm.replace`，可重复撤销）。
/// [onChanged] 是删/撤销之后的刷新（页面自己的 `_load`）。
Future<void> deleteRecordWithUndo(
  BuildContext context, {
  required String label,
  required String detail,
  required Future<Map<String, dynamic>?> Function() delete,
  required Future<void> Function(Map<String, dynamic> row) restore,
  required Future<void> Function() onChanged,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!await confirmDeleteRecord(context, label: label, detail: detail)) {
    return;
  }
  Map<String, dynamic>? snapshot;
  try {
    snapshot = await delete();
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('删除失败：$e'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }
  await onChanged();
  if (!context.mounted) return;
  if (snapshot == null) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('这条记录已经不存在了，列表已刷新。'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return;
  }
  final row = snapshot;
  messenger.showSnackBar(
    SnackBar(
      content: Text('已删除这条$label'),
      duration: kRecordUndoWindow,
      behavior: SnackBarBehavior.floating,
      action: SnackBarAction(
        label: '撤销',
        onPressed: () async {
          try {
            await restore(row);
            await onChanged();
          } catch (e) {
            messenger.showSnackBar(
              SnackBar(
                content: Text('撤销失败：$e'),
                behavior: SnackBarBehavior.floating,
              ),
            );
            return;
          }
          messenger.showSnackBar(
            const SnackBar(
              content: Text('已撤销删除'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
      ),
    ),
  );
}

/// 统一的写操作包装：成功提示 / 失败提示，六页共用一份 try/catch。
///
/// 返回 true 表示落库成功。
Future<bool> runRecordMutation(
  BuildContext context, {
  required Future<void> Function() action,
  required String Function() successMessage,
  required Future<void> Function() onChanged,
  String failurePrefix = '保存失败',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('$failurePrefix：$e'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    return false;
  }
  await onChanged();
  messenger.showSnackBar(
    SnackBar(
      content: Text(successMessage()),
      duration: const Duration(seconds: 4),
      behavior: SnackBarBehavior.floating,
    ),
  );
  return true;
}

/// 卡片右上角的 ⋮ 菜单（P2-C 的「无长按菜单」补偿）。
///
/// 不用长按 / 侧滑，因为它对纯键盘与读屏用户不可达；
/// 一个可见的 ⋮ 按钮同时满足触屏与无障碍。
class RecordActionsMenu extends StatelessWidget {
  const RecordActionsMenu({
    super.key,
    required this.onEdit,
    required this.onDelete,
    this.editLabel = '编辑',
    this.deleteLabel = '删除',
  });

  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final String editLabel;
  final String deleteLabel;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '更多操作',
      icon: Icon(Icons.more_vert_rounded, size: 20, color: context.ibd.textSecondary),
      padding: EdgeInsets.zero,
      onSelected: (v) {
        if (v == 'edit') onEdit();
        if (v == 'delete') onDelete();
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: Text(editLabel)),
        PopupMenuItem(
          value: 'delete',
          child: Text(deleteLabel, style: TextStyle(color: context.ibd.danger)),
        ),
      ],
    );
  }
}

/// P2-C：统一搜索框。
///
/// [controller] 由页面持有（清空调用 `controller.clear()`），
/// 这样「无匹配」空态上的「清除搜索」按钮能直接复用。
class RecordSearchField extends StatelessWidget {
  const RecordSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hintText = '搜索',
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        isDense: true,
        hintText: hintText,
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清除搜索',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        filled: true,
        fillColor: context.ibd.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: context.ibd.divider),
        ),
      ),
    );
  }
}

/// 把一行记录压成可搜索的文本：所有非空字符串值 + 所有数字值。
///
/// 刻意**不做**分词与拼音：中文关键词靠子串匹配已够用，
/// 而分词会把「副作用」拆成「副」「作用」产生假阳性。
String recordSearchHaystack(Map<String, dynamic> row) {
  final parts = <String>[];
  for (final e in row.entries) {
    final v = e.value;
    if (v == null) continue;
    if (v is String || v is num) parts.add('$v');
  }
  return parts.join(' ').toLowerCase();
}

/// 关键词是否命中这一行。空关键词恒为 true。
bool recordMatchesQuery(Map<String, dynamic> row, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return recordSearchHaystack(row).contains(q);
}

/// P2-C 硬约束 7：区分「没有数据」与「搜不到」。
///
/// 页面这样用：
/// ```dart
/// if (_rows.isEmpty) return <原有空态>;
/// if (rows.isEmpty) return RecordNoMatchView(query: _query, onClear: _clearQuery);
/// ```
/// 少了这一层，用户搜不到时会以为记录被删了。
class RecordNoMatchView extends StatelessWidget {
  const RecordNoMatchView({
    super.key,
    required this.query,
    this.onClear,
    this.icon = Icons.search_off_rounded,
  });

  final String query;
  final VoidCallback? onClear;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: context.ibd.textSecondary),
            const SizedBox(height: 12),
            Text(
              '没有找到与「${query.trim()}」匹配的记录。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: context.ibd.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '记录还在，只是不匹配这个关键词。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: context.ibd.textSecondary,
              ),
            ),
            if (onClear != null) ...[
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('清除搜索'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 编辑弹窗共用的标题：新增 / 编辑两种模式一句话区分。
String recordEditorTitle({required String addTitle, required bool editing}) =>
    editing ? '编辑记录' : addTitle;

/// 把一行记录里的值取成字符串，给编辑弹窗回填用。
String recordRowText(Map<String, dynamic> row, String column) {
  final v = row[column];
  if (v == null) return '';
  return '$v';
}

/// 把一行记录里的值取成可空 double（编辑弹窗回填体重 / 身高等）。
double? recordRowDouble(Map<String, dynamic> row, String column) {
  final v = row[column];
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v');
}

/// 把一行记录里的值取成可空 int（编辑弹窗回填评分 / 天数 / 剂次）。
int? recordRowInt(Map<String, dynamic> row, String column) {
  final v = row[column];
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('$v');
}

/// 供 `_RecordRepoBase` 的子类做「删除前守卫」时返回的统一结果。
///
/// [blockedBy] 非空表示**拒绝**硬删，[reason] 是给用户看的原因与替代动作。
class RecordDeleteBlock {
  const RecordDeleteBlock({required this.reason, required this.references});

  final String reason;

  /// 各张下游表里命中了多少行，用于日志与测试断言。
  final Map<String, int> references;

  @override
  String toString() => 'RecordDeleteBlock($reason, $references)';
}

/// 把守卫结果转成页面能直接用的提示：有引用时抛给调用方统一处理。
///
/// 刻意用异常而不是返回值：`deleteById` 的签名是「返回快照或 null」，
/// 再塞一个「被拒绝」语义会把三种返回值搅在一起。
class RecordDeleteBlockedException implements Exception {
  const RecordDeleteBlockedException(this.block);

  final RecordDeleteBlock block;

  @override
  String toString() => block.reason;
}

/// 用 [block] 构造供页面展示的 SnackBar 文案。
String recordDeleteBlockedMessage(RecordDeleteBlock block) => block.reason;

// 页面直接传闭包即可：`delete: () => _repo.deleteById(id)`、
// `restore: _repo.restoreRow`。这里刻意不包一层 `RecordRepoActions`——
// 基类 `_RecordRepoBase` 是 record_repositories.dart 的库私有类，
// 跨库引用不到；为它改公开名不值得，闭包已经够用。