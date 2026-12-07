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
      PluginSource.system => '系统插件',
      null => '未知来源',
    };
  }

  Widget _infoRow(String label, Widget value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyMedium;
    final manager = ref.watch(pluginManagerProvider);
    final installed = manager
        .list()
        .where((p) => p.id == widget.pluginId)
        .firstOrNull;
    final marketPlugin = widget.marketPlugin;
    final manifest = marketPlugin?.manifest ?? installed?.manifest;
    final name = manifest?.name ?? widget.pluginId;
    final contributions =
        manifest?.contributions ?? const <PluginContribution>[];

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
        ? theme.colorScheme.primary
        : pluginColor(contributions.first.color, theme.brightness);
    final icon = contributions.isEmpty
        ? Icons.extension_outlined
        : pluginIcon(contributions.first.icon);

    final infoRows = <Widget>[
      _infoRow('版本', Text(manifest?.version ?? '—', style: textStyle)),
      _infoRow('来源', Text('来源：${_sourceLabel(installed)}', style: textStyle)),
      if (manifest != null)
        _infoRow(
          '权限',
          Text(
            manifest.permissions.isEmpty
                ? '无'
                : manifest.permissions.map(pluginPermissionLabel).join('、'),
            style: textStyle,
          ),
        ),
      if (manifest != null && manifest.networkHosts.isNotEmpty)
        _infoRow('网站', Text(manifest.networkHosts.join('、'), style: textStyle)),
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
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 30, color: accent),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (manifest != null &&
                          manifest.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          manifest.description,
                          style: theme.textTheme.bodyMedium?.copyWith(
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
          const SizedBox(height: 12),
          _infoCard(infoRows),
          if (installed != null) ...[
            const SizedBox(height: 12),
            ui.Card(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('启用插件'),
                    value: installed.enabled,
                    onChanged: (v) => _run(
                      () => manager.isRemoved(widget.pluginId)
                          ? manager.restoreBuiltin(widget.pluginId)
                          : manager.setEnabled(widget.pluginId, v),
                    ),
                  ),
                  if (installed.manifest?.aiTools.any((tool) => !tool.readOnly) ??
                      false)
                    SwitchListTile(
                      title: const Text('允许小珞.bot 调用写工具'),
                      subtitle: const Text('只影响插件声明为写操作的 AI 工具'),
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
                  ..._campusCardSwitches(installed),
                ],
              ),
            ),
          ],
          if (installTarget != null) ...[
            const SizedBox(height: 12),
            ui.PrimaryButton(
              onPressed: _busy ? null : () => _install(installTarget!),
              child: Text(
                installed == null ? '安装' : '更新到 ${installTarget.version}',
              ),
            ),
          ],
          if (installed != null &&
              installed.manifest?.config.isNotEmpty == true &&
              widget.onConfigure != null) ...[
            const SizedBox(height: 12),
            ui.OutlineButton(
              onPressed: () => _configure(installed),
              child: const Text('插件参数'),
            ),
          ],
          if (installed != null &&
              widget.onUninstall != null &&
              installed.source == PluginSource.external) ...[
            const SizedBox(height: 12),
            ui.DestructiveButton(
              onPressed: () => _uninstall(installed),
              child: const Text('卸载插件'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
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
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(group.first.title),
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
            return SwitchListTile(
              secondary: const Icon(Icons.dashboard_outlined),
              title: const Text('校园卡片'),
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
