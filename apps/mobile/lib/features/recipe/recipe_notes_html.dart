// M-27.6 备注富文本的白名单渲染。
//
// 需求 5.6 字段规则：白名单只保留 b / strong / i / em / ul / ol / li / br / p；
// 禁 script / style / iframe 与事件属性。备注是外部内容（291 道有备注，其中 119 道含标签），
// 所以这里**不做 HTML 渲染**，而是解析成 TextSpan——脚本结构上不可能执行。
//
// 纯 Dart，不依赖 Flutter widget 树，可单测。

import 'package:flutter/widgets.dart';

/// 允许的标签（需求 5.6 白名单）。
const Set<String> kRecipeNotesAllowedTags = <String>{
  'b',
  'strong',
  'i',
  'em',
  'ul',
  'ol',
  'li',
  'br',
  'p',
};

/// 整段丢弃内容的标签（脚本与样式）。
const Set<String> _kDropContentTags = <String>{'script', 'style'};

final RegExp _kTagPattern = RegExp(r'<[^>]*>');
final RegExp _kTagHead = RegExp(r'^<\s*(/?)\s*([a-zA-Z][a-zA-Z0-9]*)');

/// 文本里是否含 HTML 标签（用于决定走白名单渲染还是按换行分段）。
bool hasRecipeNotesHtml(String text) =>
    RegExp(r'<[a-zA-Z][^>]*>').hasMatch(text);

/// 把备注富文本解析成 [TextSpan] 列表。
//
// - 白名单外的标签一律丢弃（标签本身与事件属性都不进结果）；
// - `script` / `style` 连同其内容整段丢弃，避免把脚本源码当正文显示；
// - 块级标签（p / li / br / ul / ol 的闭合）转换成换行，连续换行合并；
// - HTML 实体解码为字符。
List<InlineSpan> renderRecipeNotesHtml(
  String raw, {
  required TextStyle baseStyle,
}) {
  final spans = <InlineSpan>[];
  final buffer = StringBuffer();
  var boldDepth = 0;
  var italicDepth = 0;
  String? dropping;

  TextStyle styleFor() => baseStyle.copyWith(
        fontWeight: boldDepth > 0 ? FontWeight.w700 : baseStyle.fontWeight,
        fontStyle: italicDepth > 0 ? FontStyle.italic : baseStyle.fontStyle,
      );

  void flush() {
    if (buffer.isEmpty) return;
    final text = _decodeEntities(buffer.toString());
    buffer.clear();
    if (text.isEmpty) return;
    spans.add(TextSpan(text: text, style: styleFor()));
  }

  void newline() {
    flush();
    if (spans.isEmpty) return;
    final last = spans.last;
    if (last is TextSpan && (last.text ?? '').endsWith('\n')) {
      return;
    }
    spans.add(const TextSpan(text: '\n'));
  }

  // 评审 S3：原先每轮 `_kTagPattern.firstMatch(raw.substring(index))` 都会复制
  // 剩余串，整体 O(n·k)。改为一次性 allMatches（惰性、不复制），游标只前进。
  final tagMatches = _kTagPattern.allMatches(raw).iterator;
  var index = 0;
  while (true) {
    if (!tagMatches.moveNext()) {
      // 尾部已无标签：处于 script/style 丢弃区间时不收集。
      if (dropping == null && index < raw.length) {
        buffer.write(raw.substring(index));
      }
      break;
    }
    final match = tagMatches.current;
    final tagStart = match.start;
    final tagEnd = match.end;
    // 标签之前的文字：丢弃区间内一律不收集，否则脚本源码会被当成正文。
    if (dropping == null && tagStart > index) {
      buffer.write(raw.substring(index, tagStart));
    }
    index = tagEnd;

    final head = _kTagHead.firstMatch(match.group(0) ?? '');
    if (head == null) continue; // 注释、DOCTYPE、孤立 `<` 等一律忽略
    final closing = head.group(1) == '/';
    final name = (head.group(2) ?? '').toLowerCase();

    if (dropping != null) {
      if (closing && name == dropping) dropping = null;
      continue;
    }
    if (!closing && _kDropContentTags.contains(name)) {
      // script / style：连同内容整段丢弃。
      dropping = name;
      continue;
    }
    if (!kRecipeNotesAllowedTags.contains(name)) continue;

    switch (name) {
      case 'b':
      case 'strong':
        // 先按**旧样式**落盘标签前的文字，再改深度；
        // 否则「普通<b>加粗</b>」会整段变成加粗。
        flush();
        boldDepth = closing
            ? (boldDepth > 0 ? boldDepth - 1 : 0)
            : boldDepth + 1;
      case 'i':
      case 'em':
        flush();
        italicDepth = closing
            ? (italicDepth > 0 ? italicDepth - 1 : 0)
            : italicDepth + 1;
      case 'br':
        newline();
      case 'p':
        newline();
      case 'ul':
      case 'ol':
        if (closing) newline();
      case 'li':
        if (closing) {
          newline();
        } else {
          newline();
          buffer.write('• ');
          flush();
        }
    }
  }
  flush();

  // 去掉首尾空行，避免备注前后留大片空白。
  while (spans.isNotEmpty &&
      spans.first is TextSpan &&
      ((spans.first as TextSpan).text ?? '').trim().isEmpty) {
    spans.removeAt(0);
  }
  while (spans.isNotEmpty &&
      spans.last is TextSpan &&
      ((spans.last as TextSpan).text ?? '').trim().isEmpty) {
    spans.removeLast();
  }
  return spans;
}

/// 把备注富文本降级为纯文本（打印与分享用）。
///
/// 白名单解析已经处理过 script/style 与实体，这里只是把 TextSpan 拼回字符串，
/// 避免打印件里出现 `<p>`、`&amp;` 这类标记。
String stripRecipeNotesHtml(String raw) {
  final spans = renderRecipeNotesHtml(raw, baseStyle: const TextStyle());
  final buffer = StringBuffer();
  for (final span in spans) {
    if (span is TextSpan) buffer.write(span.text ?? '');
  }
  return buffer.toString().trim();
}

final RegExp _kEntity =
    RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);');

/// 解码常见 HTML 实体；未识别的保持原样。
String _decodeEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(_kEntity, (match) {
    final body = match.group(1) ?? '';
    switch (body) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
      case 'nbsp':
        return ' ';
    }
    if (body.startsWith('#')) {
      final hex = body.startsWith('#x') || body.startsWith('#X');
      final value = int.tryParse(
        body.substring(hex ? 2 : 1),
        radix: hex ? 16 : 10,
      );
      if (value != null && value > 0 && value <= 0x10FFFF) {
        return String.fromCharCode(value);
      }
    }
    return match.group(0) ?? '';
  });
}
