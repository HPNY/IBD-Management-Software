import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/medication/medication_change.dart';

void main() {
  test('七类变更：编码唯一、标签齐备、顺序与 PRD 一致', () {
    expect(kMedicationChangeTypes.length, 7);
    expect(
      kMedicationChangeTypes.map((t) => t.code).toList(),
      [
        'start',
        'stop',
        'dose_change',
        'route_change',
        'frequency_change',
        'hold',
        'resume',
      ],
    );
    expect(kMedicationChangeTypes.map((t) => t.label).toSet().length, 7);
  });

  test('旧 5 值映射到七类，无丢失、不改写原值', () {
    expect(kLegacyMedicationChangeCodes.length, 5);
    expect(medicationChangeTypeFromCode('adjust'),
        MedicationChangeType.doseChange);
    expect(medicationChangeTypeFromCode('pause'), MedicationChangeType.hold);
    expect(medicationChangeTypeFromCode('resume'), MedicationChangeType.resume);
    expect(medicationChangeTypeFromCode('stop'), MedicationChangeType.stop);
    expect(medicationChangeTypeFromCode('switch'),
        MedicationChangeType.routeChange);
    for (final code in kLegacyMedicationChangeCodes) {
      expect(medicationChangeTypeFromCode(code), isNotNull, reason: code);
      expect(isLegacyMedicationChangeCode(code), isTrue);
      expect(legacyMedicationChangeCodeOf(code), code);
    }
    // 新编码不留 legacyCode；旧编码原样留档。
    expect(legacyMedicationChangeCodeOf('dose_change'), isNull);
    expect(medicationChangeTypeFromCode('DOSE-CHANGE'),
        MedicationChangeType.doseChange);
    expect(medicationChangeTypeFromCode(' frequency_change '),
        MedicationChangeType.frequencyChange);
  });

  test('未知/空类型不猜：返回 null，不归入任何一类', () {
    expect(medicationChangeTypeFromCode('other'), isNull);
    expect(medicationChangeTypeFromCode(''), isNull);
    expect(medicationChangeTypeFromCode(null), isNull);
    expect(isLegacyMedicationChangeCode('dose_change'), isFalse);
  });

  test('时间轴：倒序排列，无法识别类型的行被丢弃', () {
    final entries = medicationChangeTimeline([
      {
        'change_date': '2026-10-01',
        'drug': '乌帕替尼',
        'change_type': 'start',
        'before_text': '',
        'after_text': '15mg qd',
        'reason': '初治',
        'source': '门诊',
      },
      {
        'change_date': '2026-11-01',
        'drug': '乌帕替尼',
        'change_type': 'adjust', // 旧编码
        'before_text': '15mg qd',
        'after_text': '30mg qd',
      },
      {
        'change_date': '2026-12-01',
        'drug': '不明',
        'change_type': 'whatever',
      },
    ]);
    expect(entries, hasLength(2));
    expect(entries.first.date, '2026-11-01');
    expect(entries.first.type, MedicationChangeType.doseChange);
    expect(entries.first.legacyCode, 'adjust');
    expect(entries.first.sourceLabel, '旧用药记录');
    expect(entries.first.changeSummary, '变更前 15mg qd → 变更后 30mg qd');
    expect(entries.last.type, MedicationChangeType.start);
    expect(entries.last.sourceLabel, '门诊');
  });

  test('七类各占一类：写满七类后每个键计数 ≥1', () {
    final entries = [
      for (final type in kMedicationChangeTypes)
        MedicationChangeEntry(
          date: '2026-12-01',
          type: type,
          drug: '乌帕替尼',
          before: '前',
          after: '后',
        ),
    ];
    final counts = countByMedicationChangeType(entries);
    expect(counts.length, 7);
    for (final type in kMedicationChangeTypes) {
      expect(counts[type.code], 1, reason: type.code);
    }
    expect(countByMedicationChangeType(const []).values.every((v) => v == 0),
        isTrue);
    expect(medicationChangeDisplay(entries.first), contains('开始'));
    expect(medicationChangeDisplay(entries.first), contains('乌帕替尼'));
  });
}
