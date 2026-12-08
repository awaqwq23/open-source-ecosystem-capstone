import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/core/theme/app_semantic_colors.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/presentation/providers/info_repository_provider.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class InfoRepositorySourcesPage extends ConsumerStatefulWidget {
  const InfoRepositorySourcesPage({super.key});

  @override
  ConsumerState<InfoRepositorySourcesPage> createState() =>
      _InfoRepositorySourcesPageState();
}

class _InfoRepositorySourcesPageState
    extends ConsumerState<InfoRepositorySourcesPage> {
  void _showMessage(String message) {
    if (!mounted) return;
    ui.showToast(
      context: context,
      builder: (context, overlay) => ui.Alert(title: Text(message)),
      location: ui.ToastLocation.bottomCenter,
      entryDuration: const Duration(milliseconds: 160),
      showDuration: const Duration(seconds: 2),
    );
  }

  Future<void> _promptAdd() async {
    final added = await showDialog<String>(
      context: context,
      builder: (_) => const _AddRepoDialog(),
    );
    if (added != null && mounted) {
      _showMessage('已添加 $added');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sources = ref.watch(infoRepoSourcesProvider);
    final notifier = ref.read(infoRepoSourcesProvider.notifier);
    final repos = [defaultInfoRepository, ...sources.custom];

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
                    official: repos[index] == defaultInfoRepository,
                    selected: sources.selected.contains(repos[index]),
                    onToggle: (value) =>
                        notifier.toggle(repos[index], value ?? false),
                    onRemove: repos[index] == defaultInfoRepository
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
          Text(
            '仓库同步尚未接入，当前仅保存前端选择。',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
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
        official ? '官方仓库 · inform-plugins' : '自定义仓库',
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

class _AddRepoDialog extends ConsumerStatefulWidget {
  const _AddRepoDialog();

  @override
  ConsumerState<_AddRepoDialog> createState() => _AddRepoDialogState();
}

class _AddRepoDialogState extends ConsumerState<_AddRepoDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final repo = ref
          .read(infoRepoSourcesProvider.notifier)
          .addCustom(_controller.text);
      Navigator.of(context).pop(repo);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加仓库'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: 'owner/repo 或 GitHub 仓库地址',
          hintText: 'https://github.com/owner/repo',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _submit, child: const Text('添加')),
      ],
    );
  }
}
