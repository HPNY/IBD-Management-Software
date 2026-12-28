import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'strings/dashboard.dart';
import 'strings/settings.dart';

/// R14-17：轻量 i18n（PRD 4.4 / 剩余功能清单 R14-17）。
///
/// 范围口径（P1-6 已扩到设置页）：
/// - 壳层：底部导航、主入口 AppBar 标题、通用按钮与空态短语（_shellStrings）；
/// - 设置页：整页文案（SettingsStrings.map，102 个 key）；
/// - 业务页（记录、检验、量表…）仍是中文，后续按域拆文件追加。
/// 仍然不引入 build_runner / code generation：key 规模（40 → 142）远低于
/// Map 的可维护阈值；超过 300 个 key 或开始全量翻译时再迁 arb。
///
/// 三种取值：`zh` / `en` / `system`（跟随系统）。`system` 时 [locale] 返回
/// `null`，交给 `MaterialApp` 按平台区域解析；[effectiveLanguageCode] 用于
/// 文案查表，平台不是英文时回落中文。
class AppLocale extends ChangeNotifier {
  static const String kPrefKey = 'ibd_locale';

  /// 跟随系统（不是具体语言代码，只作为持久化取值）。
  static const String kSystem = 'system';

  /// 支持的语言代码，顺序即 [MaterialApp.supportedLocales] 的顺序。
  static const List<String> kSupported = <String>['zh', 'en'];

  String _code = 'zh';

  /// 当前取值：`zh` / `en` / `system`。
  String get code => _code;

  bool get followsSystem => _code == kSystem;

  /// `null` 表示跟随系统（`MaterialApp.locale` 传 null 即按平台解析）。
  Locale? get locale => followsSystem ? null : Locale(_code);

  /// 实际生效的语言代码；`system` 时读平台区域，非英文一律回落 `zh`。
  String get effectiveLanguageCode {
    if (!followsSystem) return _code;
    final platform = WidgetsBinding.instance.platformDispatcher.locale;
    return platform.languageCode == 'en' ? 'en' : 'zh';
  }

  bool get isZh => effectiveLanguageCode == 'zh';

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    _code = normalize(sp.getString(kPrefKey) ?? 'zh');
    notifyListeners();
  }

  Future<void> setLocale(String code) async {
    _code = normalize(code);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(kPrefKey, _code);
    notifyListeners();
  }

  /// 只接受 `zh` / `en` / `system`；其它值（含空串、脏数据）回落 `zh`。
  static String normalize(String code) {
    if (code == kSystem) return kSystem;
    return kSupported.contains(code) ? code : 'zh';
  }

  /// 查表；缺 key 时先回落中文，再回落 key 本身（便于发现漏配）。
  String t(String key) =>
      _merged[effectiveLanguageCode]?[key] ?? _merged['zh']![key] ?? key;

  /// 无 Provider 场景（测试 / 预览 / 纯函数）下的中文回落。
  static String zh(String key) => _merged['zh']![key] ?? key;

  /// 壳层文案（底部导航 / AppBar / 通用按钮 / 空态）。
  static const Map<String, Map<String, String>> _shellStrings = {
    'zh': {
      // 壳层：应用名与底部导航
      'appTitle': 'IBDers',
      'tabHome': '首页',
      'tabCheckin': '打卡',
      'tabInjection': '注射',
      'tabAnalysis': '分析',
      'tabMe': '我的',
      // 主入口 AppBar
      'analysisTitle': '分析与病程',
      'meTitle': '我的',
      'privacyBackup': '隐私与备份',
      // 通用按钮
      'save': '保存',
      'cancel': '取消',
      'delete': '删除',
      'retry': '重试',
      'add': '添加',
      'confirm': '确认',
      'close': '关闭',
      'done': '完成',
      // 空态与加载
      'empty': '暂无数据',
      'loading': '加载中',
      'noRecords': '暂无记录',
      // 设置：语言
      'language': '语言 / Language',
      'languageSystem': '跟随系统',
      'languageZh': '中文',
      'languageEn': 'English',
      // 设置：可用性
      'accessibility': '可用性（大字/简洁）',
      'largeFont': '大字体模式',
      // P1-1 裁定 4：与系统字号相乘后最大 2 倍，这里写明上限避免误解。
      'largeFontDesc': '文字放大 1.25×，叠加系统字号后最大 2 倍',
      'simpleMode': '简洁模式',
      // B1/P0-1：文案必须准确描述新隐藏范围——检验是核心闭环，不藏。
      // S6-9（已确认维持现状）：简洁模式还隐藏次要记录入口，文案仅保留「检验」记录，避免被理解为全部记录。
      'simpleModeDesc': '隐藏快捷入口、次要卡片与次要记录入口；保留今日待办、疾病活动度、检验录入与检验记录',
      'simpleModeNote': '隐藏快捷入口、次要卡片与次要记录入口；仅检验录入与检验记录保留',
      // 首页
      'greetingMorning': '早上好',
      'greetingAfternoon': '下午好',
      'greetingEvening': '晚上好',
      'todayCard': '今日管理',
      'simpleModeOnNote': '简洁模式已开启 · 保留今日待办、疾病活动度、检验录入与检验记录，可在「我的 → 可用性」关闭',
      // 分析页分组标题
      'secTrend': '趋势与时间线',
      'secRecords': '记录与明细',
      'secVisits': '就诊与报告',
      'secAnalysis': '分析与参考',
    },
    'en': {
      'appTitle': 'IBDers',
      'tabHome': 'Home',
      'tabCheckin': 'Check-in',
      'tabInjection': 'Shots',
      'tabAnalysis': 'Trends',
      'tabMe': 'Me',
      'analysisTitle': 'Analysis & history',
      'meTitle': 'Me',
      'privacyBackup': 'Privacy & backup',
      'save': 'Save',
      'cancel': 'Cancel',
      'delete': 'Delete',
      'retry': 'Retry',
      'add': 'Add',
      'confirm': 'Confirm',
      'close': 'Close',
      'done': 'Done',
      'empty': 'No data yet',
      'loading': 'Loading…',
      'noRecords': 'No records yet',
      'language': 'Language / 语言',
      'languageSystem': 'System default',
      'languageZh': '中文',
      'languageEn': 'English',
      'accessibility': 'Accessibility',
      'largeFont': 'Large text',
      'largeFontDesc': 'Text scaled 1.25×, up to 2× with system size',
      'simpleMode': 'Simple mode',
      'simpleModeDesc':
          'Hides shortcut entries, secondary cards and secondary record entries; today\'s tasks, disease activity, and lab entry and lab records stay available',
      'simpleModeNote':
          'Hides shortcut entries, secondary cards and secondary record entries; only lab entry and lab records stay available',
      'greetingMorning': 'Good morning',
      'greetingAfternoon': 'Good afternoon',
      'greetingEvening': 'Good evening',
      'todayCard': 'Today',
      'simpleModeOnNote':
          'Simple mode is on: today\'s tasks, disease activity, lab entry and lab records stay available. Turn it off in Me → Accessibility.',
      'secTrend': 'Trends & timeline',
      'secRecords': 'Records & details',
      'secVisits': 'Visits & reports',
      'secAnalysis': 'Analysis & reference',
    },
  };

  /// 全量文案表：壳层 + 各领域文件。
  ///
  /// 新增领域只在这里追加一行，t() / zh() 不需要改。
  static final Map<String, Map<String, String>> _merged =
      <String, Map<String, String>>{
    'zh': <String, String>{
      ..._shellStrings['zh']!,
      ...SettingsStrings.map['zh']!,
      ...DashboardStrings.map['zh']!,
    },
    'en': <String, String>{
      ..._shellStrings['en']!,
      ...SettingsStrings.map['en']!,
      ...DashboardStrings.map['en']!,
    },
  };
}
