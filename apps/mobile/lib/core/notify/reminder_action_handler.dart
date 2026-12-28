/// G1-MVP-4：处理通知意图（已完成 / 稍后提醒）并写回对应记录、重排后续提醒。
///
/// 所有依赖都可注入（单测无需真实通知插件/数据库）；生产默认走本机仓储与
/// ReminderScheduler.syncAll + LocalNotifyService.scheduleSnooze。
library;

import '../db/repositories.dart';
import '../engagement/streak.dart' show isoDayOf;
import 'local_notify.dart';
import 'reminder_intent.dart';
import 'reminder_prefs.dart';
import 'reminder_scheduler.dart';

typedef CompleteInjectionCallback = Future<void> Function(
  String id, {
  required String actualDate,
});
typedef MarkMedicationTakenCallback = Future<void> Function({
  required String medicationId,
  required String date,
  required String slot,
});
typedef CompleteFollowupCallback = Future<void> Function(String id);
typedef ResyncRemindersCallback = Future<void> Function();
typedef SnoozeReminderCallback = Future<DateTime> Function(
  ReminderIntent intent,
  DateTime fireAt,
);

enum ReminderOutcome { opened, completed, snoozed }

class ReminderActionResult {
  const ReminderActionResult(this.outcome, {this.snoozedUntil});
  final ReminderOutcome outcome;
  final DateTime? snoozedUntil;
}

Future<void> _defaultCompleteInjection(
  String id, {
  required String actualDate,
}) =>
    InjectionRepository().complete(id, actualDate: actualDate);

Future<void> _defaultMarkMedicationTaken({
  required String medicationId,
  required String date,
  required String slot,
}) =>
    MedicationCheckinRepository().markTaken(
      medicationId: medicationId,
      date: date,
      slot: slot,
    );

Future<void> _defaultCompleteFollowup(String id) =>
    ReminderPrefs.removeFollowup(id);

class ReminderActionHandler {
  ReminderActionHandler({
    CompleteInjectionCallback? completeInjection,
    MarkMedicationTakenCallback? markMedicationTaken,
    CompleteFollowupCallback? completeFollowup,
    ResyncRemindersCallback? resync,
    SnoozeReminderCallback? snooze,
    DateTime Function()? clock,
  })  : _completeInjection = completeInjection ?? _defaultCompleteInjection,
        _markMedicationTaken =
            markMedicationTaken ?? _defaultMarkMedicationTaken,
        _completeFollowup = completeFollowup ?? _defaultCompleteFollowup,
        _resync = resync ?? ReminderScheduler.syncAll,
        _snooze = snooze ?? LocalNotifyService.instance.scheduleSnooze,
        _clock = clock ?? DateTime.now;

  final CompleteInjectionCallback _completeInjection;
  final MarkMedicationTakenCallback _markMedicationTaken;
  final CompleteFollowupCallback _completeFollowup;
  final ResyncRemindersCallback _resync;
  final SnoozeReminderCallback _snooze;
  final DateTime Function() _clock;

  Future<ReminderActionResult> handle(ReminderIntent intent) async {
    switch (intent.action) {
      case ReminderAction.open:
        return const ReminderActionResult(ReminderOutcome.opened);
      case ReminderAction.complete:
        final now = _clock();
        final today = isoDayOf(now);
        switch (intent.kind) {
          case ReminderKind.injection:
            // 通知上的「已完成」＝今天实际完成注射（实际日期今天；偏差自动计算）。
            await _completeInjection(intent.targetId, actualDate: today);
          case ReminderKind.medication:
            await _markMedicationTaken(
              medicationId: intent.targetId,
              date: today,
              slot: intent.slot ?? medicationSlotForHour(now.hour),
            );
          case ReminderKind.followup:
            await _completeFollowup(intent.targetId);
        }
        // 完成记录后不再补响旧延后通知，然后重排后续提醒。
        await ReminderPrefs.removeSnoozedFor(intent.kind, intent.targetId);
        await _resync();
        return const ReminderActionResult(ReminderOutcome.completed);
      case ReminderAction.snooze:
        // 稍后提醒不改完成状态，只新增（替换同目标旧的）一条延后通知。
        final fireAt = snoozedFireTime(_clock());
        final actual = await _snooze(intent, fireAt);
        return ReminderActionResult(
          ReminderOutcome.snoozed,
          snoozedUntil: actual,
        );
    }
  }
}
