import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/records/psych_facts.dart';

void main() {
  group('量程与阈值（V13-34）', () {
    test('PHQ-2 / GAD-2 各 0–6，≥3 提示进一步评估', () {
      expect(kPhq2Max, 6);
      expect(kGad2Max, 6);
      expect(kPsychPositiveThreshold, 3);
      expect(psychPositive(2), isFalse);
      expect(psychPositive(3), isTrue);
      expect(psychPositive(6), isTrue);
      expect(psychPositive(null), isFalse);
      expect(psychPositiveEither(phq2: 1, gad2: 3), isTrue);
      expect(psychPositiveEither(phq2: 1, gad2: 2), isFalse);
    });

    test('受影响天数 0–31（一个月口径）', () {
      expect(kWorkAffectedDaysMax, 31);
    });
  });

  group('录入校验', () {
    test('日期必填、至少填一项、越界拒绝', () {
      expect(psychDraftIssue(date: ''), '请选择日期');
      expect(
        psychDraftIssue(date: '2026-12-21'),
        contains('至少填写一项'),
      );
      expect(psychDraftIssue(date: '2026-12-21', phq2: 7), contains('0–6'));
      expect(psychDraftIssue(date: '2026-12-21', phq2: -1), contains('PHQ-2'));
      expect(psychDraftIssue(date: '2026-12-21', gad2: 7), contains('GAD-2'));
      expect(
        psychDraftIssue(date: '2026-12-21', workAffectedDays: 32),
        contains('0–31'),
      );
    });

    test('只填 PHQ-2 也能保存（不要求 PHQ-9 或 GAD-2）', () {
      expect(psychDraftIssue(date: '2026-12-21', phq2: 2), isNull);
      expect(psychDraftIssue(date: '2026-12-21', gad2: 0), isNull);
      expect(psychDraftIssue(date: '2026-12-21', workAffectedDays: 0), isNull);
      expect(
        psychDraftIssue(
          date: '2026-12-21',
          phq2: 3,
          gad2: 2,
          workAffectedDays: 31,
        ),
        isNull,
      );
    });
  });

  group('展示', () {
    test('分数标签与一行摘要', () {
      expect(psychScoreLabel(null), '未记录');
      expect(psychScoreLabel(3), '3/6');
      expect(psychDaysLabel(null), '未记录');
      expect(psychDaysLabel(5), '5 天');
      final line = psychFactLine({
        'check_date': '2026-12-21',
        'phq2': 2,
        'gad2': 3,
        'work_affected_days': 4,
      });
      expect(line, '2026-12-21 · PHQ-2 2/6 · GAD-2 3/6 · 影响 4 天');
    });

    test('提示语只提示不诊断，不含「建议」', () {
      expect(kPsychPositiveNote, contains('≥3 分'));
      expect(kPsychPositiveNote, contains('咨询医生'));
      for (final banned in ['建议', '应该', '必须']) {
        expect(kPsychPositiveNote.contains(banned), isFalse, reason: banned);
        expect(kPsychMonthlyNote.contains(banned), isFalse, reason: banned);
        expect(kPsychNeutralNote.contains(banned), isFalse, reason: banned);
      }
    });
  });

  group('月度节奏（只提示、不阻断）', () {
    test('没有记录不判逾期', () {
      final s =
          psychMonthlyStatus(lastCheckDate: null, now: DateTime(2026, 12, 21));
      expect(s.due, isFalse);
      expect(s.hint, contains('还没有心理筛查记录'));
    });

    test('满一个月到期，含到期日与上次日期', () {
      final due = psychMonthlyStatus(
        lastCheckDate: '2026-11-01',
        now: DateTime(2026, 12, 1),
      );
      expect(due.due, isTrue);
      expect(due.dueDate, DateTime(2026, 12, 1));
      expect(due.hint, contains('2026-11-01'));
      expect(due.hint, contains('不影响其他功能'));

      final early = psychMonthlyStatus(
        lastCheckDate: '2026-11-01',
        now: DateTime(2026, 11, 30),
      );
      expect(early.due, isFalse);
    });

    test('1/31 加一个月夹到 2 月最后一天', () {
      final s = psychMonthlyStatus(
        lastCheckDate: '2026-01-31',
        now: DateTime(2026, 2, 28),
      );
      expect(s.dueDate, DateTime(2026, 2, 28));
      expect(s.due, isTrue);
    });

    test('坏日期按未记录处理，不臆造到期', () {
      final s =
          psychMonthlyStatus(lastCheckDate: '未知', now: DateTime(2026, 12, 21));
      expect(s.due, isFalse);
      expect(s.lastDate, isNull);
    });
  });
}
