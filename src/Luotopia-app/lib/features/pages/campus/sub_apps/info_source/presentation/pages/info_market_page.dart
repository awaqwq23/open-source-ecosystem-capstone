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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(infoFeedsProvider);
    final disabled = ref.watch(infoSelectionProvider);
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '信息源市场',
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
                  message: '等待服务端同步 inform-plugins 后即可在这里看到。',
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
          const preferredOrder = {'武汉大学新闻网': 0, '微信公众号': 1, 'RSS': 2};
          final labels = groups.keys.toList()
            ..sort(
              (a, b) =>
                  (preferredOrder[a] ?? 99).compareTo(preferredOrder[b] ?? 99),
            );
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(infoFeedsProvider);
              await ref.read(infoFeedsProvider.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _SelectionSummary(
                  total: feeds.length,
                  selected: selectedCount,
                  onSelectAll: () => ref
                      .read(infoSelectionProvider.notifier)
                      .setAll(feeds.map((feed) => feed.id), true),
                  onClearAll: () => ref
                      .read(infoSelectionProvider.notifier)
                      .setAll(feeds.map((feed) => feed.id), false),
                ),
                const SizedBox(height: 8),
                for (final label in labels) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                    child: Text(
                      '$label · ${groups[label]!.length}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  for (final feed in groups[label]!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _SourceToggleCard(
                        feed: feed,
                        selected: !disabled.contains(feed.id),
                        onChanged: (enabled) => ref
                            .read(infoSelectionProvider.notifier)
                            .setEnabled(feed.id, enabled),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SelectionSummary extends StatelessWidget {
  const _SelectionSummary({
    required this.total,
    required this.selected,
    required this.onSelectAll,
    required this.onClearAll,
  });

  final int total;
  final int selected;
  final VoidCallback onSelectAll;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ui.Card(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已选 $selected / $total 个信息源',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '勾选要在信息页显示的内容源，新源默认可见。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Wrap(
            spacing: 6,
            children: [
              ui.OutlineButton(
                onPressed: onSelectAll,
                density: ui.ButtonDensity.compact,
                child: const Text('全选'),
              ),
              ui.OutlineButton(
                onPressed: onClearAll,
                density: ui.ButtonDensity.compact,
                child: const Text('全不选'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SourceToggleCard extends StatelessWidget {
  const _SourceToggleCard({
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
    final updated = formatInfoDate(feed.lastUpdatedAt);
    return ui.CardButton(
      alignment: Alignment.centerLeft,
      onPressed: () => onChanged(!selected),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: selected ? 0.12 : 0.06),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              infoPlatformIcon(feed.platform),
              size: 20,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  feed.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                if (feed.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    feed.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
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
                      feed.itemCount > 0 ? '${feed.itemCount} 篇' : '等待同步',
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
          const SizedBox(width: 4),
          IgnorePointer(
            child: Checkbox(
              value: selected,
              onChanged: (_) {},
              activeColor: colors.primary,
            ),
          ),
        ],
      ),
    );
  }
}
