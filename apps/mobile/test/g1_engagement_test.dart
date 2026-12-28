import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/engagement/streak.dart';
import 'package:ibd_mobile/core/engagement/weekly_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// G1-MVP-2/3：本机连续记录（不惩罚、可补录恢复、可关闭）与周回顾事实。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('连续记录（本机）', () {
    final today = DateTime(2026, 12, 23, 10, 30);
    String d(int offset) => isoDayOf(DateTime(2026, 12, 23 + offset));

    test('今天首日记录 = 1 天；没有记录时不是断签', () {
      final first = computeStreak([d(0)], today: today);
      expect(first.currentDays, 1);
      expect(first.recordedToday, isTrue);
      expect(first.isFirstTime, isFalse); // 已有今天记录，不是首次空白
      expect(first.broken, isFalse);
      expect(streakSummary(first), contains('已连续记录 1 天'));
      final none = computeStreak(const [], today: today);
      expect(none.currentDays, 0);
      expect(none.broken, isFalse);
      expect(none.isFirstTime, isTrue);
      expect(streakSummary(none), contains('从 1 天开始'));
    });

    test('今天未记从昨天续上，不惩罚', () {
      final s = computeStreak([d(-2), d(-1)], today: today);
      expect(s.currentDays, 2);
      expect(s.recordedToday, isFalse);
      expect(s.broken, isFalse);
      expect(streakSummary(s), '已连续记录 2 天 · 今天还没记录');
    });

    test('断签归零、不羞辱；补录缺失日期可恢复', () {
      final gap =
          computeStreak([d(-4), d(-3)], today: today); // 昨天与今天都没记，且此前有记录
      expect(gap.currentDays, 0);
      expect(gap.broken, isTrue);
      expect(streakSummary(gap), '连续记录已归零 · 补上缺少的日期可恢复连续天数');
      final recovered = computeStreak([d(-4), d(-3), d(-2), d(-1), d(0)],
          today: today); // 补录 -2/-1 与今天
      expect(recovered.currentDays, 5);
      expect(recovered.broken, isFalse);
      expect(recovered.recordedToday, isTrue);
    });

    test('重复日期、非法字符串与未来日期不计入', () {
      final s = computeStreak([
        d(-1),
        d(-1),
        d(0),
        d(1),
        d(2),
        'bad',
        '2026-13-40',
        '',
      ], today: today);
      expect(s.currentDays, 2);
    });

    test('连续记录展示可关闭（仅本机偏好），默认开启', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await EngagementPrefs.loadStreakEnabled(), isTrue);
      await EngagementPrefs.saveStreakEnabled(false);
      expect(await EngagementPrefs.loadStreakEnabled(), isFalse);
      await EngagementPrefs.saveStreakEnabled(true);
      expect(await EngagementPrefs.loadStreakEnabled(), isTrue);
    });
  });

  group('每周回顾（只陈述事实）', () {
    final now = DateTime(2026, 12, 23, 10); // 周三：本周一至今天 3 天
    Map<String, dynamic> row(String date,
            {int? pain, int? diarrhea, int? stool, String? overall}) =>
        {
          'date': date,
          if (pain != null) 'pain_level': pain,
          if (diarrhea != null) 'diarrhea_count': diarrhea,
          if (stool != null) 'stool_type': stool,
          if (overall != null) 'overall_feeling': overall,
        };

    test('空态：没有记录不编造趋势，引导记今天', () {
      final r = buildWeeklyReview(symptomRows: const [], now: now);
      expect(r.isEmpty, isTrue);
      expect(r.recordedDays, 0);
      expect(r.elapsedDays, 3);
      expect(r.missedDays, 3);
      expect(r.headline, '本周还没有记录');
      expect(r.facts, isEmpty);
      expect(r.missedHint, '本周前 3 天还没有记录。');
      expect(r.weekStart, DateTime(2026, 12, 21));
      expect(r.weekEnd, DateTime(2026, 12, 27));
    });

    test('本周记录天数/漏记事实/下次注射与复查文案', () {
      final r = buildWeeklyReview(
        now: now,
        nextInjectionLabel: '12 天',
        nextRecheckLabel: '肠镜 · 20 天',
        symptomRows: [
          row('2026-12-21', pain: 4, diarrhea: 3, stool: 6, overall: 'worse'),
          row('2026-12-21',
              pain: 4, diarrhea: 3, stool: 6, overall: 'worse'), // 同日重复只计一次
          row('2026-12-23', pain: 0, diarrhea: 0, stool: 4, overall: 'same'),
          row('2026-12-27', pain: 7), // 未来日期（本周未到）不计入
        ],
      );
      expect(r.recordedDays, 2);
      expect(r.recordedToday, isTrue);
      expect(r.missedDays, 1);
      expect(r.headline, '本周已记录 2 / 3 天');
      expect(r.missedHint, '本周有 1 天未记录。漏记没有关系，想补记可随时补录。');
      expect(r.nextInjectionLabel, '12 天');
      expect(r.nextRecheckLabel, '肠镜 · 20 天');
      expect(r.facts.map((f) => f.label), ['腹痛', '腹泻次数', 'Bristol', '整体感受']);
      expect(r.facts.first.value, '平均 2 分（2 天有记录）');
      expect(r.facts[1].value, '平均 1.5 次/天（2 天有记录）');
      expect(r.facts[2].value, '最常记录 4 型（1 天）'); // 并列按型别升序，只陈述最常见型
      expect(r.facts[3].value, '和昨天差不多 1 天 · 比昨天差 1 天');
    });

    test('与上周均值比较只给数值事实，不评分/不排名', () {
      final r = buildWeeklyReview(
        now: now,
        symptomRows: [
          row('2026-12-14', pain: 1, diarrhea: 1),
          row('2026-12-15', pain: 3, diarrhea: 3),
          row('2026-12-21', pain: 4, diarrhea: 2),
          row('2026-12-22', pain: 4, diarrhea: 4),
        ],
      );
      expect(r.facts[0].comparison, '较上周同期平均高 2 分');
      expect(r.facts[1].comparison, '较上周同期平均多 1 次'); // 本周均值3 vs 上周2
      final allText =
          r.facts.map((f) => '${f.label}${f.value}${f.comparison}').join();
      expect(allText.contains('积分'), isFalse);
      expect(allText.contains('排行'), isFalse);
    });
  });
}
