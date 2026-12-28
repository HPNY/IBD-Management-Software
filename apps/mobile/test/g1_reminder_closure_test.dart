import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/notify/reminder_action_handler.dart';
import 'package:ibd_mobile/core/notify/reminder_copy.dart';
import 'package:ibd_mobile/core/notify/reminder_intent.dart';
import 'package:ibd_mobile/core/notify/reminder_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// G1-MVP-4/5：通知点击载荷、已完成写回并重排、稍后提醒、添加药物同意后开启。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 23, 10);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('通知载荷与动作意图（纯逻辑）', () {
    test('三类提醒 + 用药 slot 载荷往返，不携带药名/剂量', () {
      final injection = encodeReminderPayload(ReminderKind.injection, 'inj-1');
      final medication = encodeReminderPayload(ReminderKind.medication, 'med-2',
          slot: 'morning');
      final followup = encodeReminderPayload(ReminderKind.followup, 'fu-3');
      expect(injection.startsWith('ibders://reminder?'), isTrue);
      expect(parseReminderResponse(actionId: null, payload: injection)?.kind,
          ReminderKind.injection);
      expect(
          parseReminderResponse(actionId: null, payload: injection)?.targetId,
          'inj-1');
      final med = parseReminderResponse(actionId: null, payload: medication)!;
      expect(med.kind, ReminderKind.medication);
      expect(med.targetId, 'med-2');
      expect(med.slot, 'morning');
      expect(med.toPayload(), medication);
      expect(parseReminderResponse(actionId: null, payload: followup)?.kind,
          ReminderKind.followup);
      for (final p in [injection, medication, followup]) {
        for (final forbidden in ['药名', '剂量', '阿达木', '修美乐', 'mg']) {
          expect(p.toLowerCase().contains(forbidden), isFalse);
        }
      }
    });

    test('点击默认动作 → open；通知动作 → complete / snooze', () {
      final payload =
          encodeReminderPayload(ReminderKind.medication, 'm1', slot: 'evening');
      expect(
          parseReminderResponse(payload: payload)?.action, ReminderAction.open);
      expect(
          parseReminderResponse(actionId: 'default', payload: payload)?.action,
          ReminderAction.open);
      expect(
          parseReminderResponse(
                  actionId: kReminderCompleteActionId, payload: payload)
              ?.action,
          ReminderAction.complete);
      expect(
          parseReminderResponse(
                  actionId: kReminderSnoozeActionId, payload: payload)
              ?.action,
          ReminderAction.snooze);
    });

    test('外部/损坏/缺字段载荷安全忽略（不误触发动作）', () {
      for (final payload in [
        null,
        '',
        'https://example.com/reminder?kind=injection&id=x',
        'ibders://other?kind=injection&id=x',
        'ibders://reminder?kind=unknown&id=x',
        'ibders://reminder?kind=injection',
        ':bad:'
      ]) {
        expect(
            parseReminderResponse(
                actionId: kReminderCompleteActionId, payload: payload),
            isNull,
            reason: 'payload=$payload');
      }
    });

    test('用药钟点 → 服药打卡时间点', () {
      expect(medicationSlotForHour(8), 'morning');
      expect(medicationSlotForHour(12), 'noon');
      expect(medicationSlotForHour(20), 'evening');
      expect(medicationSlotForHour(22), 'night');
    });
  });

  group('稍后提醒持久化（本机，不改完成状态）', () {
    test('生成一条延后 30 分钟的新提醒，保留类型/ID/slot', () async {
      const intent = ReminderIntent(
          kind: ReminderKind.medication,
          action: ReminderAction.snooze,
          targetId: 'med-1',
          slot: 'noon');
      final fireAt = snoozedFireTime(now);
      expect(fireAt, DateTime(2026, 12, 23, 10, 30));
      final saved = await ReminderPrefs.recordSnooze(intent, fireAt, now: now);
      expect(saved.fireAt, fireAt);
      expect(saved.intent.kind, ReminderKind.medication);
      expect(saved.intent.targetId, 'med-1');
      expect(saved.intent.slot, 'noon');
      final loaded = await ReminderPrefs.loadSnoozes(now: now);
      expect(loaded.length, 1);
      expect(
          loaded.single.intent.toPayload(),
          encodeReminderPayload(ReminderKind.medication, 'med-1',
              slot: 'noon'));
      expect(loaded.single.fireAt.difference(now), const Duration(minutes: 30));
    });

    test('同一记录再次稍后只保留最新一条；不同记录并存', () async {
      const a = ReminderIntent(
          kind: ReminderKind.injection,
          action: ReminderAction.snooze,
          targetId: 'inj-1');
      const b = ReminderIntent(
          kind: ReminderKind.followup,
          action: ReminderAction.snooze,
          targetId: 'fu-1');
      await ReminderPrefs.recordSnooze(a, now.add(const Duration(minutes: 30)),
          now: now);
      await ReminderPrefs.recordSnooze(b, now.add(const Duration(minutes: 30)),
          now: now);
      final later = now.add(const Duration(minutes: 10));
      await ReminderPrefs.recordSnooze(
          a, later.add(const Duration(minutes: 30)),
          now: later);
      final loaded = await ReminderPrefs.loadSnoozes(now: later);
      expect(loaded.length, 2);
      expect(loaded.firstWhere((e) => e.intent.targetId == 'inj-1').fireAt,
          later.add(const Duration(minutes: 30)));
      expect(snoozeNotificationId(a), isNot(snoozeNotificationId(b)));
      expect(snoozeNotificationId(a), greaterThanOrEqualTo(9000));
    });

    test('到期的稍后提醒不再重排；完成/停药目标会被清理', () async {
      const a = ReminderIntent(
          kind: ReminderKind.injection,
          action: ReminderAction.snooze,
          targetId: 'inj-1');
      const b = ReminderIntent(
          kind: ReminderKind.medication,
          action: ReminderAction.snooze,
          targetId: 'med-1');
      const c = ReminderIntent(
          kind: ReminderKind.followup,
          action: ReminderAction.snooze,
          targetId: 'fu-1');
      for (final i in [a, b, c]) {
        await ReminderPrefs.recordSnooze(
            i, now.add(const Duration(minutes: 30)),
            now: now);
      }
      expect(
          await ReminderPrefs.loadSnoozes(
              now: now.add(const Duration(minutes: 31))),
          isEmpty);
      await ReminderPrefs.pruneSnoozes(
          injectionIds: const {},
          medicationIds: {'med-1'},
          followupIds: {'fu-1'});
      final afterPrune = await ReminderPrefs.loadSnoozes(now: now);
      expect(
          afterPrune.map((e) => e.intent.targetId).toSet(), {'med-1', 'fu-1'});
      await ReminderPrefs.removeSnoozedFor(ReminderKind.medication, 'med-1');
      expect(
          (await ReminderPrefs.loadSnoozes(now: now))
              .map((e) => e.intent.targetId)
              .toList(),
          ['fu-1']);
    });
  });

  group('通知动作处理器：已完成写回 + 重排；稍后不改状态', () {
    test('注射「已完成」写入今天的实际日期并重排，旧延后提醒清除', () async {
      String? target;
      String? capturedDate;
      var resyncs = 0;
      var snoozes = 0;
      final handler = ReminderActionHandler(
        completeInjection: (id, {required String actualDate}) async {
          target = id;
          capturedDate = actualDate;
        },
        resync: () async => resyncs++,
        snooze: (intent, fireAt) async {
          snoozes++;
          return fireAt;
        },
        clock: () => now,
      );
      await ReminderPrefs.recordSnooze(
          const ReminderIntent(
              kind: ReminderKind.injection,
              action: ReminderAction.open,
              targetId: 'inj-1'),
          now.add(const Duration(minutes: 30)),
          now: now);
      final result = await handler.handle(const ReminderIntent(
          kind: ReminderKind.injection,
          action: ReminderAction.complete,
          targetId: 'inj-1'));
      expect(result.outcome, ReminderOutcome.completed);
      expect(target, 'inj-1');
      expect(capturedDate, '2026-12-23');
      expect(resyncs, 1);
      expect(snoozes, 0);
      expect(await ReminderPrefs.loadSnoozes(now: now), isEmpty);
    });

    test('用药「已完成」写服药打卡：有 slot 用原时间点，无 slot 按当前钟点', () async {
      final calls = <Map<String, String>>[];
      var resyncs = 0;
      final handler = ReminderActionHandler(
        markMedicationTaken: (
            {required String medicationId,
            required String date,
            required String slot}) async {
          calls.add({'id': medicationId, 'date': date, 'slot': slot});
        },
        resync: () async => resyncs++,
        clock: () => now, // 10:00 → morning
      );
      await handler.handle(const ReminderIntent(
          kind: ReminderKind.medication,
          action: ReminderAction.complete,
          targetId: 'med-1'));
      await handler.handle(const ReminderIntent(
          kind: ReminderKind.medication,
          action: ReminderAction.complete,
          targetId: 'med-2',
          slot: 'evening'));
      expect(calls, [
        {'id': 'med-1', 'date': '2026-12-23', 'slot': 'morning'},
        {'id': 'med-2', 'date': '2026-12-23', 'slot': 'evening'},
      ]);
      expect(resyncs, 2);
    });

    test('复查「已完成」移除计划并重排', () async {
      String? completed;
      var resyncs = 0;
      await ReminderPrefs.saveFollowups([
        {'id': 'fu-1', 'date': '2026-12-25', 'hour': 9},
        {'id': 'fu-2', 'date': '2027-01-05', 'hour': 9},
      ]);
      final handler = ReminderActionHandler(
        completeFollowup: (id) async {
          completed = id;
          await ReminderPrefs.removeFollowup(id);
        },
        resync: () async => resyncs++,
        clock: () => now,
      );
      await ReminderPrefs.recordSnooze(
          const ReminderIntent(
              kind: ReminderKind.followup,
              action: ReminderAction.open,
              targetId: 'fu-1'),
          now.add(const Duration(minutes: 30)),
          now: now);
      final result = await handler.handle(const ReminderIntent(
          kind: ReminderKind.followup,
          action: ReminderAction.complete,
          targetId: 'fu-1'));
      expect(result.outcome, ReminderOutcome.completed);
      expect(completed, 'fu-1');
      expect(resyncs, 1);
      expect((await ReminderPrefs.loadFollowups()).map((e) => e['id']).toList(),
          ['fu-2']);
      expect(await ReminderPrefs.loadSnoozes(now: now), isEmpty);
    });

    test('稍后提醒：不写完成记录/不重排，只排入 now+30 分钟的新通知', () async {
      var completeCalls = 0;
      var resyncs = 0;
      ReminderIntent? snoozedIntent;
      DateTime? scheduledAt;
      final handler = ReminderActionHandler(
        completeInjection: (id, {required String actualDate}) async =>
            completeCalls++,
        markMedicationTaken: (
                {required String medicationId,
                required String date,
                required String slot}) async =>
            completeCalls++,
        completeFollowup: (id) async => completeCalls++,
        resync: () async => resyncs++,
        snooze: (intent, fireAt) async {
          snoozedIntent = intent;
          scheduledAt = fireAt;
          return fireAt;
        },
        clock: () => now,
      );
      const intent = ReminderIntent(
          kind: ReminderKind.medication,
          action: ReminderAction.snooze,
          targetId: 'med-9',
          slot: 'night');
      final result = await handler.handle(intent);
      expect(result.outcome, ReminderOutcome.snoozed);
      expect(result.snoozedUntil, DateTime(2026, 12, 23, 10, 30));
      expect(scheduledAt, DateTime(2026, 12, 23, 10, 30));
      expect(snoozedIntent?.action, ReminderAction.snooze);
      expect(snoozedIntent?.targetId, 'med-9');
      expect(completeCalls, 0);
      expect(resyncs, 0);
    });

    test('普通点击 open 不在处理器里写数据（由壳层落地页面）', () async {
      var calls = 0;
      final handler = ReminderActionHandler(
        completeInjection: (id, {required String actualDate}) async => calls++,
        resync: () async => calls++,
        snooze: (intent, fireAt) async {
          calls++;
          return fireAt;
        },
      );
      final r = await handler.handle(const ReminderIntent(
          kind: ReminderKind.injection,
          action: ReminderAction.open,
          targetId: 'inj-1'));
      expect(r.outcome, ReminderOutcome.opened);
      expect(calls, 0);
    });
  });

  group('用药提醒同意流程（MVP-5）', () {
    test('新用户未同意/无记录：存量默认仍关，注射默认仍提前 3 天', () async {
      expect(await ReminderPrefs.loadMedicationEnabled(), isFalse);
      expect(await ReminderPrefs.loadInjectionLeads(),
          ReminderPrefs.defaultInjectionLeads);
    });

    test('同意并获系统权限 → 为该用户开启用药提醒', () async {
      var asked = 0;
      final enabled =
          await ReminderPrefs.enableMedicationAfterConsent(() async {
        asked++;
        return true;
      });
      expect(enabled, isTrue);
      expect(asked, 1);
      expect(await ReminderPrefs.loadMedicationEnabled(), isTrue);
    });

    test('拒绝系统权限或请求异常 → 不开启', () async {
      expect(
          await ReminderPrefs.enableMedicationAfterConsent(() async => false),
          isFalse);
      expect(await ReminderPrefs.loadMedicationEnabled(), isFalse);
      expect(
          await ReminderPrefs.enableMedicationAfterConsent(
              () async => throw StateError('plugin unavailable')),
          isFalse);
      expect(await ReminderPrefs.loadMedicationEnabled(), isFalse);
    });

    test('既有显式关闭的用户不会被同意流程以外的地方改动', () async {
      await ReminderPrefs.saveMedicationEnabled(false);
      expect(await ReminderPrefs.loadMedicationEnabled(), isFalse);
    });
  });

  group('三类本地提醒文案通用、不含药名/剂量', () {
    test('标题/正文/延后文案无敏感词，用药正文不泄露具体药物', () {
      final copies = [
        kInjectionReminderBody,
        kInjectionTodayBody,
        kMedicationReminderTitle,
        kMedicationReminderBody,
        kFollowupReminderTitle,
        kFollowupReminderBody,
      ];
      for (final text in copies) {
        for (final forbidden in [
          '阿达木',
          '修美乐',
          '类克',
          'mg',
          '剂量',
          '药名',
          '美沙拉秦',
          '布地奈德',
          '药片'
        ]) {
          expect(text.toLowerCase().contains(forbidden.toLowerCase()), isFalse,
              reason: '$text 含 $forbidden');
        }
      }
    });
  });
}
