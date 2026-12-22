import 'package:ibd_mobile/core/checkin/symptom_wellness.dart';
import 'package:ibd_mobile/core/db/repositories.dart';
import 'package:ibd_mobile/core/flare/flare_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_ibd_repos.dart';

/// 发作预警里的检验分支在无库测试环境下不可用，这里固定返回空序列。
class _EmptyLabs extends LabSeriesRepository {
  @override
  Future<List<Map<String, dynamic>>> seriesByName(String nameNorm) async =>
      const [];
}

FlareService _flareWith(InMemoryIbdStore store) => FlareService(
      symptoms: FakeSymptomRepository(store),
      bathroom: FakeBathroomRepository(store),
      labs: _EmptyLabs(),
    );

void main() {
  group('V13-19 体重/体温口径', () {
    test('未记录是 null，不是 0', () {
      final empty = <String, dynamic>{'date': '2026-01-01'};
      expect(weightKgOfRow(empty), isNull);
      expect(feverCOfRow(empty), isNull);
      expect(flareFlagOfRow(empty), isNull);
      expect(nocturnalSymptomOfRow(empty), isNull);
      // 显式 0 必须与 null 区分：0 是记录，不是「没记录」。
      final zero = <String, dynamic>{'weight_kg': 0, 'fever_c': 0};
      expect(weightKgOfRow(zero), 0);
      expect(feverCOfRow(zero), 0);
    });

    test('布尔字段 1/0 归一，未记录保持 null', () {
      expect(flareFlagOfRow({'flare_flag': 1}), isTrue);
      expect(flareFlagOfRow({'flare_flag': 0}), isFalse);
      expect(flareFlagOfRow({'flare_flag': '1'}), isTrue);
      expect(nocturnalSymptomOfRow({'nocturnal_symptom': 1}), isTrue);
      expect(nocturnalSymptomOfRow({'nocturnal_symptom': 0}), isFalse);
      expect(nocturnalSymptomOfRow({'nocturnal_symptom': null}), isNull);
    });

    test('体温严格大于 38℃ 才算红，38.0 与未量都不算', () {
      expect(kFeverRedThresholdC, 38.0);
      expect(feverTriggersRed(38.1), isTrue);
      expect(feverTriggersRed(38.5), isTrue);
      expect(feverTriggersRed(38.0), isFalse);
      expect(feverTriggersRed(37.9), isFalse);
      expect(feverTriggersRed(null), isFalse);
      expect(feverFlareReason(38.5), '体温 38.5℃（>38℃）');
      expect(feverFlareReason(38.0), isNull);
      expect(feverFlareReason(null), isNull);
    });

    test('体重文本解析：全角句点、单位后缀、非法输入', () {
      expect(wellnessNumberFromText('62.5'), 62.5);
      expect(wellnessNumberFromText('62．5'), 62.5);
      expect(wellnessNumberFromText('62.5kg'), 62.5);
      expect(wellnessNumberFromText(' 36.8 ℃ '), 36.8);
      expect(wellnessNumberFromText('38°C'), 38.0);
      expect(wellnessNumberFromText('62.5 公斤'), 62.5);
      expect(wellnessNumberFromText(''), isNull);
      expect(wellnessNumberFromText('昨天'), isNull);
    });

    test('体重点只收有值行并按日期升序', () {
      final rows = <Map<String, dynamic>>[
        {'date': '2026-01-03', 'weight_kg': 61.0},
        {'date': '2026-01-01', 'weight_kg': 62.0},
        {'date': '2026-01-02'},
        {'date': '2026-01-04', 'weight_kg': null},
      ];
      final points = weightPoints(rows);
      expect(points.map((p) => p.date).toList(), [
        '2026-01-01',
        '2026-01-03',
      ]);
      expect(points.map((p) => p.value).toList(), [62.0, 61.0]);
      expect(weightPoints(const []), isEmpty);
    });

    test('wellnessValueLabel 空值显示未记录', () {
      expect(wellnessValueLabel(62.5, 'kg'), '62.5kg');
      expect(wellnessValueLabel(null, 'kg'), '未记录');
    });
  });

  group('V13-19 体温进入发作预警', () {
    test('体温 38.5℃ 触发红色并给出原因；38.0 与未量不触发', () async {
      final store = InMemoryIbdStore();
      final flare = _flareWith(store);

      store.symptoms['2026-01-05'] = {
        'date': '2026-01-05',
        'fever_c': 38.5,
      };
      final hot = await flare.assess();
      expect(hot.level, FlareLevel.red);
      expect(hot.reasons.any((r) => r.contains('38.5℃')), isTrue);

      store.symptoms['2026-01-05'] = {
        'date': '2026-01-05',
        'fever_c': 38.0,
      };
      final borderline = await flare.assess();
      expect(borderline.level, isNot(FlareLevel.red));
      expect(borderline.reasons.any((r) => r.contains('体温')), isFalse);

      store.symptoms['2026-01-05'] = {'date': '2026-01-05'};
      final unknown = await flare.assess();
      expect(unknown.level, isNot(FlareLevel.red));
    });

    test('自述急性加重直接进入原因列表', () async {
      final store = InMemoryIbdStore();
      final flare = _flareWith(store);
      store.symptoms['2026-02-01'] = {
        'date': '2026-02-01',
        'flare_flag': 1,
      };
      final r = await flare.assess();
      expect(r.level, FlareLevel.red);
      expect(r.reasons, contains('今日自述急性加重'));
    });
  });
}
