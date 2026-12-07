import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_selection_provider.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoMarketPage extends ConsumerWidget {
  const InfoMarketPage({super.key});

  static const _preferredOrder = {
    'whu_news': 0,
    'wechat_mp': 1,
    'rss': 2,
    'weibo': 3,
    'xiaohongshu': 4,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(infoFeedsProvider);
    final disabled = ref.watch(infoSelectionProvider);
    final theme = Theme.of(context);
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '信息源',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.refresh, size: 20),
              onPressed: () => ref.invalidate(infoFeedsProvider),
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
          if (feeds.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: InfoStateCard(
                  icon: Icons.inbox_outlined,
                  title: '暂无信息源',
                  message: '等待服务端同步后即可在这里看到。',
                  actionText: '刷新',
                  onAction: () => ref.invalidate(infoFeedsProvider),
                ),
              ),
            );
          }
          final selectedCount = feeds
              .where((feed) => !disabled.contains(feed.id))
              .length;
          final groups = <String, List<InfoFeed>>{};
          for (final feed in feeds) {
            groups.putIfAbsent(feed.platformLabel, () => []).add(feed);
          }
          final labels = groups.keys.toList()
            ..sort(
              (a, b) => _order(a, groups[a]!)
                  .compareTo(_order(b, groups[b]!)),
            );
          final divider = Divider(
            height: 1,
            thickness: 1,
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
          );
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(infoFeedsProvider);
              await ref.read(infoFeedsProvider.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已订阅 $selectedCount / ${feeds.length} 个来源',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    ui.GhostButton(
                      density: ui.ButtonDensity.compact,
                      onPressed: () => ref
                          .read(infoSelectionProvider.notifier)
                          .setAll(feeds.map((feed) => feed.id), true),
                      child: const Text('全选'),
                    ),
                    ui.GhostButton(
                      density: ui.ButtonDensity.compact,
                      onPressed: () => ref
                          .read(infoSelectionProvider.notifier)
                          .setAll(feeds.map((feed) => feed.id), false),
                      child: const Text('清空'),
                    ),
                  ],
                ),
                for (final label in labels) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 20, 0, 4),
                    child: Text(
                      '$label · ${groups[label]!.length}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  for (var index = 0; index < groups[label]!.length; index++) ...[
                    _SourceRow(
                      feed: groups[label]![index],
                      selected: !disabled.contains(groups[label]![index].id),
                      onChanged: (enabled) => ref
                          .read(infoSelectionProvider.notifier)
                          .setEnabled(groups[label]![index].id, enabled),
                    ),
                    if (index != groups[label]!.length - 1) divider,
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  int _order(String label, List<InfoFeed> feeds) {
    return _preferredOrder[feeds.first.platform] ?? 99;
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
