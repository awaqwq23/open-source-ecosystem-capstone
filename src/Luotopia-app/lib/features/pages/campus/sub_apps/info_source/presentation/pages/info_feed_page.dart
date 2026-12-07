import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
    final header = <Widget>[];
    final feed = state.feed;
    if (feed != null) {
      final updated = formatInfoDate(feed.lastUpdatedAt);
      header.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            [
              if (feed.description.isNotEmpty) feed.description,
              '${feed.itemCount} 篇',
              if (updated.isNotEmpty) '更新于 $updated',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (state.error != null) {
      header.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InfoInlineError(message: state.error!, onRetry: notifier.load),
        ),
      );
    }
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: colors.outlineVariant.withValues(alpha: 0.45),
    );
    return RefreshIndicator(
      onRefresh: notifier.load,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ...header,
          for (var index = 0; index < state.items.length; index++) ...[
            InfoArticleRow(
              article: state.items[index],
              showSource: false,
              onTap: () => context.openSecondary(
                AppRoutePaths.infoArticle(
                  widget.feedId,
                  state.items[index].id,
                ),
              ),
            ),
            if (index != state.items.length - 1) divider,
          ],
          _FeedFooter(state: state, onRetry: notifier.loadMore),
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
