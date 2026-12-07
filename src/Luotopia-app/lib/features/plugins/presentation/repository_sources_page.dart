import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/theme/app_icons.dart';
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

  Future<void> _promptAdd() async {
    final controller = TextEditingController();
    var error = '';
    final added = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          void submit() {
            try {
              ref
                  .read(pluginMarketRepoSourcesProvider.notifier)
                  .addCustom(controller.text);
              Navigator.of(dialogContext).pop(controller.text.trim());
            } on PluginException catch (e) {
              setDialogState(() => error = e.message);
            }
          }

          return AlertDialog(
            title: const Text('添加仓库'),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'owner/repo 或 GitHub 仓库地址',
                hintText: 'https://github.com/owner/repo',
                errorText: error.isEmpty ? null : error,
              ),
              onSubmitted: (_) => submit(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              TextButton(onPressed: submit, child: const Text('添加')),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (added != null && mounted) {
      _showMessage('已添加 $added');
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
      headers: [
        buildSecondaryAppBar(
          context,
          title: '仓库源选择',
          trailing: [
            ui.Tooltip(
              tooltip: (context) => const Text('添加仓库'),
              child: ui.IconButton.ghost(
                icon: const Icon(AppIcons.add),
                onPressed: _promptAdd,
              ),
            ),
          ],
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ui.Card(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var index = 0; index < repos.length; index++) ...[
                  _repoRow(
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
        ],
      ),
    );
  }

  Widget _repoRow({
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
