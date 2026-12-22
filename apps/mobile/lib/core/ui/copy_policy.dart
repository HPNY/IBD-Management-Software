/// 文案合规：建议性医疗措辞禁词表（V13-40，PRD §1.5 / §2.7.3）。
///
/// 只收「建议性医疗措辞」的固定搭配，不收裸词「建议 / 应该 / 必须」：
/// 后者会命中免责声明（「非治疗建议」）、表单校验（「需填写原因」）与
/// 规则表的禁词自述，属于元说明而非对患者的建议。
///
/// 判定口径（与验收一致）：全仓 UI 文案 grep 下列短语 0 命中。
const List<String> kAdvisoryPhrases = <String>[
  '建议复查',
  '建议近期',
  '建议立即',
  '建议就医',
  '建议联系',
  '建议补水',
  '建议停药',
  '建议加用',
  '建议调整',
  '建议尽快',
  '建议到',
  '建议行',
  '推荐治疗',
  '应加用',
  '宜加用',
  '请遵医嘱服药',
];

/// 解读页允许出现的「边界声明」关键片段（PRD §1.5 三边界）。
const String kBoundaryMarker = '只记录、只提醒、只描述趋势';

/// 解读类页面（V13-01 定义的 5 个）：底部必须常驻 [DisclaimerFooter]。
const List<String> kInterpretationPages = <String>[
  'activity_detail_page.dart',
  'drug_review_page.dart',
  'flare_page.dart',
  'ai_rules_page.dart',
  'food_stool_page.dart'
];

/// 提示语句式：出现症状变化时引导「复诊时向医生出示」，不给项目与时间。
const String kShowToDoctorPhrase = '复诊时向医生出示';

/// 返回 [text] 命中的建议性措辞（空列表表示合规）。
List<String> advisoryHitsIn(String text) =>
    kAdvisoryPhrases.where(text.contains).toList(growable: false);
