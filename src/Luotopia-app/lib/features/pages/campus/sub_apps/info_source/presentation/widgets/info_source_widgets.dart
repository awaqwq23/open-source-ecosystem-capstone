import 'package:flutter/material.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

IconData infoPlatformIcon(String platform) {
  return switch (platform) {
    'wechat_mp' => Icons.chat_bubble_outline,
    'rss' => Icons.rss_feed,
    'weibo' => Icons.public,
    'xiaohongshu' => Icons.book_outlined,
    'whu_news' => Icons.newspaper,
    _ => Icons.language_outlined,
  };
}

String formatInfoDate(DateTime? value, {bool withTime = true}) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final date = '${local.year}-${two(local.month)}-${two(local.day)}';
  if (!withTime) return date;
  return '$date ${two(local.hour)}:${two(local.minute)}';
}

class InfoPlatformBadge extends StatelessWidget {
  const InfoPlatformBadge({
    required this.platform,
    required this.label,
    super.key,
  });

  final String platform;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(infoPlatformIcon(platform), size: 13, color: colors.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class InfoStateCard extends StatelessWidget {
  const InfoStateCard({
    required this.icon,
    required this.title,
    this.message,
    this.actionText,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionText;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ui.Card(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(icon, size: 44, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (message != null && message!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
          if (onAction != null && actionText != null) ...[
            const SizedBox(height: 16),
            ui.PrimaryButton(onPressed: onAction, child: Text(actionText!)),
          ],
        ],
      ),
    );
  }
}

class InfoInlineError extends StatelessWidget {
  const InfoInlineError({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ui.Card(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: colors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ),
          ui.OutlineButton(
            onPressed: onRetry,
            density: ui.ButtonDensity.compact,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}
