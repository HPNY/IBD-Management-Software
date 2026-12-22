// U19 回归门禁：features/ 下不得再出现内联 '$e' 错误插值，一律走 ibdErrorMessage。
//
// 与 error_state_test.dart 的分工：那边测 ibdErrorMessage 的清洗规则；
// 这边静态扫描 lib/features 源码，防止新增页面又把异常原文直接拼进界面文案。
// 测试由 `flutter test` 在 apps/mobile 下运行，相对路径 lib/features 即包内源码。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 内联异常插值：'$e' / '$e。' 等，排除 '$excludedCount' 这类长变量名。
final RegExp kInlineExceptionInterpolation = RegExp(r'\$e([^A-Za-z0-9_]|$)');

void main() {
  test('features/ 下内联异常插值 0 命中（U19 门禁）', () {
    final dir = Directory('lib/features');
    expect(dir.existsSync(), isTrue, reason: '请在 apps/mobile 下运行 flutter test');
    final hits = <String>[];
    final converted = <String, int>{};
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (kInlineExceptionInterpolation.hasMatch(lines[i])) {
          hits.add('$path:${i + 1}: ${lines[i].trim()}');
        }
      }
      final count = 'ibdErrorMessage('.allMatches(lines.join('\n')).length;
      if (count > 0) converted[path] = count;
    }
    expect(
      hits,
      isEmpty,
      reason: '内联异常原文必须改为 ibdErrorMessage(e)：\n${hits.join('\n')}',
    );
    // U19 清单的 12 个文件（23 处）都已接入单点函数，且不得回退。
    const expected = <String, int>{
      'lib/features/analysis/clinical_pages.dart': 3,
      'lib/features/analysis/export_page.dart': 1,
      'lib/features/analysis/annual_report_page.dart': 2,
      'lib/features/analysis/flare_page.dart': 4,
      'lib/features/analysis/timeline_page.dart': 2,
      'lib/features/records/adverse_event_page.dart': 2,
      'lib/features/records/encounter_page.dart': 1,
      'lib/features/records/immunization_page.dart': 1,
      'lib/features/records/nutrition_page.dart': 1,
      'lib/features/records/psych_page.dart': 1,
      'lib/features/medication/medication_history_section.dart': 3,
      'lib/features/lab/lab_entry_page.dart': 2,
    };
    for (final entry in expected.entries) {
      expect(
        converted[entry.key],
        greaterThanOrEqualTo(entry.value),
        reason: '${entry.key} 应保留 ${entry.value} 处 ibdErrorMessage 调用',
      );
    }
  });
}
