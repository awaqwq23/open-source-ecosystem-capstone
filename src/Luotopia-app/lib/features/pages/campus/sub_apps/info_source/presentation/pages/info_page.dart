import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_selection_provider.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_source_providers.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/widgets/info_source_widgets.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoPage extends ConsumerWidget {
  const InfoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(infoFeedsProvider);
    final disabled = ref.watch(infoSelectionProvider);
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '信息',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(Icons.checklist_rtl, size: 20),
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
          final selected = feeds
              .where((feed) => !disabled.contains(feed.id))
              .toList(growable: false);
          if (selected.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: InfoStateCard(
                  icon: Icons.inbox_outlined,
                  title: '还没有选择信息源',
                  message: '去信息源市场勾选想看的内容。',
                  actionText: '打开信息源市场',
                  onAction: () =>
                      context.openSecondary(AppRoutePaths.infoMarket),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(infoFeedsProvider);
              await ref.read(infoFeedsProvider.future);
            },
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: selected.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '已选 ${selected.length} 个信息源，点击进入阅读。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }
                final feed = selected[index - 1];
                return _FeedCard(
                  feed: feed,
                  onTap: () =>
                      context.openSecondary(AppRoutePaths.infoFeed(feed.id)),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({required this.feed, required this.onTap});

  final InfoFeed feed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final updated = formatInfoDate(feed.lastUpdatedAt);
    return ui.CardButton(
      alignment: Alignment.centerLeft,
      onPressed: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              infoPlatformIcon(feed.platform),
              size: 22,
              color: colors.primary,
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
          const SizedBox(width: 8),
          Icon(AppIcons.drillIn, size: 18, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }
}
