import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/data/info_source_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_selection_provider.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/viewmodels/info_timeline_view_model.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoPage extends ConsumerStatefulWidget {
  const InfoPage({super.key});

  @override
  ConsumerState<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends ConsumerState<InfoPage> {
  static const _platformOrder = [
    'whu_news',
    'wechat_mp',
    'rss',
    'weibo',
    'xiaohongshu',
  ];

  final _scroll = ScrollController();
  String _platform = '';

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
    if (position.pixels < position.maxScrollExtent - 240) return;
    final feeds = ref.read(infoFeedsProvider).valueOrNull ?? const [];
    final disabled = ref.read(infoSelectionProvider);
    final selectedFeeds = _selectedFeeds(feeds, disabled);
    if (selectedFeeds.isEmpty) return;
    final platforms = _platforms(selectedFeeds);
    final activePlatform = platforms.contains(_platform) ? _platform : '';
    final sources = selectedFeeds.map((feed) => feed.id).toList()..sort();
    ref
        .read(
          infoTimelineViewModelProvider(
            InfoTimelineQuery(sources: sources, platform: activePlatform),
          ).notifier,
        )
        .loadMore();
  }

  List<InfoFeed> _selectedFeeds(List<InfoFeed> feeds, Set<String> disabled) =>
      feeds.where((feed) => !disabled.contains(feed.id)).toList(growable: false);

  List<String> _platforms(List<InfoFeed> feeds) {
    final labels = <String>[];
    for (final platform in _platformOrder) {
      if (feeds.any((feed) => feed.platform == platform)) {
        labels.add(platform);
      }
    }
    return labels;
  }

  String _label(List<InfoFeed> feeds, String platform) {
    if (platform.isEmpty) return '全部';
    return feeds.firstWhere((feed) => feed.platform == platform).platformLabel;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(infoFeedsProvider);
    final disabled = ref.watch(infoSelectionProvider);
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '信息',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(Icons.tune, size: 20),
              onPressed: () => context.openSecondary(AppRoutePaths.infoMarket),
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
              icon: Icons.rss_feed_outlined,
              title: '信息源加载失败',
              message: error.toString(),
              actionText: '重试',
              onAction: () => ref.invalidate(infoFeedsProvider),
            ),
          ),
        ),
        data: (feeds) {
          final selected = _selectedFeeds(feeds, disabled);
          if (selected.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: InfoStateCard(
                  icon: Icons.inbox_outlined,
                  title: '还没有选择信息源',
                  actionText: '打开信息源市场',
                  onAction: () =>
                      context.openSecondary(AppRoutePaths.infoMarket),
                ),
              ),
            );
          }
          final platforms = _platforms(selected);
          final activePlatform = platforms.contains(_platform) ? _platform : '';
          final tabs = ['', ...platforms];
          final sources = selected.map((feed) => feed.id).toList()..sort();
          final query = InfoTimelineQuery(
            sources: sources,
            platform: activePlatform,
          );
          final state = ref.watch(infoTimelineViewModelProvider(query));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (platforms.length > 1)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ui.TabList(
                    index: tabs.indexOf(activePlatform),
                    onChanged: (index) =>
                        setState(() => _platform = tabs[index]),
                    children: [
                      for (final platform in tabs)
                        ui.TabChildWidget(
                          child: Text(
                            _label(selected, platform),
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: _TimelineBody(
                  state: state,
                  scroll: _scroll,
                  onRefresh: () {
                    ref.read(infoSourceApiProvider).clearCache();
                    return ref
                        .read(infoTimelineViewModelProvider(query).notifier)
                        .load();
                  },
                  onLoadMore: () => ref
                      .read(infoTimelineViewModelProvider(query).notifier)
                      .loadMore(),
                  onRetry: () =>
                      ref.invalidate(infoTimelineViewModelProvider(query)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TimelineBody extends StatelessWidget {
  const _TimelineBody({
    required this.state,
    required this.scroll,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onRetry,
  });

  final InfoTimelineState state;
  final ScrollController scroll;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLoadMore;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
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
            onAction: onRetry,
          ),
        ),
      );
    }
    if (state.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            Padding(
              padding: EdgeInsets.all(16),
              child: InfoStateCard(
                icon: Icons.article_outlined,
                title: '暂时没有文章',
              ),
            ),
          ],
        ),
      );
    }
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: colors.outlineVariant.withValues(alpha: 0.45),
    );
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: state.items.length + 1,
        separatorBuilder: (_, index) => index < state.items.length - 1
            ? divider
            : const SizedBox.shrink(),
        itemBuilder: (context, index) {
          if (index == state.items.length) {
            return _TimelineFooter(state: state, onRetry: onLoadMore);
          }
          final article = state.items[index];
          return InfoArticleRow(
            article: article,
            onTap: () => context.openSecondary(
              AppRoutePaths.infoArticle(article.sourceId, article.id),
            ),
          );
        },
      ),
    );
  }
}

class _TimelineFooter extends StatelessWidget {
  const _TimelineFooter({required this.state, required this.onRetry});

  final InfoTimelineState state;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: ui.CircularProgressIndicator(size: 20)),
      );
    }
    if (state.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: InfoInlineError(
          message: state.loadMoreError!,
          onRetry: () => onRetry(),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}
