import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/theme/app_semantic_colors.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

import '../application/plugin_market_providers.dart';
import '../data/plugin_market_service.dart';
import '../domain/plugin_error.dart';

class RepositorySourcesPage extends ConsumerStatefulWidget {
  const RepositorySourcesPage({super.key});

  @override
  ConsumerState<RepositorySourcesPage> createState() =>
      _RepositorySourcesPageState();
}

class _RepositorySourcesPageState extends ConsumerState<RepositorySourcesPage> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _add() {
    try {
      final before = ref.read(pluginMarketRepoSourcesProvider).custom;
      ref
          .read(pluginMarketRepoSourcesProvider.notifier)
          .addCustom(_controller.text);
      final added = ref
          .read(pluginMarketRepoSourcesProvider)
          .custom
          .where((repo) => !before.contains(repo))
          .firstOrNull;
      _controller.clear();
      _showMessage(added == null ? '仓库已勾选' : '已添加 $added');
    } on PluginException catch (error) {
      _showMessage(error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sources = ref.watch(pluginMarketRepoSourcesProvider);
    final notifier = ref.read(pluginMarketRepoSourcesProvider.notifier);
    final official = PluginMarketService.defaultRepository;
    final repos = [official, ...sources.custom];

    return ui.Scaffold(
      headers: [buildSecondaryAppBar(context, title: '仓库源选择')],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              '勾选要展示的仓库，插件广场会合并显示所选仓库里的插件。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ui.Card(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var index = 0; index < repos.length; index++) ...[
                  _repoRow(
                    context,
                    theme: theme,
                    repo: repos[index],
                    official: repos[index] == official,
                    selected: sources.isSelected(repos[index]),
                    onToggle: (value) =>
                        notifier.toggle(repos[index], value ?? false),
                    onRemove: repos[index] == official
                        ? null
                        : () => notifier.removeCustom(repos[index]),
                  ),
                  if (index != repos.length - 1)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: AppSemanticColors.settingsSectionDivider(theme),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          ui.Card(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '添加仓库',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _controller,
                  decoration: const InputDecoration(
                    labelText: 'owner/repo 或 GitHub 仓库地址',
                    hintText: 'https://github.com/owner/repo',
                  ),
                  onSubmitted: (_) => _add(),
                ),
                const SizedBox(height: 12),
                ui.PrimaryButton(onPressed: _add, child: const Text('添加')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _repoRow(
    BuildContext context, {
    required ThemeData theme,
    required String repo,
    required bool official,
    required bool selected,
    required ValueChanged<bool?> onToggle,
    required VoidCallback? onRemove,
  }) {
    return CheckboxListTile(
      value: selected,
      onChanged: onToggle,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(
        repo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        official ? '官方推荐' : '自定义仓库',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      secondary: onRemove == null
          ? null
          : IconButton(
              tooltip: '移除仓库',
              icon: const Icon(Icons.delete_outline),
              onPressed: onRemove,
            ),
    );
  }
}
