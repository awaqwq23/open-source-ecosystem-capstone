import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/viewmodels/info_feed_view_model.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoFeedPage extends ConsumerStatefulWidget {
  const InfoFeedPage({required this.feedId, super.key});

  final String feedId;

  @override
  ConsumerState<InfoFeedPage> createState() => _InfoFeedPageState();
}

class _InfoFeedPageState extends ConsumerState<InfoFeedPage> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 240) {
      ref.read(infoFeedViewModelProvider(widget.feedId).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(infoFeedViewModelProvider(widget.feedId));
    final notifier = ref.read(
      infoFeedViewModelProvider(widget.feedId).notifier,
    );
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: state.feed?.name ?? '信息源',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.refresh, size: 20),
              onPressed: notifier.load,
            ),
          ],
        ),
      ],
      child: _body(context, state, notifier),
    );
  }

  Widget _body(
    BuildContext context,
    InfoFeedState state,
    InfoFeedViewModel notifier,
  ) {
    if (state.loading && state.items.isEmpty) {
      return const Center(child: ui.CircularProgressIndicator());
    }
    if (state.error != null && state.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: InfoStateCard(
            icon: Icons.wifi_off_outlined,
            title: '文章加载失败',
            message: state.error,
            actionText: '重试',
            onAction: notifier.load,
          ),
        ),
      );
    }

    final children = <Widget>[];
    if (state.feed != null) {
      children.add(_FeedHeader(feed: state.feed!));
    }
    if (state.error != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InfoInlineError(message: state.error!, onRetry: notifier.load),
        ),
      );
    }
    for (final article in state.items) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _ArticleCard(
            article: article,
            onTap: () => context.openSecondary(
              AppRoutePaths.infoArticle(widget.feedId, article.id),
            ),
          ),
        ),
      );
    }
    children.add(_FeedFooter(state: state, onRetry: notifier.loadMore));

    return RefreshIndicator(
      onRefresh: notifier.load,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: children,
      ),
    );
  }
}

class _FeedHeader extends StatelessWidget {
  const _FeedHeader({required this.feed});

  final InfoFeed feed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = formatInfoDate(feed.lastUpdatedAt);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ui.Card(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              feed.name,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (feed.description.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                feed.description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InfoPlatformBadge(
                  platform: feed.platform,
                  label: feed.platformLabel,
                ),
                Text(
                  '${feed.itemCount} 篇',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (updated.isNotEmpty)
                  Text(
                    '更新于 $updated',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.article, required this.onTap});

  final InfoArticleSummary article;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = [
      if (article.author.isNotEmpty) article.author,
      if (article.publishedAt != null) formatInfoDate(article.publishedAt),
    ].join(' · ');
    return ui.CardButton(
      alignment: Alignment.centerLeft,
      onPressed: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  article.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (article.summary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    article.summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (article.coverUrl.isNotEmpty) ...[
            const SizedBox(width: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                article.coverUrl,
                width: 76,
                height: 76,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  width: 76,
                  height: 76,
                  color: colors.surfaceContainerHighest,
                  child: Icon(
                    Icons.image_not_supported_outlined,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FeedFooter extends StatelessWidget {
  const _FeedFooter({required this.state, required this.onRetry});

  final InfoFeedState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: ui.CircularProgressIndicator(size: 20)),
      );
    }
    if (state.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: InfoInlineError(message: state.loadMoreError!, onRetry: onRetry),
      );
    }
    if (!state.hasMore && state.items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            '已经到底了',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}
