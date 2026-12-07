import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:luotopia/shared/presentation/widgets/app_markdown.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoArticlePage extends ConsumerWidget {
  const InfoArticlePage({required this.articleId, super.key});

  final int articleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(infoArticleProvider(articleId));
    return ui.Scaffold(
      headers: [buildSecondaryAppBar(context, title: '阅读')],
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
        data: (article) => _ArticleBody(article: article),
      ),
    );
  }
}

class _ArticleBody extends StatelessWidget {
  const _ArticleBody({required this.article});

  final InfoArticle article;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = [
      if (article.sourceName.isNotEmpty) article.sourceName,
      if (article.author.isNotEmpty) article.author,
      if (article.publishedAt != null) formatInfoDate(article.publishedAt),
    ].join(' · ');
    final paragraphs = article.paragraphs;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Text(
          article.title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
            height: 1.3,
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            meta,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(height: 1, color: colors.outlineVariant),
        const SizedBox(height: 16),
        if (article.summary.isNotEmpty) ...[
          Text(
            article.summary,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (paragraphs.isEmpty)
          Text(
            '正文暂不可用，可复制原文链接查看。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          )
        else
          AppMarkdown(
            data: paragraphs.join('\n\n'),
            onTapLink: (text, href, title) {
              if (href != null && href.isNotEmpty) {
                _copyLink(context, href);
              }
            },
          ),
        if (article.images.isNotEmpty) ...[
          const SizedBox(height: 4),
          for (final imageUrl in article.images)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  imageUrl,
                  width: double.infinity,
                  fit: BoxFit.fitWidth,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
        ],
        if (article.link.isNotEmpty) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ui.OutlineButton(
              onPressed: () => _copyLink(context, article.link),
              child: const Text('复制原文链接'),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _copyLink(BuildContext context, String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('原文链接已复制'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
