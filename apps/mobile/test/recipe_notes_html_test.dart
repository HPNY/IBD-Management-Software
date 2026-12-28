// M-27.6 备注富文本白名单渲染的测试（需求 5.6 字段规则 + 验收第 2 条）。
//
// 重点：备注是外部内容，`script` / `style` 必须连同内容一起丢弃，
// 事件属性不得进入渲染结果——结构上不可能执行脚本。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ibd_mobile/features/recipe/recipe_notes_html.dart';

String _plain(String html) {
  final spans = renderRecipeNotesHtml(
    html,
    baseStyle: const TextStyle(fontSize: 14),
  );
  return spans.map((span) => (span as TextSpan).text ?? '').join();
}

void main() {
  group('白名单', () {
    test('script 连同内容整段丢弃，不把脚本源码当正文', () {
      final text = _plain(
        '<p>正常内容</p><script>alert("xss")</script><p>后面</p>',
      );
      expect(text, contains('正常内容'));
      expect(text, contains('后面'));
      expect(text, isNot(contains('alert')));
      expect(text, isNot(contains('script')));
    });

    test('style 连同内容整段丢弃', () {
      final text = _plain(
        '<style>body{color:red}</style>正文',
      );
      expect(text, contains('正文'));
      expect(text, isNot(contains('color:red')));
    });

    test('iframe 与事件属性都不进结果', () {
      final text = _plain(
        '<p onclick="steal()">点击</p><iframe src="evil"></iframe>',
      );
      expect(text, contains('点击'));
      expect(text, isNot(contains('onclick')));
      expect(text, isNot(contains('steal')));
      expect(text, isNot(contains('iframe')));
    });

    test('未知标签丢弃但保留其文字', () {
      final text = _plain('<div>盒子</div><span>行内</span>');
      expect(text, contains('盒子'));
      expect(text, contains('行内'));
      expect(text, isNot(contains('<')));
    });
  });

  group('排版', () {
    test('p / br / li 转成换行，列表项带项目符号', () {
      final text = _plain(
        '<p>第一段</p><p>第二段</p><ul><li>甲</li><li>乙</li></ul>',
      );
      expect(text, contains('第一段'));
      expect(text, contains('第二段'));
      expect(text, contains('• 甲'));
      expect(text, contains('• 乙'));
    });

    test('连续换行被合并，不会留大片空白', () {
      final text = _plain('<p>甲</p><br><br><br><p>乙</p>');
      expect(text.contains('\n\n\n'), isFalse);
    });

    test('首尾空行被去掉', () {
      final text = _plain('<p></p><p>正文</p><p></p>');
      expect(text.trim(), '正文');
      expect(text.startsWith('\n'), isFalse);
    });

    test('粗体与斜体落到 TextSpan 样式上', () {
      final spans = renderRecipeNotesHtml(
        '<p>普通<b>加粗</b><i>斜体</i></p>',
        baseStyle: const TextStyle(fontSize: 14),
      );
      final runs = spans.cast<TextSpan>();
      final bold = runs.where(
        (run) => run.style?.fontWeight == FontWeight.w700,
      );
      final italic = runs.where(
        (run) => run.style?.fontStyle == FontStyle.italic,
      );
      expect(bold.map((run) => run.text).join(), contains('加粗'));
      expect(italic.map((run) => run.text).join(), contains('斜体'));
    });
  });

  group('实体与边界', () {
    test('常见 HTML 实体被解码', () {
      expect(_plain('A &amp; B &lt;x&gt; &quot;q&quot;'), 'A & B <x> "q"');
      expect(_plain('&#65;&#x42;'), 'AB');
    });

    test('未识别实体保持原样，不抛异常', () {
      expect(_plain('&unknown;'), '&unknown;');
    });

    test('纯文本原样返回', () {
      expect(_plain('Chew well to aid digestion.'),
          'Chew well to aid digestion.');
    });

    test('空串与只有标签时返回空列表', () {
      expect(renderRecipeNotesHtml('', baseStyle: const TextStyle()), isEmpty);
      expect(
        renderRecipeNotesHtml('<p></p>', baseStyle: const TextStyle()),
        isEmpty,
      );
    });

    test('未闭合标签不崩，已收集的文字保留', () {
      expect(_plain('<b>未闭合'), '未闭合');
      expect(_plain('孤立 < 符号'), '孤立 < 符号');
    });
  });

  group('hasRecipeNotesHtml', () {
    test('有标签为 true，纯文本为 false', () {
      expect(hasRecipeNotesHtml('<p>x</p>'), isTrue);
      expect(hasRecipeNotesHtml('Chew well.'), isFalse);
      expect(hasRecipeNotesHtml('2 < 3'), isFalse);
    });
  });

  // 备注是外部内容（291 道有备注），解析器必须对畸形输入鲁棒：
  // 不能崩、不能死循环、不能把脚本内容漏出来。
  group('对抗性输入', () {
    test('深层嵌套标签：不崩且样式深度正确回落', () {
      final nested = '${'<b>' * 200}深${'</b>' * 200}';
      expect(_plain(nested), '深');
    });

    test('未闭合的 script：其余内容整段丢弃，不泄漏脚本源码', () {
      final text = _plain('正文<script>evil_code_here');
      expect(text, isNot(contains('evil_code_here')));
    });

    test('script 嵌在 b 里也要整段丢弃', () {
      final text = _plain('<b>前<script>bad()</script>后</b>');
      expect(text, contains('前'));
      expect(text, contains('后'));
      expect(text, isNot(contains('bad()')));
    });

    test('自闭合与孤立尖括号不崩', () {
      expect(_plain('a<br/>b'), contains('a'));
      expect(_plain('a< b'), contains('a'));
      expect(_plain('<<<>>>'), isNotNull);
    });

    test('畸形实体保持原样，不抛异常', () {
      expect(_plain('&#xZZ;&amp;&#;'), contains('&'));
      expect(_plain('&#;'), contains('&#;'));
    });

    test('超长文本（10 万字符）可完成，不超时', () {
      final long = '字' * 100000;
      final spans = renderRecipeNotesHtml(
        '<p>$long</p>',
        baseStyle: const TextStyle(),
      );
      expect(spans, isNotEmpty);
      expect((spans.first as TextSpan).text, long);
    });

    test('注释与 DOCTYPE 被忽略，其中文字不进入正文', () {
      final text = _plain('前<!-- 注释内容 -->后');
      expect(text, contains('前'));
      expect(text, contains('后'));
      expect(text, isNot(contains('注释内容')));
    });

    test('stripRecipeNotesHtml 对畸形输入同样安全', () {
      expect(stripRecipeNotesHtml('<script>x</script>正文'), '正文');
      expect(stripRecipeNotesHtml(''), '');
      expect(stripRecipeNotesHtml('<p>a<br>b</p>'), contains('a'));
    });
  });
}
