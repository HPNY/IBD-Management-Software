import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/ui/copy_policy.dart';

import 'support/advisory_copy_guard.dart';

/// V13-01 + V13-40 验收：解读页回指 §1.5、越界措辞清零（源码级守卫，防回归）。
void main() {
  const interpretPages = [
    'lib/features/home/activity_detail_page.dart',
    'lib/features/analysis/drug_review_page.dart',
    'lib/features/analysis/flare_page.dart',
    'lib/features/analysis/food_stool_page.dart',
    'lib/features/analysis/ai_rules_page.dart',
  ];

  test('5 个解读页均挂 DisclaimerFooter（含 §1.5 边界回指）', () {
    for (final p in interpretPages) {
      final f = File(p);
      expect(f.existsSync(), isTrue, reason: '缺少解读页 $p');
      final src = f.readAsStringSync();
      expect(src, contains('DisclaimerFooter'), reason: '$p 未挂边界声明');
    }
    final d = File('lib/core/ui/disclaimer.dart').readAsStringSync();
    expect(d, contains(kBoundaryMarker), reason: '边界声明缺三边界表述');
    expect(d, contains('§1.5'), reason: '边界声明未回指 §1.5');
  });

  test('全仓 UI 文案无建议性医疗措辞（禁词表单测 0 命中）', () {
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // 禁词表自身逐条列出短语，跳过。
      if (entity.path.endsWith('copy_policy.dart')) continue;
      final src = entity.readAsStringSync();
      for (final phrase in kAdvisoryPhrases) {
        if (src.contains(phrase)) hits.add('${entity.path}: $phrase');
      }
    }
    expect(hits, isEmpty, reason: hits.join('; '));
  });

  test('发作预警提示语为「复诊时向医生出示」句式，不写建议', () {
    final svc = File('lib/core/flare/flare_service.dart').readAsStringSync();
    expect(svc, contains(kShowToDoctorPhrase));
    expect(advisoryHitsIn(svc), isEmpty);
    final page =
        File('lib/features/analysis/flare_page.dart').readAsStringSync();
    expect(page, contains('可以怎么做'), reason: '预警页建议区标题未去建议化');
    expect(page, isNot(contains("'建议',")));
  });

  test('改写过的提示语页面不含建议性措辞', () {
    const pages = [
      'lib/core/ai/ai_rules.dart',
      'lib/features/symptom/symptom_page.dart',
      'lib/features/analysis/clinical_pages.dart',
      'lib/features/analysis/drug_review_page.dart',
      'lib/features/analysis/my_doctors_page.dart',
      'lib/features/parse/processed_pdf_page.dart',
      'lib/core/medication/medication_change.dart',
      'lib/features/medication/medication_history_section.dart',
      'lib/features/rules/warning_rules_page.dart',
      'lib/features/todo/todo_page.dart',
    ];
    for (final p in pages) {
      expect(advisoryHitsIn(File(p).readAsStringSync()), isEmpty, reason: p);
    }
  });

  group('advisoryHitsIn 护栏自检（测试辅助，不在 lib 运行时）', () {
    test('16 个禁词逐一命中，返回顺序与禁词表一致', () {
      expect(kAdvisoryPhrases, hasLength(16));
      for (final phrase in kAdvisoryPhrases) {
        expect(advisoryHitsIn('前缀 $phrase 后缀'), [phrase], reason: phrase);
      }
      expect(advisoryHitsIn('建议复查并建议停药'), ['建议复查', '建议停药']);
    });

    test('合规文案与含裸词「建议」的免责声明 0 命中', () {
      expect(advisoryHitsIn(kBoundaryMarker), isEmpty);
      expect(
        advisoryHitsIn('本页内容为自我管理记录与统计观察，非诊断、非治疗建议；'),
        isEmpty,
      );
    });
  });
}
