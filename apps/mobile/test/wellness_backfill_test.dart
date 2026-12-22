import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/checkin/symptom_wellness.dart';
import 'package:ibd_mobile/core/checkin/wellness_backfill.dart';

void main() {
  group('V13-28 体温量程校验', () {
    test('空值合法（未测量）', () {
      expect(feverRangeIssue(null), isNull);
    });

    test('35–42℃ 之间合法', () {
      expect(feverRangeIssue(35), isNull);
      expect(feverRangeIssue(36.5), isNull);
      expect(feverRangeIssue(38.0), isNull);
      expect(feverRangeIssue(42), isNull);
    });

    test('越界拒绝并给出可读提示', () {
      final low = feverRangeIssue(34.9);
      expect(low, isNotNull);
      expect(low, contains('35'));
      expect(low, contains('42'));
      expect(low, contains('34.9'));

      final high = feverRangeIssue(42.1);
      expect(high, isNotNull);
      expect(high, contains('42.1'));
    });
  });

  group('V13-28 体重校验', () {
    test('空值与合理值合法', () {
      expect(weightRangeIssue(null), isNull);
      expect(weightRangeIssue(55), isNull);
      expect(weightRangeIssue(1), isNull);
      expect(weightRangeIssue(400), isNull);
    });

    test('0 或超大量程拒绝', () {
      expect(weightRangeIssue(0), isNotNull);
      expect(weightRangeIssue(401), isNotNull);
    });
  });

  group('V13-28 草稿只带被触碰的字段', () {
    test('未触碰的字段不出现在补丁里', () {
      const draft = WellnessBackfillDraft(date: '2026-12-20');
      expect(draft.isEmpty, isTrue);
      expect(draft.toPatch(), isEmpty);
      expect(draft.issue, isNull);
    });

    test('触碰的字段写补丁，未触碰的保持不改动', () {
      const draft = WellnessBackfillDraft(
        date: '2026-12-20',
        weightKg: 58.5,
        weightTouched: true,
        feverC: 39,
        feverTouched: false,
      );
      expect(draft.isEmpty, isFalse);
      expect(draft.toPatch(), {'weight_kg': 58.5});
    });

    test('开关的「未记录」写成 null，与 false 区分', () {
      const draft = WellnessBackfillDraft(
        date: '2026-12-20',
        flareFlag: null,
        flareTouched: true,
        nocturnalSymptom: false,
        nocturnalTouched: true,
      );
      expect(draft.toPatch(), {
        'flare_flag': null,
        'nocturnal_symptom': 0,
      });
    });

    test('体温越界时草稿报出同一个问题，挡住保存', () {
      const draft = WellnessBackfillDraft(
        date: '2026-12-20',
        feverC: 45,
        feverTouched: true,
      );
      expect(draft.issue, isNotNull);
      expect(draft.issue, contains('45'));
    });
  });

  group('V13-28 Flare 联动提示', () {
    test('体温 >38℃ 提示计入发作预警', () {
      final note = flareLinkageNote(feverC: 38.5, flareFlag: false);
      expect(note, isNotNull);
      expect(note, contains('38.5'));
      expect(note, contains('发作预警'));
    });

    test('38℃ 本身不触发（严格大于）', () {
      expect(flareLinkageNote(feverC: 38.0), isNull);
    });

    test('自述急性加重提示写预警原因', () {
      final note = flareLinkageNote(flareFlag: true);
      expect(note, contains('今日自述急性加重'));
    });

    test('两者都有时合并成一句，都没有时为空', () {
      final both = flareLinkageNote(feverC: 39, flareFlag: true);
      expect(both, contains('发作预警'));
      expect(both, contains('今日自述急性加重'));
      expect(both, contains('；'));
      expect(flareLinkageNote(), isNull);
    });
  });

  group('V13-28 保存反馈与既有记录提示', () {
    test('空草稿说明未改动任何一项', () {
      const draft = WellnessBackfillDraft(date: '2026-12-20');
      expect(wellnessBackfillSavedLabel(draft), '2026-12-20 未改动任何一项');
    });

    test('有值草稿列出各项', () {
      const draft = WellnessBackfillDraft(
        date: '2026-12-20',
        weightKg: 58,
        weightTouched: true,
        feverC: 37.2,
        feverTouched: true,
        nocturnalSymptom: true,
        nocturnalTouched: true,
      );
      final label = wellnessBackfillSavedLabel(draft);
      expect(label, contains('2026-12-20 已补录'));
      expect(label, contains('体重 58 kg'));
      expect(label, contains('体温 37.2℃'));
      expect(label, contains('夜间症状：有'));
    });

    test('已有日记的提示说明只改四项', () {
      expect(wellnessBackfillExistingNote(true), contains('只会更新'));
      expect(wellnessBackfillExistingNote(true), contains('保持不变'));
      expect(wellnessBackfillExistingNote(false), contains('新建一条日记'));
    });
  });

  group('V13-28 输入解析复用打卡页口径', () {
    test('带单位与全角句点都能解析', () {
      expect(wellnessNumberFromText('37。5℃'), 37.5);
      expect(wellnessNumberFromText('58kg'), 58);
      expect(wellnessNumberFromText(''), isNull);
      expect(wellnessNumberFromText('很多'), isNull);
    });
  });
}
