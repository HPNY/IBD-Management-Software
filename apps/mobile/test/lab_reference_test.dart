import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/core/lab/lab_panels.dart';
import 'package:ibd_mobile/core/lab/lab_reference.dart';

/// V13-04：FCP 分层口径单一事实源 + 趋势页阈值常量唯一。
void main() {
  test('三层分层口径：≤50 阴性 / 50–150 灰区 / >150 提示活动性炎症', () {
    expect(kFcpTiers.length, 3);
    expect(kFcpTiers[0].label, '阴性');
    expect(kFcpTiers[0].range, '≤ 50');
    expect(kFcpTiers[1].label, '灰区');
    expect(kFcpTiers[1].range, '50–150');
    expect(kFcpTiers[2].label, '提示活动性炎症');
    expect(kFcpTiers[2].range, '> 150');
  });

  test('边界值归档：50 属阴性，150 属灰区，150.1 才进活动性炎症', () {
    expect(fcpTierOf(0).tier, FcpTier.negative);
    expect(fcpTierOf(50).tier, FcpTier.negative);
    expect(fcpTierOf(50.1).tier, FcpTier.gray);
    expect(fcpTierOf(150).tier, FcpTier.gray);
    expect(fcpTierOf(150.1).tier, FcpTier.active);
  });

  test('200 仅作某院报告参考上限示例，不参与分层判定', () {
    expect(kFcpReportRefMaxExample, 200);
    // 200 落在 >150 区间，但分层文案不得把它当「缓解线」。
    expect(fcpTierOf(kFcpReportRefMaxExample).tier, FcpTier.active);
    for (final t in kFcpTiers) {
      expect(t.range.contains('200'), isFalse, reason: '分层区间不得出现 200');
    }
  });

  test('lab_panels 的 FCP 参考上限引用同一常量（无第二处 200 字面量）', () {
    for (final panel in kLabPanels) {
      for (final item in panel.items) {
        if (item.nameNorm != kFcpMetricName) continue;
        expect(item.refMax, kFcpReportRefMaxExample);
        expect(item.referenceNote, kFcpRefLegendNote);
      }
    }
    final fcp = kLabPanels
        .expand((p) => p.items)
        .where((e) => e.nameNorm == kFcpMetricName)
        .toList();
    expect(fcp.length, 2, reason: 'IBD 核心与炎症指标两个大项各一条');
  });

  test('图例来源标注含「参考线不构成诊断结论」', () {
    expect(kFcpRefLegendNote, contains('不构成诊断结论'));
    expect(kFcpRefLegendNote, contains('v13-medical-evidence.md'));
    expect(kFcpRefLegendNote, contains('某院报告参考上限示例'));
  });
}
