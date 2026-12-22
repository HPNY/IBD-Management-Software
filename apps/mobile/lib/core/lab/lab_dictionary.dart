/// 指标字典（V13-07）：核心 14 项 + 可选 26 项。
///
/// 口径来源：docs/IBD病程管理程序PRD-v1.3.md §2.1.7（L371-387）。
/// 这是全 App 唯一的指标清单来源：录入面板、趋势指标选择都只读本表；
/// 字典缺项时 apps/mobile/test/lab_dictionary_test.dart 构建失败。
///
/// 命名约定：name 取 App 现有规范名（与 lab_panels.dart 的 nameNorm 一致），
/// PRD 写作名与院内/英文缩写放 aliases；派生指标 derived=true。
/// 参考范围：已由 lab_panels.dart 内置的项标 refSource='mapping'，
/// 未内置范围的项标 refSource='pdf' 且 refMin/refMax 为空——以报告原文为准，
/// 不臆造临床参考区间。来源优先级（PDF 原文 > 映射表）由
/// core/lab/lab_ref_source.dart 实现（V13-09）。
library;

import 'lab_name_match.dart';
import 'lab_panels.dart';
import 'lab_ref_source.dart';
import 'lab_reference.dart';

/// 指标层级：core=PRD 核心 14 项；optional=PRD 可选 26 项。
enum LabMetricTier {
  core,
  optional,
}

class LabMetricSpec {
  const LabMetricSpec({
    required this.code,
    required this.name,
    this.aliases = const [],
    required this.unit,
    this.refMin,
    this.refMax,
    this.refSource = 'mapping',
    required this.tier,
    this.derived = false,
    this.conflicts = const [],
    this.note,
    this.referenceNote,
  });

  /// 字典编码，全表唯一（趋势/宽表列名用它，V13-08）。
  final String code;

  /// 规范中文名，与录入/趋势使用的 nameNorm 一致。
  final String name;

  /// 别名：PRD 写作名、英文缩写、院内常见写法。解析匹配用。
  final List<String> aliases;

  final String unit;
  final double? refMin;
  final double? refMax;

  /// 'mapping'=映射表默认值；'pdf'=以报告原文为准（V13-09 起两值并存）。
  final String refSource;

  final LabMetricTier tier;

  /// 派生指标（如 eGFR、转铁蛋白饱和度），不由报告直接给出。
  final bool derived;

  /// 冲突排除：PRD §2.1.7 规则 2，解析时这些名字不得匹配到本指标。
  final List<String> conflicts;

  final String? note;

  /// 参考区间来源/分层说明，UI 原样展示（如 FCP 三层口径）。
  final String? referenceNote;

  String get displayRef {
    final min = refMin;
    final max = refMax;
    if (min != null && max != null) return '$min–$max';
    if (max != null) return '<$max';
    if (min != null) return '>$min';
    return '';
  }

  String? flagOf(double value) {
    final max = refMax;
    final min = refMin;
    if (max != null && value > max) return 'high';
    if (min != null && value < min) return 'low';
    return null;
  }

  /// 映射侧来源（V13-09）：'mapping'=有默认区间；'pdf'=以报告原文为准。
  RefSource get refSourceEnum => RefSource.parse(refSource);

  /// 转成录入面板/套餐用的 LabItemSpec，保证两处单位与参考范围同源。
  LabItemSpec toLabItemSpec() => LabItemSpec(
        nameNorm: name,
        nameRaw: aliases.isEmpty ? null : aliases.first,
        unit: unit,
        refMin: refMin,
        refMax: refMax,
        referenceNote: referenceNote,
        refSource: refSourceEnum,
      );
}

/// PRD §2.1.7 核心 14 项。顺序即趋势下拉顺序。
const List<LabMetricSpec> kCoreLabMetrics = [
  LabMetricSpec(
    code: 'CRP',
    name: '超敏C反应蛋白',
    aliases: ['hs-CRP', 'CRP', '超敏C反应蛋白'],
    unit: 'mg/L',
    refMax: 5.0,
    tier: LabMetricTier.core,
    note: 'PRD 写作「CRP 超敏C反应蛋白」；普通 C反应蛋白为套餐附加项，不属字典 40 项',
  ),
  LabMetricSpec(
    code: 'ESR',
    name: '血沉',
    aliases: ['ESR', '红细胞沉降率'],
    unit: 'mm/h',
    refMax: 15,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'FCP',
    name: '粪便钙卫蛋白',
    aliases: ['FC', '钙卫蛋白', 'calprotectin'],
    unit: 'μg/g',
    refMax: kFcpReportRefMaxExample,
    tier: LabMetricTier.core,
    referenceNote: kFcpRefLegendNote,
    note: '分层 ≤50 / 50–150 / >150（AGA 场景）；200 仅为某院报告上限示例，非缓解线',
  ),
  LabMetricSpec(
    code: 'WBC',
    name: '白细胞计数',
    aliases: ['WBC', '白细胞'],
    unit: '10^9/L',
    refMin: 3.5,
    refMax: 9.5,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'Hb',
    name: '血红蛋白',
    aliases: ['Hb', 'HGB'],
    unit: 'g/L',
    refMin: 130,
    refMax: 175,
    tier: LabMetricTier.core,
    // V13-25：边界包含后「糖化血红蛋白」会子串命中「血红蛋白」，显式排除。
    conflicts: ['糖化血红蛋白', '糖化血红蛋白A1c'],
  ),
  LabMetricSpec(
    code: 'LYM',
    name: '淋巴细胞',
    aliases: ['LYM', 'LY', '淋巴细胞百分率'],
    unit: '10^9/L',
    refMin: 1.1,
    refMax: 3.2,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'NEU',
    name: '中性粒细胞',
    aliases: ['NEUT', 'NEU', '中性粒细胞绝对值'],
    unit: '10^9/L',
    refMin: 1.8,
    refMax: 6.3,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'PLT',
    name: '血小板计数',
    aliases: ['PLT', '血小板'],
    unit: '10^9/L',
    refMin: 125,
    refMax: 350,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'ALB',
    name: '白蛋白',
    aliases: ['ALB', '白蛋白'],
    unit: 'g/L',
    refMin: 40,
    refMax: 55,
    tier: LabMetricTier.core,
    conflicts: [
      '白球比',
      '球蛋白',
      '前白蛋白',
      '白蛋白/球蛋白',
      'A/G',
      'AG',
    ],
  ),
  LabMetricSpec(
    code: 'ALT',
    name: '丙氨酸氨基转移酶',
    aliases: ['ALT', '谷丙转氨酶'],
    unit: 'U/L',
    refMax: 40,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'AST',
    name: '天门冬氨酸氨基转移酶',
    aliases: ['AST', '谷草转氨酶', '天冬氨酸氨基转移酶'],
    unit: 'U/L',
    refMax: 40,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'CR',
    name: '肌酐',
    aliases: ['Cr', 'CREA', '血肌酐'],
    unit: 'μmol/L',
    refMin: 41,
    refMax: 81,
    tier: LabMetricTier.core,
    conflicts: ['肌酸激酶'],
  ),
  LabMetricSpec(
    code: 'UA',
    name: '尿酸',
    aliases: ['UA', '血尿酸'],
    unit: 'μmol/L',
    refMin: 208,
    refMax: 428,
    tier: LabMetricTier.core,
  ),
  LabMetricSpec(
    code: 'eGFR',
    name: '估算肾小球滤过率',
    aliases: ['eGFR', '肾小球滤过率', 'GFR'],
    unit: 'mL/min',
    refMin: 90,
    tier: LabMetricTier.core,
    derived: true,
    note: '派生：由肌酐 + 年龄/性别推算；公式与来源待规则批确认',
  ),
];

/// PRD §2.1.7 可选 26 项。
const List<LabMetricSpec> kOptionalLabMetrics = [
  LabMetricSpec(
    code: 'FOB',
    name: '粪便隐血',
    aliases: ['OB', '潜血', '粪便潜血'],
    unit: '定性',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    note: '定性指标按原文记录，不参与数值比较（PRD §2.1.7 规则 5）',
  ),
  LabMetricSpec(
    code: 'ALP',
    name: '碱性磷酸酶',
    aliases: ['ALP'],
    unit: 'U/L',
    refMin: 45,
    refMax: 125,
    tier: LabMetricTier.optional,
    conflicts: ['磷'],
  ),
  LabMetricSpec(
    code: 'GGT',
    name: 'γ-谷氨酰转肽酶',
    aliases: ['GGT', 'γ-GT', '谷氨酰转肽酶'],
    unit: 'U/L',
    refMax: 50,
    tier: LabMetricTier.optional,
    conflicts: ['丙氨酸氨基转移酶', '天门冬氨酸氨基转移酶'],
  ),
  LabMetricSpec(
    code: 'TBIL',
    name: '总胆红素',
    aliases: ['TBIL', 'STB'],
    unit: 'μmol/L',
    refMin: 3.4,
    refMax: 20.5,
    tier: LabMetricTier.optional,
    conflicts: ['直接胆红素', '间接胆红素'],
  ),
  LabMetricSpec(
    code: 'DBIL',
    name: '直接胆红素',
    aliases: ['DBIL', '结合胆红素'],
    unit: 'μmol/L',
    refMax: 6.8,
    tier: LabMetricTier.optional,
    conflicts: ['总胆红素', '间接胆红素'],
  ),
  LabMetricSpec(
    code: 'IBIL',
    name: '间接胆红素',
    aliases: ['IBIL', '非结合胆红素'],
    unit: 'μmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    conflicts: ['总胆红素', '直接胆红素'],
  ),
  LabMetricSpec(
    code: 'TP',
    name: '总蛋白',
    aliases: ['TP', '血清总蛋白'],
    unit: 'g/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    conflicts: ['白蛋白', '球蛋白', '前白蛋白', '血清铁蛋白'],
  ),
  LabMetricSpec(
    code: 'GLB',
    name: '球蛋白',
    aliases: ['GLB', '血清球蛋白'],
    unit: 'g/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    conflicts: ['白蛋白', '总蛋白', '前白蛋白'],
  ),
  LabMetricSpec(
    code: 'AGR',
    name: '白球比',
    aliases: [
      'A/G',
      'AG',
      '白球比例',
      '白蛋白/球蛋白比值',
      '白蛋白/球蛋白',
    ],
    unit: '比值',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    conflicts: ['白蛋白', '球蛋白'],
  ),
  LabMetricSpec(
    code: 'PA',
    name: '前白蛋白',
    aliases: ['PA', '转甲状腺素蛋白'],
    unit: 'mg/L',
    refMin: 200,
    refMax: 400,
    tier: LabMetricTier.optional,
    conflicts: ['白蛋白', '总蛋白'],
  ),
  LabMetricSpec(
    code: 'FER',
    name: '血清铁蛋白',
    aliases: ['FER', '铁蛋白', 'Ferritin'],
    unit: 'μg/L',
    refMin: 30,
    refMax: 400,
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'FE',
    name: '血清铁',
    aliases: ['FE', 'SI', '铁'],
    unit: 'μmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'TSAT',
    name: '转铁蛋白饱和度',
    aliases: ['TSAT', '铁饱和度'],
    unit: '%',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    derived: true,
    note: '派生：血清铁 / 总铁结合力 × 100%；两输入缺失时不计算',
  ),
  LabMetricSpec(
    code: 'TIBC',
    name: '总铁结合力',
    aliases: ['TIBC'],
    unit: 'μmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'B12',
    name: '维生素B12',
    aliases: ['VB12', 'B12', '钴胺素'],
    unit: 'pmol/L',
    refMin: 145,
    refMax: 569,
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'FOL',
    name: '叶酸',
    aliases: ['Folate', 'FA'],
    unit: 'nmol/L',
    refMin: 7.0,
    refMax: 46.4,
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'VD',
    name: '25-羟基维生素D',
    aliases: ['VD', '25-OH-VD', '维生素D'],
    unit: 'nmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'CA',
    name: '钙',
    aliases: ['Ca', '血钙'],
    unit: 'mmol/L',
    refMin: 2.11,
    refMax: 2.52,
    tier: LabMetricTier.optional,
    // V13-25：排除词补 FCP 的别名「钙卫蛋白」，否则「钙卫蛋白」会命中「钙」。
    conflicts: ['粪便钙卫蛋白', '钙卫蛋白'],
  ),
  LabMetricSpec(
    code: 'P',
    name: '磷',
    aliases: ['P', '血磷', '无机磷'],
    unit: 'mmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    // V13-25：单字名「磷」必须靠排除清单挡住「碱性磷酸酶」等长词。
    conflicts: ['碱性磷酸酶', '磷酸肌酸', '磷酸盐'],
  ),
  LabMetricSpec(
    code: 'MG',
    name: '镁',
    aliases: ['Mg', '血镁'],
    unit: 'mmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'TG',
    name: '甘油三酯',
    aliases: ['TG'],
    unit: 'mmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'TC',
    name: '总胆固醇',
    aliases: ['TC', '胆固醇'],
    unit: 'mmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'LDL-C',
    name: '低密度脂蛋白胆固醇',
    aliases: ['LDL-C', 'LDL', '低密度脂蛋白'],
    unit: 'mmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'HDL-C',
    name: '高密度脂蛋白胆固醇',
    aliases: ['HDL-C', 'HDL', '高密度脂蛋白'],
    unit: 'mmol/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
  ),
  LabMetricSpec(
    code: 'CK',
    name: '肌酸激酶',
    aliases: ['CK', 'CPK', '肌酸磷酸激酶'],
    unit: 'U/L',
    refSource: 'pdf',
    tier: LabMetricTier.optional,
    conflicts: ['肌酐'],
  ),
  LabMetricSpec(
    code: 'BUN',
    name: '尿素氮',
    aliases: ['BUN', '尿素'],
    unit: 'mmol/L',
    refMin: 2.9,
    refMax: 8.2,
    tier: LabMetricTier.optional,
  ),
];

/// 字典全表：核心 14 + 可选 26 = 40 行（验收口径，勿追加第三类）。
const List<LabMetricSpec> kLabDictionary = [
  ...kCoreLabMetrics,
  ...kOptionalLabMetrics,
];

const List<String> kCoreMetricCodes = [
  'CRP',
  'ESR',
  'FCP',
  'WBC',
  'Hb',
  'LYM',
  'NEU',
  'PLT',
  'ALB',
  'ALT',
  'AST',
  'CR',
  'UA',
  'eGFR',
];

const List<String> kOptionalMetricCodes = [
  'FOB',
  'ALP',
  'GGT',
  'TBIL',
  'DBIL',
  'IBIL',
  'TP',
  'GLB',
  'AGR',
  'PA',
  'FER',
  'FE',
  'TSAT',
  'TIBC',
  'B12',
  'FOL',
  'VD',
  'CA',
  'P',
  'MG',
  'TG',
  'TC',
  'LDL-C',
  'HDL-C',
  'CK',
  'BUN',
];

/// 套餐模板里存在、但不属 PRD 字典 40 项的指标。
/// 只允许出现在套餐勾选项中；趋势下拉只读字典，因此不含这些名字。
const List<String> kLabPanelExtraNames = [
  '红细胞压积',
  'C反应蛋白',
  '降钙素原',
  '钾',
  '钠',
];

/// 核心 14 项规范名（趋势下拉、宽表核心列同源）。
List<String> get kCoreMetricNames =>
    kCoreLabMetrics.map((m) => m.name).toList(growable: false);

/// 可选 26 项规范名。
List<String> get kOptionalMetricNames =>
    kOptionalLabMetrics.map((m) => m.name).toList(growable: false);

LabMetricSpec? labMetricByCode(String code) {
  for (final m in kLabDictionary) {
    if (m.code == code) return m;
  }
  return null;
}

/// 按规范名精确查字典（与 lab_panels 的 nameNorm 对齐）。
LabMetricSpec? labMetricByName(String name) {
  for (final m in kLabDictionary) {
    if (m.name == name) return m;
  }
  return null;
}

/// 候选匹配（V13-25 起走 [MetricNameRuleSet]，规则可配置）：
/// 1) 规范名/编码/别名精确优先，精确命中即返回；
/// 2) 其余按「边界包含」匹配——拉丁别名整词（`CR` 不命中 `CRP`），
///    中文靠排除清单（`碱性磷酸酶` 不命中 `磷`）；
/// 3) 命中 `conflicts` 任一排除词的指标直接淘汰；
/// 4) 多候选按命中长度取最长（更具体），长度并列才全部返回。
List<LabMetricSpec> labMetricCandidates(
  String raw, {
  MetricNameRuleSet rules = MetricNameRuleSet.standard,
}) {
  final text = raw.trim();
  if (text.isEmpty) return const [];
  final exact = <LabMetricSpec>[];
  for (final m in kLabDictionary) {
    if (m.name == text || m.code == text || m.aliases.contains(text)) {
      exact.add(m);
    }
  }
  if (exact.isNotEmpty) return exact;

  final scored = <({int length, LabMetricSpec spec})>[];
  for (final m in kLabDictionary) {
    final ownTerms = [m.name, ...m.aliases];
    if (rules.excludedBy(
      conflicts: m.conflicts,
      text: text,
      ownTerms: ownTerms,
    )) {
      continue;
    }
    var best = 0;
    for (final term in [...ownTerms, m.code]) {
      final len = rules.matchLength(text, term);
      if (len > best) best = len;
    }
    if (best > 0) scored.add((length: best, spec: m));
  }
  if (scored.isEmpty) return const [];
  final top = rules.selectLongest(scored.map((e) => e.length));
  return [
    for (final e in scored)
      if (top.contains(e.length)) e.spec
  ];
}

/// 唯一命中才返回；多候选返回 null，交由解析层进待核对（PRD §2.1.7 规则 3）。
LabMetricSpec? resolveLabMetric(String raw) {
  final candidates = labMetricCandidates(raw);
  if (candidates.length != 1) return null;
  return candidates.first;
}

/// 字典指标 → 录入面板行（单位/参考范围同源）。
List<LabItemSpec> labItemSpecsForMetrics(
  Iterable<LabMetricSpec> metrics,
) =>
    metrics.map((m) => m.toLabItemSpec()).toList(growable: false);

/// 构建期不变量：供测试与 main 调试断言复用。
String? labDictionaryInvariantError() {
  if (kCoreLabMetrics.length != 14) {
    return '核心指标应为 14 项，实际 ${kCoreLabMetrics.length}';
  }
  if (kOptionalLabMetrics.length != 26) {
    return '可选指标应为 26 项，实际 ${kOptionalLabMetrics.length}';
  }
  if (kLabDictionary.length != 40) {
    return '字典总行数应为 40，实际 ${kLabDictionary.length}';
  }
  final codes = <String>{};
  for (final m in kLabDictionary) {
    if (!codes.add(m.code)) return '字典编码重复：${m.code}';
  }
  for (final code in [...kCoreMetricCodes, ...kOptionalMetricCodes]) {
    if (labMetricByCode(code) == null) return '缺失字典项：$code';
  }
  if (kCoreMetricCodes.length != 14 || kOptionalMetricCodes.length != 26) {
    return '编码清单与字典行数不一致';
  }
  final names = <String>{};
  for (final m in kLabDictionary) {
    if (!names.add(m.name)) return '字典规范名重复：${m.name}';
  }
  return null;
}
