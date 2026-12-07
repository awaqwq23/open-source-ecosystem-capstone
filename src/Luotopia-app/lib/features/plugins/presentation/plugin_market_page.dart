import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:luotopia/core/motion/app_motion_widgets.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'plugin_icons.dart';
import '../domain/plugin_manifest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../application/plugin_manager.dart';
import '../application/plugin_market_providers.dart';
import '../data/plugin_market_service.dart';
import '../data/plugin_package.dart';
import '../domain/plugin_error.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class PluginMarketPage extends ConsumerStatefulWidget {
  const PluginMarketPage({
    super.key,
    this.onInstall,
    this.onConfigure,
    this.onFile,
    this.onUninstall,
    this.message,
    this.working = false,
  });
  final Future<void> Function(PluginPackage)? onInstall;
  final Future<void> Function(PluginSummary)? onConfigure;
  final VoidCallback? onFile;
  final Future<void> Function(PluginSummary)? onUninstall;
  final String? message;
  final bool working;
  @override
  ConsumerState<PluginMarketPage> createState() => _PluginMarketPageState();
}

class _PluginMarketPageState extends ConsumerState<PluginMarketPage> {
  static const _sections = ['发现', '已安装', '系统功能'];

  late final PluginMarketService _service;
  List<MarketPlugin> _remote = const [];
  final Map<String, MarketPlugin> _updates = {};
  final Map<String, PluginPackage> _packages = {};
  String _section = '发现';
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _service = ref.read(pluginMarketServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant PluginMarketPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final message = widget.message;
    if (message != null && message != oldWidget.message) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showMessage(message),
      );
    }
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

  Future<void> _refresh({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final manager = ref.read(pluginManagerProvider);
      final repos = <String, String>{
        PluginMarketService.defaultRepository: PluginMarketService.defaultRef,
      };
      for (final plugin in manager.list()) {
        final source = plugin.sourceRef;
        if (source != null) repos[source.repo] = source.ref;
      }
      final lists = <String, List<MarketPlugin>>{};
      for (final entry in repos.entries) {
        try {
          lists[entry.key] = await _service.listFunctionPlugins(
            repo: entry.key,
            ref: entry.value,
            refresh: force,
          );
        } on PluginException {
          if (entry.key == PluginMarketService.defaultRepository) rethrow;
        }
      }
      final updates = <String, MarketPlugin>{};
      for (final plugin in manager.list()) {
        final source = plugin.sourceRef;
        final manifest = plugin.manifest;
        if (source == null || manifest == null) continue;
        final latest = (lists[source.repo] ?? const <MarketPlugin>[])
            .where((entry) => entry.id == plugin.id)
            .firstOrNull;
        if (latest != null &&
            comparePluginVersions(latest.version, manifest.version) > 0) {
          updates[plugin.id] = latest;
        }
      }
      if (!mounted) return;
      setState(() {
        _remote =
            lists[PluginMarketService.defaultRepository] ??
            const <MarketPlugin>[];
        _updates
          ..clear()
          ..addAll(updates);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PluginException ? error.message : '无法读取插件仓库';
      });
    }
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } catch (e) {
      _showMessage(e is PluginException ? e.message : '操作失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install(MarketPlugin plugin) => _run(() async {
    final package = _packages[plugin.id] ?? await _service.fetchPackage(plugin);
    _packages[plugin.id] = package;
    if (!mounted) return;
    if (widget.onInstall == null) {
      Navigator.pop(context, package);
    } else {
      await widget.onInstall!(package);
    }
  });

  Future<void> _showMoreMenu(BuildContext context) {
    return ui.openSheet<void>(
      context: context,
      position: ui.OverlayPosition.bottom,
      builder: (sheetContext) => AppSheetEntrance(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '插件广场',
                style: Theme.of(
                  sheetContext,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(AppIcons.settingsOutlined),
                title: const Text('高级管理'),
                onTap: () {
                  ui.closeDrawer(sheetContext);
                  context.push('/market/manage');
                },
              ),
              ListTile(
                leading: const Icon(Icons.sync_outlined),
                title: const Text('用户数据备份与恢复'),
                onTap: () {
                  ui.closeDrawer(sheetContext);
                  context.push('/settings/data-updates');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _options(String id) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => Consumer(
        builder: (context, ref, _) {
          final theme = Theme.of(context);
          final manager = ref.watch(pluginManagerProvider);
          final plugin = manager.details(id);
          final update = _updates[id];
          final groups = <String, List<PluginContribution>>{};
          for (final c in plugin.contributions) {
            if (c.protected ||
                (plugin.script == null && c.nativeRoute == null)) {
              continue;
            }
            if (c.slot == ContributionSlot.settingsRow &&
                plugin.contributions.any(
                  (e) => e.slot != ContributionSlot.settingsRow,
                )) {
              continue;
            }
            groups.putIfAbsent(c.nativeRoute ?? c.viewId, () => []).add(c);
          }
          return AppSheetEntrance(
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      plugin.name,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (plugin.manifest != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        plugin.manifest!.description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (plugin.sourceRef != null) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        '来源：${plugin.sourceRef!.repo}/${plugin.sourceRef!.path}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('启用插件'),
                      value: plugin.enabled,
                      onChanged: (v) => _run(
                        () => manager.isRemoved(id)
                            ? manager.restoreBuiltin(id)
                            : manager.setEnabled(id, v),
                      ),
                    ),
                    for (final group in groups.values) ...[
                      if (groups.length > 1) Text(group.first.title),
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
                              group.where((c) => c.slot == slot).firstOrNull ??
                              group.first;
                          return SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            secondary: const Icon(Icons.dashboard_outlined),
                            title: const Text('校园卡片'),
                            value: active.isNotEmpty,
                            onChanged: !plugin.enabled
                                ? null
                                : (v) => _run(() async {
                                    if (v) {
                                      await manager.setPlacement(
                                        target.key,
                                        slot,
                                        true,
                                      );
                                    } else {
                                      for (final c in active) {
                                        await manager.setPlacement(
                                          c.key,
                                          slot,
                                          false,
                                        );
                                      }
                                    }
                                  }),
                          );
                        },
                      ),
                    ],
                    if (plugin.manifest?.config.isNotEmpty == true &&
                        widget.onConfigure != null) ...[
                      const SizedBox(height: 8),
                      ui.OutlineButton(
                        onPressed: () {
                          Navigator.pop(sheet);
                          widget.onConfigure!(plugin);
                        },
                        child: const Text('插件参数'),
                      ),
                    ],
                    if (update != null) ...[
                      const SizedBox(height: 8),
                      ui.PrimaryButton(
                        onPressed: widget.working
                            ? null
                            : () {
                                Navigator.pop(sheet);
                                _install(update);
                              },
                        child: Text('更新到 ${update.version}'),
                      ),
                    ],
                    if (widget.onUninstall != null &&
                        plugin.source == PluginSource.external) ...[
                      const SizedBox(height: 8),
                      ui.DestructiveButton(
                        onPressed: () {
                          Navigator.pop(sheet);
                          widget.onUninstall!(plugin);
                        },
                        child: const Text('卸载插件'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _marketTile({
    required String title,
    required String subtitle,
    required String action,
    required IconData icon,
    required bool highlight,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return ui.Card(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          child: Row(
            children: [
              SizedBox(
                width: 46,
                child: Icon(
                  icon,
                  size: 28,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                action,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: highlight
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                AppIcons.drillIn,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final manager = ref.watch(pluginManagerProvider);
    final installed = {for (final p in manager.list()) p.id: p};
    final standalone = widget.onInstall != null;
    final rows = <Widget>[];
    if (_section == '发现') {
      for (final plugin in _remote) {
        final current = installed[plugin.id];
        final currentVersion = current?.manifest?.version;
        final same =
            currentVersion != null &&
            comparePluginVersions(currentVersion, plugin.version) == 0;
        final update =
            currentVersion != null &&
            comparePluginVersions(plugin.version, currentVersion) > 0;
        rows.add(
          _marketTile(
            title: plugin.manifest.name,
            subtitle: 'v${plugin.version} · ${plugin.path}',
            action: same
                ? '管理插件'
                : current == null
                ? '安装'
                : update
                ? '更新到 ${plugin.version}'
                : '已安装 ${currentVersion ?? ''}',
            icon: pluginIcon(plugin.manifest.contributions.first.icon),
            highlight: !same,
            onTap: _busy || _loading || widget.working
                ? null
                : same
                ? () => _options(plugin.id)
                : () => _install(plugin),
          ),
        );
      }
    } else if (_section == '已安装') {
      for (final p in installed.values.where(
        (p) => p.source == PluginSource.external,
      )) {
        final update = _updates[p.id];
        rows.add(
          _marketTile(
            title: p.name,
            subtitle: p.sourceRef == null
                ? '本地文件 · v${p.manifest?.version ?? ''}'
                : '${p.sourceRef!.repo}/${p.sourceRef!.path} · v${p.manifest?.version ?? ''}',
            action: update != null
                ? '有可用更新 ${update.version}'
                : p.enabled
                ? '管理插件'
                : '已停用',
            icon: pluginIcon(p.contributions.first.icon),
            highlight: update != null || p.enabled,
            onTap: () => _options(p.id),
          ),
        );
      }
    } else {
      for (final p in installed.values.where(
        (p) =>
            p.source == PluginSource.system &&
            p.contributions.any(
              (c) =>
                  c.slot != ContributionSlot.settingsRow &&
                  (c.nativeRoute != null || p.script != null),
            ),
      )) {
        rows.add(
          _marketTile(
            title: p.name,
            subtitle: '系统功能',
            action: p.enabled ? '管理插件' : '已停用',
            icon: pluginIcon(p.contributions.first.icon),
            highlight: p.enabled,
            onTap: () => _options(p.id),
          ),
        );
      }
    }
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: '插件广场',
          trailing: [
            ui.Tooltip(
              tooltip: (context) => const Text('刷新仓库'),
              child: ui.IconButton.ghost(
                icon: const Icon(AppIcons.refresh),
                onPressed: _busy || _loading
                    ? null
                    : () => _refresh(force: true),
              ),
            ),
            if (widget.onFile != null)
              ui.Tooltip(
                tooltip: (context) => const Text('导入插件文件'),
                child: ui.IconButton.ghost(
                  icon: const Icon(AppIcons.import),
                  onPressed: widget.working ? null : widget.onFile,
                ),
              ),
            if (standalone)
              ui.Tooltip(
                tooltip: (context) => const Text('更多管理操作'),
                child: ui.IconButton.ghost(
                  icon: const Icon(AppIcons.moreActions),
                  onPressed: () => _showMoreMenu(context),
                ),
              ),
          ],
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (standalone) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ui.Tabs(
                index: _sections.indexOf(_section),
                onChanged: (index) =>
                    setState(() => _section = _sections[index]),
                expand: true,
                children: [
                  for (final section in _sections)
                    ui.TabItem(child: Text(section)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(
                '来源：${PluginMarketService.defaultRepository}（直接读取仓库中的插件目录）',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            ui.Card(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '无法读取插件仓库',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _error!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ui.OutlineButton(
                    onPressed: _busy || _loading ? null : _refresh,
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: ui.CircularProgressIndicator()),
            ),
          if (!_loading && rows.isEmpty && _error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  _section == '发现'
                      ? '仓库中没有可安装的插件。'
                      : _section == '已安装'
                      ? '还没有安装插件，去「发现」选一个吧。'
                      : '暂无系统功能',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          for (final row in rows)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: row),
        ],
      ),
    );
  }
}
