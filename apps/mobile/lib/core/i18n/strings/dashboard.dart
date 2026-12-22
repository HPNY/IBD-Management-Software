// P1-6：首页 / 仪表盘文案（中英各一份）。

// 与 SettingsStrings 同构：按域拆文件，由 AppLocale 合并成一张表。
class DashboardStrings {
  const DashboardStrings._();

  static const Map<String, Map<String, String>> map = <String, Map<String, String>>{
    'zh': <String, String>{
      'dashboard.simpleLabSection': '检验',
      'dashboard.simpleLabEntry': '录入检验',
      'dashboard.simpleLabRecords': '检验记录',
      'dashboard.simpleLabCount': '{n} 份本机报告',
    },
    'en': <String, String>{
      'dashboard.simpleLabSection': 'Lab',
      'dashboard.simpleLabEntry': 'Enter lab results',
      'dashboard.simpleLabRecords': 'Lab records',
      'dashboard.simpleLabCount': '{n} on-device reports',
    },
  };
}