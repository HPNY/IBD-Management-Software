/// R14-11：发作预警摘要文本（供复制 / 分享）。
///
/// 只搬运本次评估的级别、提示与依据，不生成新的判断；固定附一句
/// 「不构成医疗诊断，也不替代医生判断」，与 §2.7.3 文案禁令一致。
library;

import 'flare_repository.dart';
import 'flare_service.dart';

String _two(int v) => v.toString().padLeft(2, '0');

/// `2026-12-22 14:05` 形式的时间戳（ISO 字符串直接截取，解析失败则原样返回）。
String flareSummaryTime(String assessedAt) {
  final parsed = DateTime.tryParse(assessedAt);
  if (parsed == null) return assessedAt;
  final local = parsed.toLocal();
  return '${local.year}-${_two(local.month)}-${_two(local.day)} '
      '${_two(local.hour)}:${_two(local.minute)}';
}

/// 生成可复制的摘要文本。
String flareSummaryText(FlareResult result, {DateTime? at}) {
  final lines = <String>[
    'IBDers 发作预警摘要',
    '评估时间：${flareSummaryTime((at ?? DateTime.now()).toIso8601String())}',
    '级别：${flareLevelLabelOf(result.level.name)}',
    '提示：${result.headline}',
  ];
  if (result.reasons.isEmpty) {
    lines.add('依据：暂无');
  } else {
    lines.add('依据：');
    for (var i = 0; i < result.reasons.length; i++) {
      lines.add('${i + 1}. ${result.reasons[i]}');
    }
  }
  lines.add('');
  lines.add(
    '说明：本摘要由本机症状、排便与检验记录生成，只呈现记录与趋势，'
    '不构成医疗诊断，也不替代医生判断；就诊时可出示给医生。',
  );
  return lines.join('\n');
}

/// 历史记录的一行摘要：`12-22 14:05 · 警告 · 2 条依据`。
String flareAssessmentLine(FlareAssessment item) {
  final time = flareSummaryTime(item.assessedAt);
  final short = time.length >= 16 ? time.substring(5, 16) : time;
  final count = item.reasons.isEmpty ? '无依据' : '${item.reasons.length} 条依据';
  return '$short · ${item.levelLabel} · $count';
}
