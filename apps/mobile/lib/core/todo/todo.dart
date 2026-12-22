/// 待办中心（PRD §2.11.2 / V13-37）：规则命中 → 待办项，可完成留痕，按事件去重。
library;

import '../rules/warning_rules.dart';

/// 待办状态。
enum TodoStatus {
  pending,
  done;
}

String todoStatusCode(TodoStatus status) => status.name;

TodoStatus todoStatusFromCode(String? code) =>
    (code ?? '').trim() == 'done' ? TodoStatus.done : TodoStatus.pending;

String todoStatusLabel(TodoStatus status) =>
    status == TodoStatus.done ? '已完成' : '待办';

/// 预警级别 → 待办优先级标签。
String todoLevelLabel(String level) => switch (level) {
      'alert' => '优先看',
      'watch' => '待核对',
      _ => '仅记录',
    };

/// 一条待办（与 `todos` 表一一对应）。
class TodoItem {
  const TodoItem({
    required this.id,
    required this.ruleCode,
    required this.dedupeKey,
    required this.title,
    this.detail = '',
    this.evidence = '',
    this.level = 'info',
    this.status = TodoStatus.pending,
    this.note,
    required this.createdAt,
    this.completedAt,
  });

  final String id;
  final String ruleCode;
  final String dedupeKey;
  final String title;
  final String detail;
  final String evidence;
  final String level;
  final TodoStatus status;
  final String? note;
  final String createdAt;
  final String? completedAt;

  bool get isDone => status == TodoStatus.done;

  factory TodoItem.fromRow(Map<String, dynamic> row) => TodoItem(
        id: '${row['id']}',
        ruleCode: '${row['rule_code'] ?? ''}',
        dedupeKey: '${row['dedupe_key'] ?? ''}',
        title: '${row['title'] ?? ''}',
        detail: '${row['detail'] ?? ''}',
        evidence: '${row['evidence'] ?? ''}',
        level: '${row['level'] ?? 'info'}',
        status: todoStatusFromCode(row['status'] as String?),
        note: row['note'] == null ? null : '${row['note']}',
        createdAt: '${row['created_at'] ?? ''}',
        completedAt:
            row['completed_at'] == null ? null : '${row['completed_at']}',
      );
}

/// 待办去重键：规则编码 + 事件身份。
///
/// 同一事件（同一天的同一条指标、同一张待核对队列、同一监测项）重复命中时
/// 复用同一条待办，不新增行；事件变了（新日期、新报告）才是新待办。
String todoDedupeKey(WarningHit hit) =>
    '${hit.rule.code}|${hit.eventKey.isEmpty ? hit.message : hit.eventKey}';

/// 命中 → 待办草稿（标题只写规则名，细节放正文，避免文案分叉）。
({String dedupeKey, String title, String detail, String evidence, String level})
    todoDraftFromHit(WarningHit hit) {
  final rule = warningRuleOf(hit.rule);
  return (
    dedupeKey: todoDedupeKey(hit),
    title: '${rule.no}. ${rule.title}',
    detail: hit.message,
    evidence: hit.evidence,
    level: hit.level.name,
  );
}

/// 同步结果（用于界面提示「新增 n 条待办」）。
class TodoSyncResult {
  const TodoSyncResult({this.created = 0, this.updated = 0});

  final int created;
  final int updated;

  bool get isEmpty => created == 0 && updated == 0;
}
