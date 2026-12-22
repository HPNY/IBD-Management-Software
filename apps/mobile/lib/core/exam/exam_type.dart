/// V13-14：检查类型六值枚举与旧值兼容映射。
///
/// PRD v1.3 §2.1.4「支持的检查类型」：肠镜 / MRI小肠造影 / CTE / 病理 /
/// 超声彩超 / 其他。枚举只做统计与筛选，**UI 必须保留报告原名称**：
/// 数据库 `exams.type` 存原报告名称（原值留档），`exams.type_code` 存这里的
/// 稳定编码。旧数据没有 `type_code`，用 [examTypeFromText] 从原名称回落映射，
/// 保证历史记录也能按六值分组，且永远不出现「未知」。
library;

/// 检查类型六值（顺序即 UI 下拉顺序）。
enum ExamType {
  colonoscopy('colonoscopy', '肠镜'),
  mriEnterography('mri_enterography', 'MRI小肠造影'),
  cte('cte', 'CTE'),
  pathology('pathology', '病理'),
  ultrasound('ultrasound', '超声彩超'),
  other('other', '其他');

  const ExamType(this.code, this.label);

  /// 稳定编码，落库 `exams.type_code`。
  final String code;

  /// 中文展示名，也是 UI 下拉的选项文案。
  final String label;
}

/// 六值全表（UI 下拉、统计分组共用，顺序固定）。
const List<ExamType> kExamTypes = ExamType.values;

/// 一条兼容映射规则：命中任一关键词即归入 [type]。
class ExamTypeRule {
  const ExamTypeRule(this.keywords, this.type);

  /// 关键词（小写、去空白后做包含匹配）。
  final List<String> keywords;

  /// 归入的六值类型。
  final ExamType type;
}

/// 旧值兼容映射表（PRD v1.3 §2.1.4）。
///
/// 顺序有讲究：[ExamType.cte] 必须在 [ExamType.mriEnterography] 之前，
/// 因为「CT小肠造影」同时含「ct小肠」和「小肠造影」；
/// 这里刻意不使用裸「内镜」做关键词，否则「胶囊内镜」会被误判成肠镜。
const List<ExamTypeRule> kExamTypeRules = [
  ExamTypeRule(
    ['肠镜', '结肠镜', '胃肠镜', '胃镜', 'colonoscopy', 'gastroscopy'],
    ExamType.colonoscopy,
  ),
  ExamTypeRule(
    ['cte', 'ct小肠', 'ctenterograph', 'ctenterography'],
    ExamType.cte,
  ),
  ExamTypeRule(
    [
      '小肠造影',
      '小肠充盈',
      'mri小肠',
      'mr小肠',
      '磁共振小肠',
      'enterograph',
      'enteroclysis',
    ],
    ExamType.mriEnterography,
  ),
  ExamTypeRule(['病理', '活检', 'pathology', 'biopsy'], ExamType.pathology),
  ExamTypeRule(
    ['超声', '彩超', 'b超', 'ultrasound', 'sonograph'],
    ExamType.ultrasound,
  ),
];

/// 归一化比较用：转小写并去掉空白与常见分隔符。
String _normalize(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[\s\-_/（）()、,，]+'), '');

/// 把报告里的类型原文映射成六值枚举；无法识别一律归 [ExamType.other]。
///
/// 空值、未知值（含「CT」「X光」「胶囊内镜」等 PRD 明确归入其他的旧值）
/// 都返回 [ExamType.other]，因此统计分组不会出现「未知」。
ExamType examTypeFromText(String? text) {
  final raw = (text ?? '').trim();
  if (raw.isEmpty) return ExamType.other;
  for (final t in ExamType.values) {
    if (raw == t.code || raw == t.label) return t;
  }
  final s = _normalize(raw);
  for (final rule in kExamTypeRules) {
    for (final k in rule.keywords) {
      if (s.contains(k)) return rule.type;
    }
  }
  return ExamType.other;
}

/// 类型原文 → 稳定编码。
String examTypeCodeFromText(String? text) => examTypeFromText(text).code;

/// 稳定编码 → 中文展示名；空串或未知编码返回 null（表示「没有可用编码」）。
String? examTypeLabelFromCode(String? code) {
  final c = (code ?? '').trim();
  if (c.isEmpty) return null;
  for (final t in ExamType.values) {
    if (t.code == c) return t.label;
  }
  return null;
}

/// 编码是否为六值之一。
bool isKnownExamTypeCode(String? code) => examTypeLabelFromCode(code) != null;

/// 从数据库行取六值编码：`type_code` 优先，缺失或为未知编码时回落到
/// `type` 原文映射。旧数据（v16 之前）没有 `type_code`，靠回落保持可分组。
String examTypeCodeOfRow(Map<String, dynamic> row) {
  final stored = examTypeLabelFromCode(row['type_code'] as String?);
  if (stored != null) return examTypeFromText(stored).code;
  return examTypeCodeFromText(row['type'] as String?);
}

/// 从数据库行取六值中文名（统计分组与筛选直接用）。
String examTypeLabelOfRow(Map<String, dynamic> row) =>
    examTypeFromText(examTypeCodeOfRow(row)).label;

/// 从数据库行取「原报告名称」（`exams.type` 原值），空值时回落到六值名。
String examTypeRawOfRow(Map<String, dynamic> row) {
  final raw = (row['type'] as String? ?? '').trim();
  return raw.isEmpty ? examTypeLabelOfRow(row) : raw;
}

/// 列表标题：原报告名称 + 六值归类（两者不同时才追加括号），
/// 既满足「原值留档可查」，又让统计口径一眼可见。
String examTypeDisplayOfRow(Map<String, dynamic> row) {
  final raw = examTypeRawOfRow(row);
  final label = examTypeLabelOfRow(row);
  return label == raw ? raw : '$raw（$label）';
}

/// 按六值统计条数，顺序与 [kExamTypes] 一致（UI 分组计数用）。
Map<ExamType, int> countByExamType(Iterable<Map<String, dynamic>> rows) {
  final counts = <ExamType, int>{for (final t in kExamTypes) t: 0};
  for (final row in rows) {
    counts[examTypeFromText(examTypeCodeOfRow(row))] =
        (counts[examTypeFromText(examTypeCodeOfRow(row))] ?? 0) + 1;
  }
  return counts;
}
