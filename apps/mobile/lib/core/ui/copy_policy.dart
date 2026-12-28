/// 文案合规：建议性医疗措辞禁词表（V13-40，PRD §1.5 / §2.7.3）。
///
/// 只收「建议性医疗措辞」的固定搭配，不收裸词「建议 / 应该 / 必须」：
/// 后者会命中免责声明（「非治疗建议」）、表单校验（「需填写原因」）与
/// 规则表的禁词自述，属于元说明而非对患者的建议。
///
/// 判定口径（与验收一致）：全仓 UI 文案 grep 下列短语 0 命中。
/// 命中判定只作为测试守卫（`test/support/advisory_copy_guard.dart`）存在，
/// 不进入 lib 运行时：摘要对患者/医生原文只做原样搬运，不能拦截或改写。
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

/// 必须挂 [DisclaimerFooter] 的页面清单（唯一事实源，U4=B 收口为 6 页）。
///
/// 条目为页面文件名，在 `lib/` 下按文件名唯一对应一个文件；新增或移除必挂页
/// 只改这里，`test/boundary_copy_test.dart` 直接引用本清单并逐页断言页脚挂载。
/// 除 V13-01 定义的 5 个解读类页面外，含就诊摘要页 `VisitSummaryPage`
/// （`features/analysis/clinical_pages.dart`）。时间轴页与量表页是否纳入
/// 尚待产品/法务另议，当前不在此清单内。
const List<String> kInterpretationPages = <String>[
  'activity_detail_page.dart',
  'drug_review_page.dart',
  'flare_page.dart',
  'ai_rules_page.dart',
  'food_stool_page.dart',
  'clinical_pages.dart'
];

/// 提示语句式：出现症状变化时引导「复诊时向医生出示」，不给项目与时间。
const String kShowToDoctorPhrase = '复诊时向医生出示';
