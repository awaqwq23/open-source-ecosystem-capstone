import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

/// 全局 Markdown 渲染入口，统一 AI 对话与信息源阅读页的排版。
class AppMarkdown extends StatelessWidget {
  const AppMarkdown({
    required this.data,
    this.selectable = true,
    this.onTapLink,
    this.styleSheet,
    super.key,
  });

  final String data;
  final bool selectable;
  final MarkdownTapLinkCallback? onTapLink;
  final MarkdownStyleSheet? styleSheet;

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: data,
      selectable: selectable,
      onTapLink: onTapLink,
      styleSheet: styleSheet ?? appMarkdownStyleSheet(context),
    );
  }
}

/// 信息文章正文的阅读排版：更松的行高、克制的引用块与代码块。
MarkdownStyleSheet appReadingMarkdownStyleSheet(BuildContext context) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  return appMarkdownStyleSheet(context).copyWith(
    p: theme.textTheme.bodyLarge?.copyWith(fontSize: 16.5, height: 1.75),
    blockquote: theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14.5,
      height: 1.7,
      color: colors.onSurfaceVariant,
    ),
    blockquotePadding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    blockquoteDecoration: BoxDecoration(
      color: colors.surfaceContainerLow,
      border: Border(
        left: BorderSide(
          color: colors.primary.withValues(alpha: 0.4),
          width: 3,
        ),
      ),
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
    ),
    h2: theme.textTheme.titleLarge?.copyWith(
      fontSize: 19,
      fontWeight: FontWeight.w700,
    ),
    h3: theme.textTheme.titleMedium?.copyWith(
      fontSize: 17,
      fontWeight: FontWeight.w600,
    ),
    codeblockDecoration: BoxDecoration(
      color: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
    ),
  );
}

MarkdownStyleSheet appMarkdownStyleSheet(BuildContext context) {
  final theme = Theme.of(context);
  return MarkdownStyleSheet(
    p: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
    a: theme.textTheme.bodyLarge?.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.primary,
    ),
    h1: theme.textTheme.headlineSmall,
    h2: theme.textTheme.titleLarge,
    h3: theme.textTheme.titleMedium,
    code: theme.textTheme.bodyMedium?.copyWith(
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      fontFamily: 'monospace',
    ),
    codeblockDecoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    blockquoteDecoration: BoxDecoration(
      color: theme.colorScheme.surfaceContainerLow,
      border: Border.all(color: theme.colorScheme.outlineVariant),
    ),
    listBullet: theme.textTheme.bodyLarge,
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
    ),
  );
}
