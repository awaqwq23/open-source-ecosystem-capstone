import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoArticlePage extends ConsumerWidget {
  const InfoArticlePage({required this.articleId, super.key});

  final int articleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(infoArticleProvider(articleId));
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '阅读',
          trailing: [
            if (async.valueOrNull != null)
              ui.IconButton.ghost(
                icon: const Icon(Icons.ios_share, size: 20),
                onPressed: () => _share(async.valueOrNull!),
              ),
          ],
        ),
      ],
      child: async.when(
        loading: () => const Center(child: ui.CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: InfoStateCard(
              icon: Icons.article_outlined,
              title: '文章加载失败',
              message: error.toString(),
              actionText: '重试',
              onAction: () => ref.invalidate(infoArticleProvider(articleId)),
            ),
          ),
        ),
        data: (article) => _ArticleBody(
          article: article,
          platform: ref
              .watch(infoFeedsProvider)
              .valueOrNull
              ?.where((feed) => feed.id == article.sourceId)
              .firstOrNull
              ?.platform,
        ),
      ),
    );
  }

  Future<void> _share(InfoArticle article) async {
    final text = article.link.isEmpty
        ? article.title
        : '${article.title}\n${article.link}';
    await SharePlus.instance.share(ShareParams(text: text));
  }
}

class _ArticleBody extends StatelessWidget {
  const _ArticleBody({required this.article, required this.platform});

  final InfoArticle article;
  final String? platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = [
      if (article.sourceName.isNotEmpty) article.sourceName,
      if (article.author.isNotEmpty) article.author,
      if (article.publishedAt != null) formatInfoDate(article.publishedAt),
    ].join(' · ');
    final blocks = article.contentBlocks;
    final hasInlineImages = blocks.any((block) => block.isImage);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (platform != null && article.sourceName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InfoPlatformBadge(
                    platform: platform!,
                    label: article.sourceName,
                    sourceId: article.sourceId,
                  ),
                ),
              Text(
                article.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  meta,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (article.summary.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  article.summary,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 16,
                    height: 1.7,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (article.images.isNotEmpty && !hasInlineImages) ...[
                const SizedBox(height: 18),
                for (final imageUrl in article.images)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: InfoNetworkImage(
                        url: imageUrl,
                        width: double.infinity,
                        fit: BoxFit.fitWidth,
                        memCacheWidth: 720,
                      ),
                    ),
                  ),
              ],
              if (blocks.isNotEmpty) const SizedBox(height: 18),
              for (final block in blocks)
                if (block.isImage)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: InfoNetworkImage(
                        url: block.imageUrl!,
                        width: double.infinity,
                        fit: BoxFit.fitWidth,
                        memCacheWidth: 720,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: SelectableText(
                      block.text!,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 16,
                        height: 1.9,
                      ),
                    ),
                  ),
              if (article.link.isNotEmpty && platform != 'xiaohongshu') ...[
                const SizedBox(height: 24),
                _ActionCard(
                  onCopy: () =>
                      _copy(context, article.link, '原文链接已复制'),
                  onShare: () => _share(article),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copy(
    BuildContext context,
    String value,
    String message,
  ) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _share(InfoArticle article) async {
    final text = article.link.isEmpty
        ? article.title
        : '${article.title}\n${article.link}';
    await SharePlus.instance.share(ShareParams(text: text));
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.onCopy, required this.onShare});

  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ui.Card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _ActionRow(
            icon: Icons.link,
            label: '复制原文链接',
            onTap: onCopy,
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
          _ActionRow(
            icon: Icons.ios_share,
            label: '分享文章',
            onTap: onShare,
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colors.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5),
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: colors.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}
