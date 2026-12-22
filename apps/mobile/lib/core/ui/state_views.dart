import 'package:flutter/material.dart';

import 'theme.dart';

/// U14：统一的加载 / 错误 / 空态。
///
/// 背景：真机回归发现「药物评价」「同城病友」「年度报告」在异步失败或卡住时
/// 整页渲染为纯空白（无 loading、无文案、无重试），用户无法判断是没数据、
/// 在加载、还是坏了。这三个组件保证任何分支都有可见反馈。
///
/// 约定：
/// - 加载态必须有文字说明在加载什么（不用裸转圈）。
/// - 错误态必须给「重试」，并保留可复制的原始信息（便于排查）。
/// - 空态必须给下一步动作，不能只有一句"暂无"。

class IbdLoadingView extends StatelessWidget {
  const IbdLoadingView({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          if (label != null) ...[
            const SizedBox(height: 14),
            Text(
              label!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: context.ibd.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class IbdErrorView extends StatelessWidget {
  const IbdErrorView({
    super.key,
    required this.message,
    this.title = '加载失败',
    this.onRetry,
    this.detail,
  });

  final String title;
  final String message;

  /// 原始异常文本，折叠显示，便于反馈问题时复制。
  final String? detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: context.ibd.danger),
            const SizedBox(height: 14),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: context.ibd.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: context.ibd.textSecondary,
              ),
            ),
            if (detail != null && detail!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.ibd.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.ibd.divider),
                ),
                child: Text(
                  detail!,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: context.ibd.textSecondary,
                  ),
                ),
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: 180,
                child: FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('重试'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class IbdEmptyView extends StatelessWidget {
  const IbdEmptyView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: context.ibd.brandSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, color: context.ibd.brandInk, size: 28),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: context.ibd.textPrimary,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: context.ibd.textSecondary,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: 200,
                child: FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 列表内空态（U6）：用于「某个区块还没有记录」，
/// 而不是整页空。
///
/// 与 [IbdEmptyView] 的区别：不居中占满整页（在 `ListView` 里会因高度无界报错），
/// 而是一条矮卡片，横向排列图标 + 文案 + 可选动作。
/// 空态必须给出下一步，不能只写「暂无」。
class IbdEmptyInline extends StatelessWidget {
  const IbdEmptyInline({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: context.ibd.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.ibd.divider),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: context.ibd.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: context.ibd.textSecondary,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// 错误文案的最大长度：超出截断，避免一条 SQLCipher 异常撑破整屏。
const int kMaxErrorMessageLength = 120;

/// P1-5：把任意异常转成一句可读的中文提示。
///
/// 这是全 App 唯一的错误文案入口：8 个页面只调用它，不内联 $e。
/// 直接插值 $e 会在界面上出现 `Exception: DatabaseException(...)` 这类原文，
/// 用户看不懂，反馈时也复制不走有用信息。P1-6 做多语言时只改这一个函数体。
String ibdErrorMessage(Object error) {
  // 0. String 直接当文案用，其它对象走 toString，先去掉首尾空白。
  var text = error is String ? error.trim() : error.toString().trim();
  // 1. 剥掉 Dart 包装类的固定前缀：Exception: / Error:。
  text = text.replaceFirst(RegExp(r'^(?:Exception|Error):\s*'), '');
  // 2. 剥掉 sqflite DatabaseException(...) 的外壳，只留下里面那条异常。
  const String dbPrefix = 'DatabaseException(';
  final bool wrapped = text.startsWith(dbPrefix) && text.endsWith(')');
  if (wrapped) {
    text = text.substring(dbPrefix.length, text.length - 1).trim();
    // 3. DatabaseException 的第二个参数通常是 null / {}，没有信息量。
    for (final String tail in const <String>['null', '{}']) {
      final String suffix = ', $tail';
      if (text.endsWith(suffix)) {
        text = text.substring(0, text.length - suffix.length).trimRight();
        break;
      }
    }
  }
  // 4. 折行和连续空白压成单个空格：错误条渲染成单行横幅，不能被撑高。
  text = text.replaceAll(RegExp(r'\s+'), ' ');
  // 5. 去掉句尾残留标点，中文全角也要处理。
  const String trailingPunctuation = '，、,;；。.!?！？';
  while (text.isNotEmpty &&
      trailingPunctuation.contains(text[text.length - 1])) {
    text = text.substring(0, text.length - 1);
  }
  text = text.trimRight();
  // 6. 兜底：空文案（自定义异常 toString 返回空串）也要给一句可读提示。
  if (text.isEmpty) {
    text = '未知错误';
  }
  // 7. 超长截断：一条 SQLCipher 异常原文能有几千字符。
  if (text.length > kMaxErrorMessageLength) {
    final String head = text.substring(0, kMaxErrorMessageLength);
    text = '$head…';
  }
  return text;
}

/// P1-5：列表 / 卡片内的行内错误条。
///
/// 与 [IbdErrorView] 的分工：
/// - [IbdErrorView]：整页依赖一次加载，失败即无内容，替换整个 body。
/// - [IbdInlineError]：页面仍有可用内容，只是某一块读取失败，放在内容顶部。
///
/// 两者都不与空态同时出现：渲染空态前必须先判 `_error == null`。
class IbdInlineError extends StatelessWidget {
  const IbdInlineError({
    super.key,
    required this.message,
    this.onRetry,
    this.detail,
    this.retryLabel = '重试',
  });

  final String message;

  /// 重试回调；为 null 时不显示重试按钮。
  final VoidCallback? onRetry;

  /// 原始异常文本，作为 tooltip 暴露，便于复制反馈。
  final String? detail;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: context.ibd.dangerSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.ibd.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded,
                size: 18, color: context.ibd.danger),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: detail ?? message,
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: context.ibd.danger,
                ),
              ),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 4),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                minimumSize: const Size(56, 40),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                foregroundColor: context.ibd.danger,
              ),
              child: Text(retryLabel),
            ),
          ],
        ],
      ),
    );
  }
}
