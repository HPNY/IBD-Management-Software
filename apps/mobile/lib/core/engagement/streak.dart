import 'package:shared_preferences/shared_preferences.dart';

/// G1 MVP-2：本机连续记录。
///
/// 只根据本机 `symptom_diaries.date` 做事实统计：
/// - 首日记录 = 1 天；
/// - 今天还没记时，从昨天往前数（今天仍有机会续上）；
/// - 断签归零（不扣分、不弹惩罚），补录缺少的日期后自然恢复；
/// - 不读网络、不上报、不排名。
String isoDayOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

final RegExp _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool isIsoDay(String s) => _isoDay.hasMatch(s);

/// 连续记录的事实快照。
class CheckinStreak {
  const CheckinStreak({
    required this.currentDays,
    required this.recordedToday,
    required this.broken,
  });

  const CheckinStreak.none()
      : currentDays = 0,
        recordedToday = false,
        broken = false;

  /// 当前连续天数；今天未记但昨天有记录时仍计昨天为止的连续天数。
  final int currentDays;

  /// 今天是否已有本机记录（极简打卡 / 详细记录 / 补录今天都算）。
  final bool recordedToday;

  /// 曾经有记录，但截至昨天已中断（连续天数归零）。
  final bool broken;

  /// 今天记一笔即可开始新的连续记录（此前从未记录过）。
  bool get isFirstTime => currentDays == 0 && !broken && !recordedToday;
}

/// 由已有记录日期计算连续天数。
///
/// [dates] 可包含任意字符串（非法日期会被忽略），未来日期不计入。
CheckinStreak computeStreak(Iterable<String> dates, {DateTime? today}) {
  final now = dayOnly(today ?? DateTime.now());
  final todayKey = isoDayOf(now);
  final keys = dates
      .map((e) => e.trim())
      .where((e) => isIsoDay(e) && e.compareTo(todayKey) <= 0)
      .toSet();
  if (keys.isEmpty) return const CheckinStreak.none();
  final recordedToday = keys.contains(todayKey);
  // 今天没记时允许从昨天续上，不提前判定断签。
  var cursor = recordedToday ? now : DateTime(now.year, now.month, now.day - 1);
  var count = 0;
  while (keys.contains(isoDayOf(cursor))) {
    count++;
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
  }
  final broken = !recordedToday && count == 0;
  return CheckinStreak(
    currentDays: count,
    recordedToday: recordedToday,
    broken: broken,
  );
}

/// 中性事实文案：不出现「失败 / 惩罚 / 别放弃」等评判词。
String streakSummary(CheckinStreak streak) {
  if (streak.currentDays > 0) {
    return streak.recordedToday
        ? '已连续记录 ${streak.currentDays} 天 · 今天已记录'
        : '已连续记录 ${streak.currentDays} 天 · 今天还没记录';
  }
  if (streak.broken) {
    return '连续记录已归零 · 补上缺少的日期可恢复连续天数';
  }
  return '今天记一笔，连续记录从 1 天开始';
}

/// 连续记录展示开关（默认开启；仅本机 SharedPreferences，不联网）。
///
/// 关闭只是不在今日卡展示连续天数，记录本身仍正常保存。
class EngagementPrefs {
  EngagementPrefs._();

  static const String streakEnabledKey = 'ibd_g1_streak_enabled';

  /// 存量用户与测试环境未设置时默认开启（轻量，不打扰）。
  static Future<bool> loadStreakEnabled() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getBool(streakEnabledKey) ?? true;
  }

  static Future<void> saveStreakEnabled(bool enabled) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(streakEnabledKey, enabled);
  }
}
