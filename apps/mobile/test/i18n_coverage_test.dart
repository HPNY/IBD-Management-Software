import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibd_mobile/core/i18n/app_locale.dart';
import 'package:ibd_mobile/core/i18n/strings/dashboard.dart';
import 'package:ibd_mobile/core/i18n/strings/settings.dart';

/// P1-6 覆盖率护栏。
///
/// 1) 中英 key 集合必须逐条对齐（缺一条都会在英文界面漏成中文）；
/// 2) 设置页里出现的每个 t('...') 都必须在合并表里查得到（防拼写漂移）；
/// 3) 设置页的硬编码中文行数有上限（防回潮）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const String settingsPagePath = 'lib/features/settings/settings_page.dart';

  group('i18n 文案表', () {
    test('SettingsStrings：zh 与 en 的 key 集合完全一致', () {
      final zh = SettingsStrings.map['zh']!.keys.toList();
      final en = SettingsStrings.map['en']!.keys.toList();
      expect(zh.length, en.length);
      expect(en.toSet().difference(zh.toSet()), isEmpty);
      expect(zh.toSet().difference(en.toSet()), isEmpty);
      expect(zh.toSet().length, zh.length, reason: 'zh 内部不能有重复 key');
    });

    test('DashboardStrings：zh 与 en 的 key 集合完全一致', () {
      final zh = DashboardStrings.map['zh']!.keys.toList();
      final en = DashboardStrings.map['en']!.keys.toList();
      expect(zh.length, en.length);
      expect(en.toSet().difference(zh.toSet()), isEmpty);
      expect(zh.toSet().difference(en.toSet()), isEmpty);
    });

    test('所有 domain key 都能被 AppLocale 查到（zh 与 en 都命中）', () async {
      final all = <String>{
        ...SettingsStrings.map['zh']!.keys,
        ...DashboardStrings.map['zh']!.keys,
      };
      final loc = AppLocale();
      await loc.load();
      await loc.setLocale('zh');
      for (final key in all) {
        expect(AppLocale.zh(key), isNot(key), reason: 'zh 缺 key: $key');
      }
      await loc.setLocale('en');
      for (final key in all) {
        expect(loc.t(key), isNot(key), reason: 'en 缺 key: $key');
      }
    });
  });

  group('设置页硬编码', () {
    test('设置页里每个 t() 调用的 key 都在合并表中', () {
      final src = File(settingsPagePath).readAsStringSync();
      final re = RegExp(
          r"(?:settingsTextF?|_t|t)\(\s*(?:context,\s*)?'([A-Za-z0-9_.]+)'");
      final keys = re.allMatches(src).map((m) => m.group(1)!).toSet();
      expect(keys.length, greaterThan(50), reason: '正则没匹配到 t() 调用，测试本身失效');
      for (final key in keys) {
        expect(AppLocale.zh(key), isNot(key), reason: '设置页引用了不存在的 key: $key');
      }
    });

    test('设置页非注释 CJK 行数 ≤ 15（P1-6 验收线）', () {
      final src = File(settingsPagePath).readAsStringSync();
      final cjk = RegExp(r'[\u4e00-\u9fa5]');
      final offenders = <String>[];
      final lines = src.split(RegExp(r'\r?\n'));
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!cjk.hasMatch(line)) continue;
        if (line.trimLeft().startsWith('//')) continue;
        offenders.add('${i + 1}: ${line.trim()}');
      }
      expect(offenders.length, lessThanOrEqualTo(15), reason: offenders.join('\n'));
    });
  });
}