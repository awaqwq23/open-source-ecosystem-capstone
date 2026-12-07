import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/data/info_source_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_selection_provider.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoMarketPage extends ConsumerStatefulWidget {
  const InfoMarketPage({super.key});

  @override
  ConsumerState<InfoMarketPage> createState() => _InfoMarketPageState();
}

class _InfoMarketPageState extends ConsumerState<InfoMarketPage> {
  static const _preferredOrder = {
    'whu_news': 0,
    'wechat_mp': 1,
    'rss': 2,
    'weibo': 3,
    'xiaohongshu': 4,
  };

  String _platform = '';

  Future<void> _refresh() async {
    ref.read(infoSourceApiProvider).clearCache();
    ref.invalidate(infoFeedsProvider);
    await ref.read(infoFeedsProvider.future);
  }

  List<String> _platforms(List<InfoFeed> feeds) {
    final labels = <String>{for (final feed in feeds) feed.platform};
    final ordered = labels.toList()
      ..sort(
        (a, b) => (_preferredOrder[a] ?? 99).compareTo(_preferredOrder[b] ?? 99),
      );
    return ordered;
  }

  String _label(List<InfoFeed> feeds, String platform) {
    if (platform.isEmpty) return '全部';
    return feeds.firstWhere((feed) => feed.platform == platform).platformLabel;
  }

  List<InfoFeed> _sorted(List<InfoFeed> feeds) {
    final list = [...feeds];
    list.sort((a, b) {
      final order = (_preferredOrder[a.platform] ?? 99).compareTo(
        _preferredOrder[b.platform] ?? 99,
      );
      return order != 0 ? order : a.name.compareTo(b.name);
    });
    return list;
  }

  Widget _menu(List<InfoFeed> feeds) {
    return PopupMenuButton<int>(
      tooltip: '更多',
      icon: const Icon(Icons.more_vert, size: 20),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 0,
          height: 44,
          enabled: feeds.isNotEmpty,
          child: const Row(
            children: [
              Icon(Icons.select_all, size: 20),
              SizedBox(width: 12),
              Text('全选来源'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 1,
          height: 44,
          enabled: feeds.isNotEmpty,
          child: const Row(
            children: [
              Icon(Icons.deselect, size: 20),
              SizedBox(width: 12),
              Text('清空来源'),
            ],
          ),
        ),
      ],
      onSelected: (value) {
        if (feeds.isEmpty) return;
        ref
            .read(infoSelectionProvider.notifier)
            .setAll(feeds.map((feed) => feed.id), value == 0);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(infoFeedsProvider);
    final disabled = ref.watch(infoSelectionProvider);
    final theme = Theme.of(context);
    final feeds = async.valueOrNull ?? const <InfoFeed>[];
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '信息源',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.refresh, size: 20),
              onPressed: _refresh,
            ),
            _menu(feeds),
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
              onAction: _refresh,
            ),
          ),
        ),
        data: (feeds) {
          if (feeds.isEmpty) {
            return Center(
              child: Text(
                '暂无信息源',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            );
          }
          final platforms = _platforms(feeds);
          final active = platforms.contains(_platform) ? _platform : '';
          final tabs = ['', ...platforms];
          final visible = active.isEmpty
              ? feeds
              : feeds.where((feed) => feed.platform == active).toList();
          final rows = _sorted(visible);
          final divider = Divider(
            height: 1,
            thickness: 1,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ui.TabList(
                  index: tabs.indexOf(active),
                  onChanged: (index) => setState(() => _platform = tabs[index]),
                  children: [
                    for (final platform in tabs)
                      ui.TabChildWidget(
                        child: Text(
                          _label(feeds, platform),
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => divider,
                    itemBuilder: (context, index) {
                      final feed = rows[index];
                      return _SourceRow(
                        feed: feed,
                        selected: !disabled.contains(feed.id),
                        onChanged: (enabled) => ref
                            .read(infoSelectionProvider.notifier)
                            .setEnabled(feed.id, enabled),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.feed,
    required this.selected,
    required this.onChanged,
  });

  final InfoFeed feed;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = formatInfoRelativeTime(feed.lastUpdatedAt);
    final meta = [
      if (updated.isNotEmpty) '更新于 $updated',
      feed.itemCount > 0 ? '${feed.itemCount} 篇' : '等待同步',
    ].join(' · ');
    return InkWell(
      onTap: () => onChanged(!selected),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    feed.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ui.Switch(value: selected, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
