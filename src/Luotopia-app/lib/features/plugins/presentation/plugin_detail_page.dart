import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/theme/app_semantic_colors.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

import '../application/plugin_manager.dart';
import '../application/plugin_market_providers.dart';
import '../data/plugin_market_service.dart';
import '../domain/plugin_error.dart';
import '../domain/plugin_manifest.dart';
import 'plugin_icons.dart';
import 'plugin_labels.dart';

class PluginDetailPage extends ConsumerStatefulWidget {
  const PluginDetailPage({
    super.key,
    required this.pluginId,
    this.marketPlugin,
    this.update,
    this.onConfigure,
    this.onUninstall,
  });

  final String pluginId;
  final MarketPlugin? marketPlugin;
  final MarketPlugin? update;
  final Future<void> Function(PluginSummary)? onConfigure;
  final Future<void> Function(PluginSummary)? onUninstall;

  @override
  ConsumerState<PluginDetailPage> createState() => _PluginDetailPageState();
}

class _PluginDetailPageState extends ConsumerState<PluginDetailPage> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is PluginException ? e.message : '操作失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install(MarketPlugin target) => _run(() async {
    final package = await ref
        .read(pluginMarketServiceProvider)
        .fetchPackage(target);
    if (mounted) Navigator.pop(context, package);
  });

  void _configure(PluginSummary plugin) {
    final configure = widget.onConfigure;
    if (configure == null) return;
    Navigator.pop(context);
    configure(plugin);
  }

  void _uninstall(PluginSummary plugin) {
    final uninstall = widget.onUninstall;
    if (uninstall == null) return;
    Navigator.pop(context);
    uninstall(plugin);
  }

  String _sourceLabel(PluginSummary? installed) {
    final marketPlugin = widget.marketPlugin;
    if (marketPlugin != null) {
      return '${marketPlugin.repo}/${marketPlugin.path}';
    }
    final source = installed?.sourceRef;
    if (source != null) return '${source.repo}/${source.path}';
    return switch (installed?.source) {
      PluginSource.external => '本地文件导入',
      PluginSource.system => '应用自带',
      null => '未知来源',
    };
  }

  Widget _infoRow(String label, Widget value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: value),
        ],
      ),
    );
  }

  Widget _infoCard(List<Widget> rows) {
    final theme = Theme.of(context);
    return ui.Card(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            rows[index],
            if (index != rows.length - 1)
              Divider(
                height: 1,
                thickness: 1,
                color: AppSemanticColors.settingsSectionDivider(theme),
              ),
          ],
        ],
      ),
    );
  }

  Widget _permissionChips(List<String> permissions) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (permissions.isEmpty) {
      return Text('无', style: theme.textTheme.bodyMedium);
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final permission in permissions)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              pluginPermissionLabel(permission),
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5);
    final manager = ref.watch(pluginManagerProvider);
    final installed = manager
        .list()
        .where((p) => p.id == widget.pluginId)
        .firstOrNull;
    final marketPlugin = widget.marketPlugin;
    final manifest = marketPlugin?.manifest ?? installed?.manifest;
    final name = manifest?.name ?? installed?.name ?? widget.pluginId;
    final description =
        manifest?.description ?? installed?.description ?? '';
    final contributions =
        manifest?.contributions ??
        installed?.contributions ??
        const <PluginContribution>[];

    MarketPlugin? installTarget;
    if (installed == null) {
      installTarget = marketPlugin;
    } else if (marketPlugin != null) {
      final currentVersion = installed.manifest?.version;
      if (currentVersion == null ||
          comparePluginVersions(marketPlugin.version, currentVersion) > 0) {
        installTarget = marketPlugin;
      }
    }
    installTarget ??= widget.update;

    final accent = contributions.isEmpty
        ? pluginColor(installed?.color ?? 'sky', theme.brightness)
        : pluginColor(contributions.first.color, theme.brightness);
    final icon = contributions.isEmpty
        ? pluginIcon(installed?.icon ?? 'code')
        : pluginIcon(contributions.first.icon);

    final campusRows = installed == null
        ? const <Widget>[]
        : _campusCardSwitches(installed);
    final infoRows = <Widget>[
      _infoRow(
        '版本',
        Text(
          manifest?.version ??
              (installed?.versionLabel == '内置'
                  ? '应用自带'
                  : installed?.versionLabel) ??
              '—',
          style: textStyle,
        ),
      ),
      _infoRow('来源', Text(_sourceLabel(installed), style: textStyle)),
      if (manifest != null)
        _infoRow('权限', _permissionChips(manifest.permissions)),
      if (manifest != null && manifest.networkHosts.isNotEmpty)
        _infoRow(
          '网站',
          Text(manifest.networkHosts.join('、'), style: textStyle),
        ),
      if (manifest != null && manifest.aiTools.isNotEmpty)
        _infoRow(
          'AI 工具',
          Text(
            manifest.aiTools
                .map((tool) => '${tool.title}${tool.readOnly ? '' : '（写）'}')
                .join('、'),
            style: textStyle,
          ),
        ),
      if (contributions.isNotEmpty)
        _infoRow(
          '入口',
          Text(
            contributions
                .map((c) => '${_slotLabel(c.slot)} · ${c.title}')
                .join('\n'),
            style: textStyle,
          ),
        ),
    ];

    return ui.Scaffold(
      headers: [buildSecondaryAppBar(context, title: name)],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ui.Card(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 30, color: accent),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (manifest != null ||
                              (installed?.versionLabel.isNotEmpty ??
                                  false)) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                manifest != null
                                    ? 'v${manifest.version}'
                                    : '应用自带',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          description,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                            height: 1.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (installTarget != null && installed != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '可更新至 v${installTarget.version}',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
              ),
            ),
          ],
          const SizedBox(height: 12),
          _infoCard(infoRows),
          if (installed != null) ...[
            const SizedBox(height: 12),
            ui.Card(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _SwitchRow(
                    label: '启用插件',
                    value: installed.enabled,
                    onChanged: _busy
                        ? null
                        : (v) => _run(
                            () => manager.isRemoved(widget.pluginId)
                                ? manager.restoreBuiltin(widget.pluginId)
                                : manager.setEnabled(widget.pluginId, v),
                          ),
                  ),
                  if (installed.manifest?.aiTools.any((tool) => !tool.readOnly) ??
                      false) ...[
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: AppSemanticColors.settingsSectionDivider(theme),
                    ),
                    _SwitchRow(
                      label: '允许小珞.bot 调用写工具',
                      subtitle: '只影响插件声明为写操作的 AI 工具',
                      value: manager.aiWritesAllowed(widget.pluginId),
                      onChanged: installed.enabled
                          ? (v) => _run(
                              () => manager.setAiWritesAllowed(
                                widget.pluginId,
                                v,
                              ),
                            )
                          : null,
                    ),
                  ],
                  if (campusRows.isNotEmpty)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: AppSemanticColors.settingsSectionDivider(theme),
                    ),
                  ...campusRows,
                ],
              ),
            ),
          ],
          if (installTarget != null) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ui.PrimaryButton(
                onPressed: _busy ? null : () => _install(installTarget!),
                child: Text(
                  installed == null ? '安装' : '更新到 ${installTarget.version}',
                ),
              ),
            ),
          ],
          if (installed != null &&
              installed.manifest?.config.isNotEmpty == true &&
              widget.onConfigure != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ui.OutlineButton(
                onPressed: _busy ? null : () => _configure(installed),
                child: const Text('插件参数'),
              ),
            ),
          ],
          if (installed != null &&
              widget.onUninstall != null &&
              installed.source == PluginSource.external) ...[
            const SizedBox(height: 24),
            Center(
              child: ui.GhostButton(
                onPressed: _busy ? null : () => _uninstall(installed),
                child: Text(
                  '卸载插件',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _campusCardSwitches(PluginSummary plugin) {
    final manager = ref.read(pluginManagerProvider);
    final groups = <String, List<PluginContribution>>{};
    for (final c in plugin.contributions) {
      if (plugin.script == null && c.nativeRoute == null) continue;
      groups.putIfAbsent(c.nativeRoute ?? c.viewId, () => []).add(c);
    }
    return [
      for (final group in groups.values) ...[
        if (groups.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                group.first.title,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        Builder(
          builder: (context) {
            const slot = ContributionSlot.campusCard;
            final active = group
                .where(
                  (c) =>
                      manager.isVisible(c.key) &&
                      manager.placements(c).contains(slot),
                )
                .toList();
            final target =
                group.where((c) => c.slot == slot).firstOrNull ?? group.first;
            return _SwitchRow(
              label: '校园卡片',
              value: active.isNotEmpty,
              onChanged: !plugin.enabled
                  ? null
                  : (v) => _run(() async {
                      if (v) {
                        await manager.setPlacement(target.key, slot, true);
                      } else {
                        for (final c in active) {
                          await manager.setPlacement(c.key, slot, false);
                        }
                      }
                    }),
            );
          },
        ),
      ],
    ];
  }

  String _slotLabel(ContributionSlot slot) => switch (slot) {
    ContributionSlot.campusCard => '校园卡片',
  };
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
                    ),
                ],
              ),
            ),
            ui.Switch(
              value: value,
              onChanged: onChanged,
              enabled: onChanged != null,
            ),
          ],
        ),
      ),
    );
  }
}
