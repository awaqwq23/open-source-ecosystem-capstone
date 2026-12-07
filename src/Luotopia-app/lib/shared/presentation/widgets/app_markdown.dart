import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

/// 全局 Markdown 渲染入口，统一 AI 对话与信息源阅读页的排版。
class AppMarkdown extends StatelessWidget {
  const AppMarkdown({
    required this.data,
    this.selectable = true,
    this.onTapLink,
    super.key,
  });

  final String data;
  final bool selectable;
  final MarkdownTapLinkCallback? onTapLink;

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: data,
      selectable: selectable,
      onTapLink: onTapLink,
      styleSheet: appMarkdownStyleSheet(context),
    );
  }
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
