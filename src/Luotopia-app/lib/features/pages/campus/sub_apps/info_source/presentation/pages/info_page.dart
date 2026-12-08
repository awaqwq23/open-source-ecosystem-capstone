import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_selection_provider.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/viewmodels/info_timeline_view_model.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_timeline_post.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:luotopia/shared/presentation/widgets/app_underline_tab_bar.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoPage extends ConsumerStatefulWidget {
  const InfoPage({super.key});

  @override
  ConsumerState<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends ConsumerState<InfoPage> {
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
    final tabs = _tabsFor(selectedFeeds);
    final activePlatform = tabs.any((tab) => tab.platform == _platform)
        ? _platform
        : '';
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

  List<InfoPlatformTab> _tabsFor(List<InfoFeed> feeds) {
    return buildInfoPlatformTabs(feeds.map((feed) => feed.platform));
  }

  void _selectPlatform(String platform) {
    if (_platform == platform) return;
    setState(() => _platform = platform);
    if (_scroll.hasClients) _scroll.jumpTo(0);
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
          final tabs = _tabsFor(selected);
          final activePlatform = tabs.any((tab) => tab.platform == _platform)
              ? _platform
              : '';
          final sources = selected.map((feed) => feed.id).toList()..sort();
          final query = InfoTimelineQuery(
            sources: sources,
            platform: activePlatform,
          );
          final state = ref.watch(infoTimelineViewModelProvider(query));
          final platforms = <String, String>{
            for (final feed in selected) feed.id: feed.platform,
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tabs.length > 1)
                AppUnderlineTabBar(
                  labels: tabs
                      .map((tab) => tab.label)
                      .toList(growable: false),
                  index: tabs.indexWhere(
                    (tab) => tab.platform == activePlatform,
                  ),
                  onChanged: (index) =>
                      _selectPlatform(tabs[index].platform),
                ),
              Expanded(
                child: _TimelineBody(
                  state: state,
                  scroll: _scroll,
                  platformOf: (sourceId) => platforms[sourceId] ?? '',
                  onRefresh: () => ref
                      .read(infoTimelineViewModelProvider(query).notifier)
                      .load(refresh: true),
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
    required this.platformOf,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onRetry,
  });

  final InfoTimelineState state;
  final ScrollController scroll;
  final String Function(String sourceId) platformOf;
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
    final list = RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: state.items.length + 1,
        separatorBuilder: (_, index) => index < state.items.length - 1
            ? divider
            : const SizedBox.shrink(),
        itemBuilder: (context, index) {
          if (index == state.items.length) {
            return _TimelineFooter(state: state, onRetry: onLoadMore);
          }
          final article = state.items[index];
          return InfoTimelinePost(
            article: article,
            platform: platformOf(article.sourceId),
            onTap: () => context.openSecondary(
              AppRoutePaths.infoArticle(article.sourceId, article.id),
            ),
          );
        },
      ),
    );
    if (state.error == null) return list;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: InfoInlineError(message: state.error!, onRetry: onRefresh),
        ),
        Expanded(child: list),
      ],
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
