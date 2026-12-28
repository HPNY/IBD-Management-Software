/// G1-MVP-4：本地提醒的稳定载荷 + 通知动作意图（纯 Dart，可单测）。
///
/// 载荷只带提醒类型与该用户本机的记录 ID（可选服药时间点 slot），
/// 不含药名、剂量、诊断或任何病历内容；通知标题/正文仍是通用文案。
library;

enum ReminderKind {
  injection('injection'),
  medication('medication'),
  followup('followup');

  const ReminderKind(this.code);
  final String code;

  static ReminderKind? tryParse(Object? raw) {
    for (final k in values) {
      if (k.code == raw) return k;
    }
    return null;
  }
}

enum ReminderAction {
  open('open'),
  complete('complete'),
  snooze('snooze');

  const ReminderAction(this.code);
  final String code;
}

/// 通知动作 id（Android action / iOS category action 共用）。
const String kReminderCompleteActionId = 'ibders_reminder_complete';
const String kReminderSnoozeActionId = 'ibders_reminder_snooze';

/// 稍后提醒默认延后 30 分钟；不设多次重复，只生成一条新的延后通知。
const Duration kReminderSnoozeDelay = Duration(minutes: 30);

/// 编码为通知 payload：ibders://reminder?kind=injection&id=xxx&slot=morning
String encodeReminderPayload(
  ReminderKind kind,
  String targetId, {
  String? slot,
}) {
  return Uri(
    scheme: 'ibders',
    host: 'reminder',
    queryParameters: <String, String>{
      'kind': kind.code,
      'id': targetId,
      if (slot != null && slot.isNotEmpty) 'slot': slot,
    },
  ).toString();
}

/// 通知点击/动作回调 → 结构化意图；不是本应用的提醒载荷返回 null（安全忽略）。
ReminderIntent? parseReminderResponse({
  String? actionId,
  String? payload,
}) {
  if (payload == null || payload.isEmpty) return null;
  final uri = Uri.tryParse(payload);
  if (uri == null || uri.scheme != 'ibders' || uri.host != 'reminder') {
    return null;
  }
  final kind = ReminderKind.tryParse(uri.queryParameters['kind']);
  final id = uri.queryParameters['id'] ?? '';
  if (kind == null || id.isEmpty) return null;
  final action = switch (actionId) {
    kReminderCompleteActionId => ReminderAction.complete,
    kReminderSnoozeActionId => ReminderAction.snooze,
    _ => ReminderAction.open,
  };
  final slot = uri.queryParameters['slot'];
  return ReminderIntent(
    kind: kind,
    action: action,
    targetId: id,
    slot: (slot == null || slot.isEmpty) ? null : slot,
  );
}

class ReminderIntent {
  const ReminderIntent({
    required this.kind,
    required this.action,
    required this.targetId,
    this.slot,
  });

  final ReminderKind kind;
  final ReminderAction action;
  final String targetId;

  /// 仅用药提醒使用：早/午/晚/夜（与服药打卡的 slot 一致）。
  final String? slot;

  String toPayload() => encodeReminderPayload(kind, targetId, slot: slot);

  @override
  String toString() =>
      'ReminderIntent(${kind.code}, ${action.code}, $targetId)';
}

/// 一条已延后的提醒：记录的是本机记录 ID 与触发时刻，不包含任何药名/剂量。
class SnoozedReminder {
  const SnoozedReminder({required this.intent, required this.fireAt});

  final ReminderIntent intent;
  final DateTime fireAt;

  Map<String, dynamic> toMap() => {
        'kind': intent.kind.code,
        'id': intent.targetId,
        if (intent.slot != null) 'slot': intent.slot,
        'fireAt': fireAt.toIso8601String(),
      };

  static SnoozedReminder? fromMap(Map<String, dynamic> raw) {
    final kind = ReminderKind.tryParse(raw['kind']);
    final id = '${raw['id'] ?? ''}';
    final fireAt = DateTime.tryParse('${raw['fireAt'] ?? ''}');
    if (kind == null || id.isEmpty || fireAt == null) return null;
    final slot = raw['slot'];
    return SnoozedReminder(
      intent: ReminderIntent(
        kind: kind,
        action: ReminderAction.open,
        targetId: id,
        slot: (slot is String && slot.isNotEmpty) ? slot : null,
      ),
      fireAt: fireAt,
    );
  }
}

/// 稍后提醒的触发时刻：当前时刻 + 固定延后（默认 30 分钟）。
DateTime snoozedFireTime(DateTime now,
        {Duration delay = kReminderSnoozeDelay}) =>
    now.add(delay);

/// 用药提醒触发钟点 → 服药打卡时间点（早/午/晚/夜）。
///
/// 仅用于用户从通知点「已完成」时写回对应的服药打卡；用户仍可在打卡页改选。
String medicationSlotForHour(int hour) {
  if (hour < 11) return 'morning';
  if (hour < 16) return 'noon';
  if (hour < 21) return 'evening';
  return 'night';
}

/// 稍后提醒通知的稳定数字 ID（9000+）：同一记录重复稍后提醒只保留最新一条。
int snoozeNotificationId(ReminderIntent intent) {
  final key = '${intent.kind.code}|${intent.targetId}|${intent.slot ?? ''}';
  var hash = 2166136261;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 16777619) & 0x7fffffff;
  }
  return 9000 + (hash % 100000);
}
