/// 手动录入检验：大项模板 → 自动带出小项名称/单位/参考范围。
/// nameNorm 与趋势/发作预警使用的规范中文名保持一致。
/// 参考区间与 FCP 分层口径集中在 core/lab/lab_reference.dart（V13-04）。
///
/// V13-07：指标清单以 core/lab/lab_dictionary.dart 为准，本文件只保留套餐模板。
library;

import 'lab_reference.dart';
import 'lab_ref_source.dart';
import 'lab_value.dart';

class LabItemSpec {
  const LabItemSpec({
    required this.nameNorm,
    this.nameRaw,
    required this.unit,
    this.refMin,
    this.refMax,
    this.referenceNote,
    this.refSource = RefSource.mapping,
    this.pdfRefMin,
    this.pdfRefMax,
    this.pdfRefText,
    this.pdfQualitative = false,
  });

  final String nameNorm;
  final String? nameRaw;
  final String unit;

  /// 映射表默认区间（lab_panels/lab_dictionary 常量）。V13-09 起仅作兜底。
  final double? refMin;
  final double? refMax;

  /// 参考区间来源/分层说明（如 FCP 三层口径），UI 原样展示。
  final String? referenceNote;

  /// 映射侧来源：mapping=有默认区间；pdf=以报告原文为准（映射表无默认区间）。
  final RefSource refSource;

  /// 报告原文给出的区间（V13-09：PDF 优先，与映射值并存）。
  final double? pdfRefMin;
  final double? pdfRefMax;
  final String? pdfRefText;

  /// 定性结果（阴性/阳性等）：不参与数值比较。
  final bool pdfQualitative;

  /// 是否拿到了报告原文的参考信息。
  bool get hasPdfRef =>
      pdfRefMin != null ||
      pdfRefMax != null ||
      (pdfRefText?.trim().isNotEmpty ?? false) ||
      pdfQualitative;

  /// 展示用参考范围（PDF 优先，缺失侧回退映射值）。
  /// 定性结果不参与数值比较，两侧都为空。
  double? get effectiveRefMin => pdfQualitative ? null : (pdfRefMin ?? refMin);
  double? get effectiveRefMax => pdfQualitative ? null : (pdfRefMax ?? refMax);

  /// 展示用来源：拿到 PDF 区间即 pdf，否则沿用映射侧声明。
  RefSource get effectiveRefSource =>
      (pdfRefMin != null || pdfRefMax != null) ? RefSource.pdf : refSource;

  /// UI 来源标记：「报告原文」/「来自映射表」。
  String get refSourceLabel => effectiveRefSource.label;

  String get displayRef => formatRefRange(effectiveRefMin, effectiveRefMax);

  /// 参考范围说明：来源 + 分层口径（如 FCP 三层）。
  String? get refDisplayNote {
    final parts = <String>[refSourceLabel];
    if (referenceNote != null && referenceNote!.trim().isNotEmpty) {
      parts.add(referenceNote!);
    }
    return parts.join(' · ');
  }

  /// 挂上报告原文区间（不改动映射侧值）；原文区间为空时原样返回。
  LabItemSpec withPdfRange(PdfRefRange pdf) {
    if (pdf.min == null &&
        pdf.max == null &&
        (pdf.text?.trim().isEmpty ?? true) &&
        !pdf.qualitative) {
      return this;
    }
    return LabItemSpec(
      nameNorm: nameNorm,
      nameRaw: nameRaw,
      unit: unit,
      refMin: refMin,
      refMax: refMax,
      referenceNote: referenceNote,
      refSource: refSource,
      pdfRefMin: pdf.min,
      pdfRefMax: pdf.max,
      pdfRefText: pdf.text,
      pdfQualitative: pdf.qualitative,
    );
  }

  /// high / low / null；未填参考范围时不标注（用展示值判定，PDF 优先）。
  ///
  /// V13-10：只对纯数值生效；定性报告项（pdfQualitative）直接返回 null。
  String? flagOf(double value) => labNumericFlag(
        value,
        refMin: effectiveRefMin,
        refMax: effectiveRefMax,
      );

  /// V13-10：按原文判定——带运算符（`>1800`）或定性（`阴性`）返回 null，
  /// 绝不对这类值做「高于参考上限」的数值判断。
  String? flagOfText(String text) {
    final v = LabValue.parse(text);
    if (!v.canCompare) return null;
    return flagOf(v.value!);
  }

  /// V13-10：按已解析的值语义判定。
  String? flagOfValue(LabValue value) =>
      value.canCompare ? flagOf(value.value!) : null;
}

class LabPanel {
  const LabPanel({
    required this.id,
    required this.title,
    this.subtitle,
    required this.items,
  });

  final String id;
  final String title;
  final String? subtitle;
  final List<LabItemSpec> items;
}

/// 常用检验大项。覆盖 IBD 核心指标与常见复查组合。
const List<LabPanel> kLabPanels = [
  LabPanel(
    id: 'ibd_core',
    title: 'IBD 核心',
    subtitle: '炎症 · 贫血 · 营养',
    items: [
      LabItemSpec(
        nameNorm: '超敏C反应蛋白',
        nameRaw: 'hs-CRP',
        unit: 'mg/L',
        refMax: 5.0,
      ),
      LabItemSpec(nameNorm: '血沉', nameRaw: 'ESR', unit: 'mm/h', refMax: 15),
      LabItemSpec(
        nameNorm: '粪便钙卫蛋白',
        nameRaw: 'FC',
        unit: 'μg/g',
        // 200 仅为某院报告参考上限示例（D-1），不是通用阈值/缓解线。
        refMax: kFcpReportRefMaxExample,
        referenceNote: kFcpRefLegendNote,
      ),
      LabItemSpec(
        nameNorm: '淋巴细胞',
        nameRaw: 'LYM',
        unit: '10^9/L',
        refMin: 1.1,
        refMax: 3.2,
      ),
      LabItemSpec(
        nameNorm: '白蛋白',
        nameRaw: 'ALB',
        unit: 'g/L',
        refMin: 40,
        refMax: 55,
      ),
      LabItemSpec(
        nameNorm: '血红蛋白',
        nameRaw: 'Hb',
        unit: 'g/L',
        refMin: 130,
        refMax: 175,
      ),
      LabItemSpec(
        nameNorm: '尿酸',
        nameRaw: 'UA',
        unit: 'μmol/L',
        refMin: 208,
        refMax: 428,
      ),
    ],
  ),
  LabPanel(
    id: 'cbc',
    title: '血常规',
    subtitle: '五分类常用项',
    items: [
      LabItemSpec(
        nameNorm: '白细胞计数',
        nameRaw: 'WBC',
        unit: '10^9/L',
        refMin: 3.5,
        refMax: 9.5,
      ),
      LabItemSpec(
        nameNorm: '中性粒细胞',
        nameRaw: 'NEUT',
        unit: '10^9/L',
        refMin: 1.8,
        refMax: 6.3,
      ),
      LabItemSpec(
        nameNorm: '淋巴细胞',
        nameRaw: 'LYM',
        unit: '10^9/L',
        refMin: 1.1,
        refMax: 3.2,
      ),
      LabItemSpec(
        nameNorm: '血红蛋白',
        nameRaw: 'Hb',
        unit: 'g/L',
        refMin: 130,
        refMax: 175,
      ),
      LabItemSpec(
        nameNorm: '血小板计数',
        nameRaw: 'PLT',
        unit: '10^9/L',
        refMin: 125,
        refMax: 350,
      ),
      LabItemSpec(
        nameNorm: '红细胞压积',
        nameRaw: 'HCT',
        unit: '%',
        refMin: 40,
        refMax: 50,
      ),
    ],
  ),
  LabPanel(
    id: 'inflammation',
    title: '炎症指标',
    subtitle: 'CRP / 血沉 / 钙卫蛋白',
    items: [
      LabItemSpec(
        nameNorm: '超敏C反应蛋白',
        nameRaw: 'hs-CRP',
        unit: 'mg/L',
        refMax: 5.0,
      ),
      LabItemSpec(
        nameNorm: 'C反应蛋白',
        nameRaw: 'CRP',
        unit: 'mg/L',
        refMax: 8.0,
      ),
      LabItemSpec(nameNorm: '血沉', nameRaw: 'ESR', unit: 'mm/h', refMax: 15),
      LabItemSpec(
        nameNorm: '粪便钙卫蛋白',
        nameRaw: 'FC',
        unit: 'μg/g',
        // 200 仅为某院报告参考上限示例（D-1），不是通用阈值/缓解线。
        refMax: kFcpReportRefMaxExample,
        referenceNote: kFcpRefLegendNote,
      ),
      LabItemSpec(
        nameNorm: '降钙素原',
        nameRaw: 'PCT',
        unit: 'ng/mL',
        refMax: 0.05,
      ),
    ],
  ),
  LabPanel(
    id: 'liver',
    title: '肝功能',
    subtitle: '转氨酶 · 胆红素 · 蛋白',
    items: [
      LabItemSpec(
        nameNorm: '丙氨酸氨基转移酶',
        nameRaw: 'ALT',
        unit: 'U/L',
        refMax: 40,
      ),
      LabItemSpec(
        nameNorm: '天门冬氨酸氨基转移酶',
        nameRaw: 'AST',
        unit: 'U/L',
        refMax: 40,
      ),
      LabItemSpec(
        nameNorm: '白蛋白',
        nameRaw: 'ALB',
        unit: 'g/L',
        refMin: 40,
        refMax: 55,
      ),
      LabItemSpec(
        nameNorm: '总胆红素',
        nameRaw: 'TBIL',
        unit: 'μmol/L',
        refMin: 3.4,
        refMax: 20.5,
      ),
      LabItemSpec(
        nameNorm: '直接胆红素',
        nameRaw: 'DBIL',
        unit: 'μmol/L',
        refMax: 6.8,
      ),
      LabItemSpec(
        nameNorm: 'γ-谷氨酰转肽酶',
        nameRaw: 'GGT',
        unit: 'U/L',
        refMax: 50,
      ),
      LabItemSpec(
        nameNorm: '碱性磷酸酶',
        nameRaw: 'ALP',
        unit: 'U/L',
        refMin: 45,
        refMax: 125,
      ),
    ],
  ),
  LabPanel(
    id: 'kidney_metabolic',
    title: '肾功能代谢',
    subtitle: '尿酸 · 肌酐 · 电解质',
    items: [
      LabItemSpec(
        nameNorm: '尿酸',
        nameRaw: 'UA',
        unit: 'μmol/L',
        refMin: 208,
        refMax: 428,
      ),
      LabItemSpec(
        nameNorm: '肌酐',
        nameRaw: 'Cr',
        unit: 'μmol/L',
        refMin: 41,
        refMax: 81,
      ),
      LabItemSpec(
        nameNorm: '尿素氮',
        nameRaw: 'BUN',
        unit: 'mmol/L',
        refMin: 2.9,
        refMax: 8.2,
      ),
      LabItemSpec(
        nameNorm: '估算肾小球滤过率',
        nameRaw: 'eGFR',
        unit: 'mL/min',
        refMin: 90,
      ),
      LabItemSpec(
        nameNorm: '钾',
        nameRaw: 'K',
        unit: 'mmol/L',
        refMin: 3.5,
        refMax: 5.3,
      ),
      LabItemSpec(
        nameNorm: '钠',
        nameRaw: 'Na',
        unit: 'mmol/L',
        refMin: 137,
        refMax: 147,
      ),
      LabItemSpec(
        nameNorm: '钙',
        nameRaw: 'Ca',
        unit: 'mmol/L',
        refMin: 2.11,
        refMax: 2.52,
      ),
    ],
  ),
  LabPanel(
    id: 'nutrition_anemia',
    title: '营养贫血',
    subtitle: '铁代谢 · 维生素',
    items: [
      LabItemSpec(
        nameNorm: '血红蛋白',
        nameRaw: 'Hb',
        unit: 'g/L',
        refMin: 130,
        refMax: 175,
      ),
      LabItemSpec(
        nameNorm: '血清铁蛋白',
        nameRaw: 'Ferritin',
        unit: 'μg/L',
        refMin: 30,
        refMax: 400,
      ),
      LabItemSpec(
        nameNorm: '维生素B12',
        nameRaw: 'VB12',
        unit: 'pmol/L',
        refMin: 145,
        refMax: 569,
      ),
      LabItemSpec(
        nameNorm: '叶酸',
        nameRaw: 'Folate',
        unit: 'nmol/L',
        refMin: 7.0,
        refMax: 46.4,
      ),
      LabItemSpec(
        nameNorm: '白蛋白',
        nameRaw: 'ALB',
        unit: 'g/L',
        refMin: 40,
        refMax: 55,
      ),
      LabItemSpec(
        nameNorm: '前白蛋白',
        nameRaw: 'PA',
        unit: 'mg/L',
        refMin: 200,
        refMax: 400,
      ),
    ],
  ),
];

/// IBD 核心指标中文规范名（PRD 2.1.3），与 packages/domain-types CORE_LAB_NAMES 同源。
/// 跨副本一致性由 services/parse-worker/app/tests/test_lab_data_consistency.py 守卫。
const List<String> kCoreLabNames = [
  '超敏C反应蛋白',
  '血沉',
  '粪便钙卫蛋白',
  '淋巴细胞',
  '白蛋白',
  '血红蛋白',
  '尿酸',
];

LabPanel? labPanelById(String id) {
  for (final p in kLabPanels) {
    if (p.id == id) return p;
  }
  return null;
}

/// 按 nameNorm 合并多个大项，后选的大项不覆盖已填数值。
List<LabItemSpec> mergeLabItems(Iterable<String> panelIds) {
  final seen = <String>{};
  final out = <LabItemSpec>[];
  for (final id in panelIds) {
    final panel = labPanelById(id);
    if (panel == null) continue;
    for (final item in panel.items) {
      if (seen.add(item.nameNorm)) out.add(item);
    }
  }
  return out;
}
