/// 检验参考区间与分层口径的唯一事实源（V13-04）。
///
/// 数值来源：docs/audit-evidence/v13-medical-evidence.md §1（FCP 分层）。
/// 口径：≤50 阴性 / 50–150 灰区 / >150 提示活动性炎症（AGA 2023 场景）。
/// 200 μg/g 只是某院报告单的参考上限示例（本机报告 <200），
/// 既不是通用阈值，也不是「缓解线」；各实验室界值不同，展示须标注来源。
/// 参考线只作展示，不构成诊断结论。
library;

/// 阴性界值（多数试剂厂商 cut-off）。
const double kFcpNegativeMax = 50;

/// 灰区上限（AGA 2023：<150 μg/g 用于排除活动性炎症）。
const double kFcpGrayMax = 150;

/// 某院报告参考上限示例（浙大二院报告单 `<200`），不是通用阈值/缓解线。
const double kFcpReportRefMaxExample = 200;

/// 粪便钙卫蛋白在趋势页的规范名，与 lab_panels 的 nameNorm 一致。
const String kFcpMetricName = '粪便钙卫蛋白';

enum FcpTier { negative, gray, active }

class FcpTierSpec {
  const FcpTierSpec({
    required this.tier,
    required this.label,
    required this.range,
    required this.source,
    required this.meaning,
  });

  final FcpTier tier;
  final String label;
  final String range;
  final String source;
  final String meaning;
}

/// 三层分层口径，顺序即数值由低到高。
const List<FcpTierSpec> kFcpTiers = [
  FcpTierSpec(
    tier: FcpTier.negative,
    label: '阴性',
    range: '≤ 50',
    source: '试剂厂商 cut-off',
    meaning: '通常提示无明显肠道炎症活动',
  ),
  FcpTierSpec(
    tier: FcpTier.gray,
    label: '灰区',
    range: '50–150',
    source: 'AGA 2023 场景阈值',
    meaning: '需结合症状与其他指标，由医生判断',
  ),
  FcpTierSpec(
    tier: FcpTier.active,
    label: '提示活动性炎症',
    range: '> 150',
    source: 'AGA 2023 场景阈值',
    meaning: '仅作提示，是否活动以医生判断与内镜为准',
  ),
];

FcpTierSpec fcpTierOf(double value) {
  if (value <= kFcpNegativeMax) return kFcpTiers[0];
  if (value <= kFcpGrayMax) return kFcpTiers[1];
  return kFcpTiers[2];
}

/// 趋势页图例与来源标注（V13-04 验收：图例含三层区间 + 参考线非诊断结论）。
const String kFcpRefLegendNote = '参考线仅作展示，不构成诊断结论。来源：v13-medical-evidence.md'
    '（试剂 cut-off 50 / AGA 2023 <150，AGA 场景）；200 为某院报告参考上限示例。';
