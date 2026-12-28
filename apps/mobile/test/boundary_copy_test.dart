import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ibd_mobile/core/ui/copy_policy.dart';

import 'support/advisory_copy_guard.dart';

/// V13-01 + V13-40 验收：解读页回指 §1.5、越界措辞清零（源码级守卫，防回归）。
void main() {
  // U4=B：必挂页面清单只认 copy_policy.dart 的 kInterpretationPages，测试不另存副本。
  String baseName(File f) => f.uri.pathSegments.last;
  String normalize(File f) => f.path.replaceAll('\\', '/');

  final libDartFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList(growable: false);

  test('kInterpretationPages 清单恰为 6 页且含就诊摘要页', () {
    expect(kInterpretationPages, hasLength(6));
    expect(kInterpretationPages.toSet(), hasLength(kInterpretationPages.length),
        reason: '清单不应有重复文件名');
    expect(kInterpretationPages, contains('clinical_pages.dart'));
  });

  test('kInterpretationPages 所列 6 页均挂 DisclaimerFooter（含就诊摘要页）', () {
    for (final name in kInterpretationPages) {
      final matches = libDartFiles
          .where((f) => baseName(f) == name)
          .toList(growable: false);
      expect(matches, hasLength(1),
          reason: 'kInterpretationPages 条目 $name 应在 lib 下唯一对应一个文件');
      final f = matches.single;
      final src = f.readAsStringSync();
      expect(src, contains('DisclaimerFooter'), reason: '${f.path} 未挂边界声明');
    }
    final d = File('lib/core/ui/disclaimer.dart').readAsStringSync();
    expect(d, contains(kBoundaryMarker), reason: '边界声明缺三边界表述');
    expect(d, contains('§1.5'), reason: '边界声明未回指 §1.5');
  });

  test('实际挂载 DisclaimerFooter 的文件与 kInterpretationPages 清单一致', () {
    final mounted = <String>{};
    for (final f in libDartFiles) {
      // disclaimer.dart 是 DisclaimerFooter 的定义处，不是页面挂载。
      if (normalize(f).endsWith('lib/core/ui/disclaimer.dart')) continue;
      if (f.readAsStringSync().contains('DisclaimerFooter(')) {
        mounted.add(baseName(f));
      }
    }
    expect(mounted, equals(kInterpretationPages.toSet()),
        reason: '挂载页脚的文件集合应与 kInterpretationPages 单一事实源一致；'
            '清单外新增挂载点须先由产品/法务确认并更新清单');
  });

  test('全仓 UI 文案无建议性医疗措辞（禁词表单测 0 命中）', () {
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      // 禁词表自身逐条列出短语，跳过。
      if (entity.path.endsWith('copy_policy.dart')) continue;
      final src = entity.readAsStringSync();
      for (final phrase in advisoryHitsIn(src)) {
        hits.add('${entity.path}: $phrase');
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
