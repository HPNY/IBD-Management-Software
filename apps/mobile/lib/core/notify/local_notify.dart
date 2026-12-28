import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'medication_schedule.dart';
import 'push_copy.dart';
import 'reminder_copy.dart';
import 'reminder_intent.dart';
import 'reminder_prefs.dart';

/// 通知意图回调：由壳层注册，负责落地页面或执行「已完成/稍后提醒」。
typedef ReminderIntentListener = Future<void> Function(ReminderIntent intent);

/// 本地通知（不依赖服务端推送）+ 远程推送落地为本地通知。
///
/// 隐私边界：
/// - 本地注射/用药/复查提醒只使用通用文案（reminder_copy），不含药名/剂量；
/// - payload 只带提醒类型与本机记录 ID（reminder_intent）；
/// - 远程推送只允许通用文案；落地前做白名单过滤，绝不透传病历。
class LocalNotifyService {
  LocalNotifyService._();
  static final LocalNotifyService instance = LocalNotifyService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Future<void>? _initializing;
  ReminderIntentListener? _intentListener;
  final List<ReminderIntent> _pendingIntents = <ReminderIntent>[];

  static const AndroidNotificationDetails _remoteAndroid =
      AndroidNotificationDetails(
    'ibd_remote',
    '系统推送',
    channelDescription: '远程提醒落地（仅通用文案）',
    importance: Importance.high,
    priority: Priority.high,
  );

  /// G1-MVP-4：通知上的两个快捷动作；点击后拉起应用并回调主 isolate。
  static const List<AndroidNotificationAction> reminderActions = [
    AndroidNotificationAction(
      kReminderCompleteActionId,
      '已完成',
      showsUserInterface: true,
      cancelNotification: true,
    ),
    AndroidNotificationAction(
      kReminderSnoozeActionId,
      '稍后提醒',
      showsUserInterface: true,
      cancelNotification: true,
    ),
  ];

  /// 初始化插件并挂载响应回调。
  ///
  /// [requestPermission] 为 false 时仅注册回调/读取冷启动点击（应用启动用），
  /// 不主动弹系统权限；用药提醒同意流程会显式调用
  /// [requestNotificationPermission]。既有调用方默认仍会请求权限。
  Future<void> init({bool requestPermission = true}) async {
    if (!_ready) {
      _initializing ??= _initialize();
      try {
        await _initializing;
      } catch (_) {
        _initializing = null;
        rethrow;
      }
    }
    if (requestPermission) {
      await requestNotificationPermission();
    }
  }

  Future<void> _initialize() async {
    tzdata.initializeTimeZones();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: _handleNotificationResponse,
    );
    _ready = true;
    // 进程被通知拉起（冷启动）时，launch details 是唯一能拿到点击载荷的地方。
    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final response = launch?.notificationResponse;
        final intent = parseReminderResponse(
          actionId: response?.actionId,
          payload: response?.payload,
        );
        if (intent != null) await _emit(intent);
      }
    } catch (_) {
      // 启动详情不可用不应阻断本地提醒本身；应用内回调仍有效。
    }
  }

  /// 请求系统通知权限；返回是否获准（非 Android/iOS 平台视为可用）。
  Future<bool> requestNotificationPermission() async {
    await init(requestPermission: false);
    final android = await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    final ios = await _plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    if (android != null) return android;
    if (ios != null) return ios;
    return true;
  }

  /// 壳层启动后注册意图接收者；注册前收到的冷启动/早期点击会在此补发。
  void attachIntentListener(ReminderIntentListener listener) {
    _intentListener = listener;
    unawaited(_flushPendingIntents());
  }

  void detachIntentListener(ReminderIntentListener listener) {
    if (_intentListener == listener) _intentListener = null;
  }

  Future<void> _handleNotificationResponse(
      NotificationResponse response) async {
    final intent = parseReminderResponse(
      actionId: response.actionId,
      payload: response.payload,
    );
    if (intent == null) return;
    await _emit(intent);
  }

  Future<void> _flushPendingIntents() async {
    while (_pendingIntents.isNotEmpty) {
      final listener = _intentListener;
      if (listener == null) return;
      final intent = _pendingIntents.removeAt(0);
      try {
        await listener(intent);
      } catch (_) {
        // 单个意图处理失败不能阻塞后续通知动作。
      }
    }
  }

  Future<void> _emit(ReminderIntent intent) async {
    final listener = _intentListener;
    if (listener == null) {
      _pendingIntents.add(intent);
      return;
    }
    try {
      await listener(intent);
    } catch (_) {
      // 插件回调不应因 UI/数据层异常而中断。
    }
  }

  /// 测试系统通知（验证权限与渠道）
  Future<void> showTestNotification() async {
    if (!_ready) await init();
    await _plugin.show(
      1,
      'IBDers',
      '系统通知已启用（本地优先；远程推送可选）',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'ibd_system',
          '系统通知',
          channelDescription: 'IBDers 系统级通知测试',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  /// 远程推送落地为本地通知。
  ///
  /// - [kind]：medication | injection | followup | system，映射通用文案
  /// - [title]/[body]：仅当命中白名单时才采用；否则降级通用
  ///
  /// 不读取、不展示任何药品名/剂量/病历字段。
  Future<void> showRemoteAsLocal({
    String? kind,
    String? title,
    String? body,
  }) async {
    if (!_ready) await init();
    final safe = resolveRemoteCopy(kind: kind, title: title, body: body);
    await _plugin.show(
      DateTime.now().microsecondsSinceEpoch.remainder(0x7fffffff),
      safe.title,
      safe.body,
      const NotificationDetails(
          android: _remoteAndroid, iOS: DarwinNotificationDetails()),
    );
  }

  /// 按 kind 直接展示通用提醒（远程 payload 只带 kind 时使用）。
  Future<void> showGenericReminder(String kind) {
    return showRemoteAsLocal(kind: kind);
  }

  /// G1-MVP-4：把一次「稍后提醒」写入本机并生成一条新的延后通知。
  /// 返回实际排入的触发时刻，供调用方提示用户。
  Future<DateTime> scheduleSnooze(
      ReminderIntent intent, DateTime fireAt) async {
    await init();
    final entry = await ReminderPrefs.recordSnooze(intent, fireAt);
    await _scheduleSnoozeEntry(entry);
    return entry.fireAt;
  }

  Future<void> _scheduleSnoozeEntry(SnoozedReminder entry) async {
    final (title, body) = _copyFor(entry.intent.kind);
    await _zoned(
      snoozeNotificationId(entry.intent),
      title,
      body,
      entry.fireAt,
      payload: entry.intent.toPayload(),
      withActions: true,
    );
  }

  static (String, String) _copyFor(ReminderKind kind) => switch (kind) {
        ReminderKind.injection => ('注射提醒', kInjectionTodayBody),
        ReminderKind.medication => (
            kMedicationReminderTitle,
            kMedicationReminderBody
          ),
        ReminderKind.followup => (
            kFollowupReminderTitle,
            kFollowupReminderBody
          ),
      };

  /// T6：一次性重排全部提醒（注射 + 用药 + 复查/自定义 + 尚未到期的稍后提醒）。
  /// 先 cancelAll 再按类调度，避免互相清掉。
  /// 文案全部走 `reminder_copy` 通用语（不含药名/剂量/病历字段）。
  Future<void> rescheduleAll({
    List<Map<String, dynamic>> injections = const [],
    Set<int> injectionLeads = ReminderPrefs.defaultInjectionLeads,
    List<Map<String, dynamic>> medications = const [],
    int medicationHour = 9,
    List<Map<String, dynamic>> followups = const [],
  }) async {
    if (!_ready) await init(requestPermission: false);
    await _plugin.cancelAll();
    var n = 0;
    // 注射（id 1000+）：每个提前量一条；lead=0 用当天证件文案。
    for (final row in injections) {
      final planned = DateTime.tryParse('${row['planned_date']}');
      if (planned == null) continue;
      final targetId = '${row['id'] ?? ''}';
      final payload = targetId.isEmpty
          ? null
          : encodeReminderPayload(ReminderKind.injection, targetId);
      for (final lead in injectionLeads.isEmpty
          ? ReminderPrefs.defaultInjectionLeads
          : injectionLeads) {
        final fire = injectionReminderFireTimes(planned, {lead}).first;
        await _zoned(
          1000 + n++,
          '注射提醒',
          lead == 0 ? kInjectionTodayBody : kInjectionReminderBody,
          fire,
          payload: payload,
          withActions: payload != null,
        );
      }
    }
    // 用药（id 2000+）：R14-10 按每条药物的给药频次生成提醒
    // （每日 → 系统按时刻重复；隔日 / 每周 → 未来 30 天一次性；按需不提醒）。
    if (medications.isNotEmpty) {
      var id = 2000;
      for (final med in medications) {
        final plan = medicationReminderPlan(med, fallbackHour: medicationHour);
        if (plan == null) continue;
        final targetId = '${med['id'] ?? ''}';
        for (final fire in plan.times) {
          final slot = medicationSlotForHour(fire.hour);
          final payload = targetId.isEmpty
              ? null
              : encodeReminderPayload(ReminderKind.medication, targetId,
                  slot: slot);
          await _zoned(
            id++,
            kMedicationReminderTitle,
            kMedicationReminderBody,
            fire,
            daily: plan.repeating,
            payload: payload,
            withActions: payload != null,
          );
        }
      }
    }
    // 复查/自定义（id 3000+）：一次性提醒，过期条目自然跳过。
    final now = DateTime.now();
    var followupSeq = 0;
    for (final entry in followups) {
      final date = DateTime.tryParse('${entry['date']}');
      if (date == null) continue;
      final hour = ReminderPrefs.normalizeHour(
        entry['hour'] is num ? (entry['hour'] as num).toInt() : null,
      );
      final fire = DateTime(date.year, date.month, date.day, hour);
      if (!fire.isAfter(now)) continue;
      final targetId = '${entry['id'] ?? ''}';
      final payload = targetId.isEmpty
          ? null
          : encodeReminderPayload(ReminderKind.followup, targetId);
      await _zoned(
        3000 + followupSeq++,
        kFollowupReminderTitle,
        kFollowupReminderBody,
        fire,
        payload: payload,
        withActions: payload != null,
      );
    }
    // 稍后提醒（id 9000+）：保留尚未到期的延后通知。
    final snoozes = await ReminderPrefs.loadSnoozes(now: now);
    for (final entry in snoozes) {
      await _scheduleSnoozeEntry(entry);
    }
  }

  Future<void> _zoned(
    int id,
    String title,
    String body,
    DateTime fire, {
    bool daily = false,
    String? payload,
    bool withActions = false,
  }) {
    return _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(fire, tz.local),
      NotificationDetails(
        android: AndroidNotificationDetails(
          'ibd_injection',
          '注射与用药提醒',
          channelDescription: '生物制剂注射/用药/复查排期提醒',
          importance: Importance.high,
          priority: Priority.high,
          actions: withActions ? reminderActions : null,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      payload: payload,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: daily ? DateTimeComponents.time : null,
    );
  }
}
