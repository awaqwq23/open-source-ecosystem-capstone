import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_icons.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

final CacheManager infoImageCacheManager = CacheManager(
  Config(
    'luotopia-info-images',
    stalePeriod: const Duration(days: 14),
    maxNrOfCacheObjects: 300,
  ),
);

/// 信息页统一的磁盘 + 内存图片缓存。
class InfoNetworkImage extends StatelessWidget {
  const InfoNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.memCacheWidth = 480,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final int memCacheWidth;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: Theme.of(
        context,
      ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
    );
    final image = CachedNetworkImage(
      imageUrl: url,
      cacheKey: url,
      cacheManager: infoImageCacheManager,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 150),
      httpHeaders: const {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
      },
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
    final radius = borderRadius;
    return radius == null
        ? image
        : ClipRRect(borderRadius: radius, child: image);
  }
}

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

String infoPlatformShortLabel(String platform) {
  return switch (platform) {
    'wechat_mp' => '公众号',
    'whu_news' => 'web',
    'xiaohongshu' => '小红书',
    'rss' => 'RSS',
    'weibo' => '微博',
    _ => platform,
  };
}

class InfoPlatformTab {
  const InfoPlatformTab({required this.platform, required this.label});

  final String platform;
  final String label;
}

const _fixedPlatformTabs = [
  InfoPlatformTab(platform: '', label: '全部'),
  InfoPlatformTab(platform: 'whu_news', label: 'web'),
  InfoPlatformTab(platform: 'xiaohongshu', label: '小红书'),
  InfoPlatformTab(platform: 'wechat_mp', label: '公众号'),
];

const _extraPlatformOrder = ['rss', 'weibo'];

List<InfoPlatformTab> buildInfoPlatformTabs(Iterable<String> platforms) {
  final present = platforms.toSet();
  final tabs = <InfoPlatformTab>[
    for (final tab in _fixedPlatformTabs)
      if (tab.platform.isEmpty || present.contains(tab.platform)) tab,
  ];
  for (final platform in _extraPlatformOrder) {
    if (!present.contains(platform)) continue;
    if (tabs.any((tab) => tab.platform == platform)) continue;
    tabs.add(
      InfoPlatformTab(
        platform: platform,
        label: infoPlatformShortLabel(platform),
      ),
    );
  }
  return tabs;
}

String formatInfoDate(DateTime? value, {bool withTime = true}) {
  if (value == null) return '';
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');
  final date = '${local.year}-${two(local.month)}-${two(local.day)}';
  if (!withTime) return date;
  return '$date ${two(local.hour)}:${two(local.minute)}';
}

String formatInfoRelativeTime(DateTime? value) {
  if (value == null) return '';
  final local = value.toLocal();
  final now = DateTime.now();
  final difference = now.difference(local);
  if (difference.isNegative) return formatInfoDate(local, withTime: false);
  if (difference.inMinutes < 1) return '刚刚';
  if (difference.inMinutes < 60) return '${difference.inMinutes} 分钟前';
  if (difference.inHours < 24) return '${difference.inHours} 小时前';
  if (difference.inDays < 7) return '${difference.inDays} 天前';
  return formatInfoDate(local, withTime: false);
}

class InfoArticleRow extends StatelessWidget {
  const InfoArticleRow({
    required this.article,
    required this.onTap,
    this.showSource = true,
    super.key,
  });

  final InfoArticleSummary article;
  final VoidCallback onTap;
  final bool showSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = [
      if (showSource && article.sourceName.isNotEmpty) article.sourceName,
      formatInfoRelativeTime(article.publishedAt),
    ].where((part) => part.isNotEmpty).join(' · ');
    final cover = article.coverUrl;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (meta.isNotEmpty) ...[
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    article.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                  if (article.summary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      article.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        height: 1.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (cover.isNotEmpty) ...[
              const SizedBox(width: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 84,
                  height: 84,
                  child: InfoNetworkImage(url: cover, memCacheWidth: 200),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class InfoSourceAvatar extends StatelessWidget {
  const InfoSourceAvatar({
    required this.sourceId,
    this.platform = '',
    this.size = 40,
    this.circle = false,
    super.key,
  });

  final String sourceId;
  final String platform;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(circle ? size / 2 : size * 0.28);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.12),
        borderRadius: radius,
      ),
      child: Icon(
        infoPlatformIcon(platform),
        size: size * 0.5,
        color: colors.primary,
      ),
    );
    final asset = infoSourceIconAsset(sourceId);
    if (asset == null) return fallback;
    return ClipRRect(
      borderRadius: radius,
      child: Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class InfoPlatformBadge extends StatelessWidget {
  const InfoPlatformBadge({
    required this.platform,
    required this.label,
    this.sourceId = '',
    super.key,
  });

  final String platform;
  final String label;
  final String sourceId;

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
          if (sourceId.isNotEmpty)
            InfoSourceAvatar(
              sourceId: sourceId,
              platform: platform,
              size: 16,
              circle: true,
            )
          else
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
