import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:luotopia/core/motion/app_motion_widgets.dart';
import 'package:luotopia/core/motion/app_route_transitions.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'plugin_detail_page.dart';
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
  final Map<String, MarketPlugin> _latest = {};
  String _section = '发现';
  String? _error;
  bool _loading = true;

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
    ui.showToast(
      context: context,
      builder: (context, overlay) => ui.Alert(title: Text(message)),
      location: ui.ToastLocation.bottomCenter,
      entryDuration: const Duration(milliseconds: 160),
      showDuration: const Duration(seconds: 2),
    );
  }

  Future<void> _refresh({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final manager = ref.read(pluginManagerProvider);
      final selected = ref
          .read(pluginMarketRepoSourcesProvider)
          .selected
          .toList();
      if (selected.isEmpty) {
        if (!mounted) return;
        setState(() {
          _remote = const [];
          _latest.clear();
          _loading = false;
        });
        return;
      }
      final failed = <String>[];
      final lists = <String, List<MarketPlugin>>{};
      for (final repo in selected) {
        try {
          lists[repo] = await _service.listFunctionPlugins(
            repo: repo,
            ref: PluginMarketService.defaultRef,
            refresh: force,
          );
        } on PluginException {
          failed.add(repo);
        }
      }
      if (lists.isEmpty) {
        throw PluginException(
          'REPOSITORY_UNAVAILABLE',
          '无法读取插件仓库：${failed.join('、')}',
        );
      }
      final merged = <String, MarketPlugin>{};
      for (final repo in selected) {
        for (final plugin in lists[repo] ?? const <MarketPlugin>[]) {
          final existing = merged[plugin.id];
          if (existing == null ||
              comparePluginVersions(plugin.version, existing.version) > 0) {
            merged[plugin.id] = plugin;
          }
        }
      }
      final latestById = <String, MarketPlugin>{};
      for (final plugin in manager.list()) {
        final source = plugin.sourceRef;
        final manifest = plugin.manifest;
        if (source == null || manifest == null) continue;
        final latest = (lists[source.repo] ?? const <MarketPlugin>[])
            .where((entry) => entry.id == plugin.id)
            .firstOrNull;
        if (latest != null) latestById[plugin.id] = latest;
      }
      if (!mounted) return;
      setState(() {
        _remote = merged.values.toList();
        _latest
          ..clear()
          ..addAll(latestById);
        _loading = false;
      });
      if (failed.isNotEmpty) {
        _showMessage('部分仓库读取失败：${failed.join('、')}');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PluginException ? error.message : '无法读取插件仓库';
      });
    }
  }

  MarketPlugin? _availableUpdate(PluginSummary plugin) {
    final latest = _latest[plugin.id];
    final current = plugin.manifest?.version;
    if (latest == null || current == null) return null;
    return comparePluginVersions(latest.version, current) > 0 ? latest : null;
  }

  String _displayVersion(PluginSummary plugin) {
    final remote = _latest[plugin.id]?.version;
    final local = plugin.manifest?.version;
    if (remote == null) return local ?? '';
    if (local == null) return remote;
    return comparePluginVersions(remote, local) >= 0 ? remote : local;
  }

  Future<void> _openDetail({
    required String pluginId,
    MarketPlugin? marketPlugin,
    MarketPlugin? update,
  }) async {
    final package = await Navigator.of(context).push<PluginPackage>(
      AppRouteTransitions.sharedAxisRoute<PluginPackage>(
        context,
        PluginDetailPage(
          pluginId: pluginId,
          marketPlugin: marketPlugin,
          update: update,
          onConfigure: widget.onConfigure,
          onUninstall: widget.onUninstall,
        ),
      ),
    );
    if (!mounted || package == null) return;
    if (widget.onInstall == null) {
      Navigator.pop(context, package);
    } else {
      await widget.onInstall!(package);
    }
  }

  Future<void> _showMenu(BuildContext context) {
    final standalone = widget.onInstall != null;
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
              if (standalone) ...[
                RadioGroup<String>(
                  groupValue: _section,
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _section = value);
                    ui.closeDrawer(sheetContext);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ..._sections.map(
                        (section) => RadioListTile<String>(
                          value: section,
                          title: Text(section),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 8),
              ],
              ListTile(
                leading: const Icon(AppIcons.refresh),
                title: const Text('刷新仓库'),
                enabled: !_loading,
                onTap: () {
                  ui.closeDrawer(sheetContext);
                  _refresh(force: true);
                },
              ),
              if (widget.onFile != null)
                ListTile(
                  leading: const Icon(AppIcons.import),
                  title: const Text('导入插件文件'),
                  enabled: !widget.working,
                  onTap: () {
                    ui.closeDrawer(sheetContext);
                    widget.onFile!();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.source_outlined),
                title: const Text('仓库源选择'),
                onTap: () {
                  ui.closeDrawer(sheetContext);
                  context.push('/market/sources');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _marketRow({
    required String title,
    required String version,
    required IconData icon,
    required Color accent,
    required _PluginStatus status,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final titleFontSize = theme.textTheme.titleMedium?.fontSize ?? 16;
    final cardColor = Color.alphaBlend(
      theme.colorScheme.surfaceContainerLow.withValues(alpha: 0.62),
      theme.colorScheme.surface,
    );
    return SizedBox(
      height: 62,
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(4),
            child: Ink(
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Icon(icon, size: 24, color: accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        version.isEmpty ? title : '$title v$version',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        strutStyle: StrutStyle(
                          fontSize: titleFontSize,
                          height: 1,
                          forceStrutHeight: true,
                        ),
                        textHeightBehavior: const TextHeightBehavior(
                          applyHeightToFirstAscent: false,
                          applyHeightToLastDescent: false,
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                          height: 1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _StatusBadge(status),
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
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ref.listen(pluginMarketRepoSourcesProvider, (_, _) => _refresh());
    final sources = ref.watch(pluginMarketRepoSourcesProvider);
    final manager = ref.watch(pluginManagerProvider);
    final installed = {for (final p in manager.list()) p.id: p};
    final standalone = widget.onInstall != null;
    final rows = <Widget>[];
    if (_section == '发现') {
      for (final plugin in _remote) {
        final entry = plugin.manifest.contributions.first;
        final current = installed[plugin.id];
        final currentVersion = current?.manifest?.version;
        final _PluginStatus status;
        if (current == null) {
          status = _PluginStatus.notInstalled;
        } else if (currentVersion != null &&
            comparePluginVersions(plugin.version, currentVersion) > 0) {
          status = _PluginStatus.update;
        } else if (!current.enabled) {
          status = _PluginStatus.disabled;
        } else {
          status = _PluginStatus.installed;
        }
        rows.add(
          _marketRow(
            title: plugin.manifest.name,
            version: plugin.version,
            icon: pluginIcon(entry.icon),
            accent: pluginColor(entry.color, theme.brightness),
            status: status,
            onTap: _loading || widget.working
                ? null
                : () => _openDetail(pluginId: plugin.id, marketPlugin: plugin),
          ),
        );
      }
    } else if (_section == '已安装') {
      for (final p in installed.values.where(
        (p) => p.source == PluginSource.external,
      )) {
        final update = _availableUpdate(p);
        final entry = p.contributions.first;
        rows.add(
          _marketRow(
            title: p.name,
            version: _displayVersion(p),
            icon: pluginIcon(entry.icon),
            accent: pluginColor(entry.color, theme.brightness),
            status: update != null
                ? _PluginStatus.update
                : p.enabled
                ? _PluginStatus.installed
                : _PluginStatus.disabled,
            onTap: () => _openDetail(pluginId: p.id, update: update),
          ),
        );
      }
    } else {
      for (final p in installed.values.where(
        (p) =>
            p.source == PluginSource.system &&
            p.contributions.any(
              (c) => c.nativeRoute != null || p.script != null,
            ),
      )) {
        final entry = p.contributions.first;
        rows.add(
          _marketRow(
            title: p.name,
            version: p.manifest?.version ?? '',
            icon: pluginIcon(entry.icon),
            accent: pluginColor(entry.color, theme.brightness),
            status: manager.isRemoved(p.id)
                ? _PluginStatus.removed
                : p.enabled
                ? _PluginStatus.installed
                : _PluginStatus.disabled,
            onTap: () => _openDetail(pluginId: p.id),
          ),
        );
      }
    }
    return ui.Scaffold(
      headers: [
        buildSecondaryAppBar(
          context,
          title: standalone ? _section : '插件广场',
          trailing: [
            Builder(
              builder: (buttonContext) => ui.Tooltip(
                tooltip: (context) => const Text('插件广场菜单'),
                child: ui.IconButton.ghost(
                  icon: const Icon(AppIcons.openListTabs),
                  onPressed: () => _showMenu(buttonContext),
                ),
              ),
            ),
          ],
        ),
      ],
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.colorScheme.surface,
              theme.colorScheme.surfaceContainerLowest,
            ],
          ),
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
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
                      onPressed: _loading ? null : _refresh,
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
                        ? sources.selected.isEmpty
                              ? '未选择任何仓库，请在「仓库源选择」中勾选。'
                              : '仓库中没有可安装的插件。'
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
            ...rows,
          ],
        ),
      ),
    );
  }
}

enum _PluginStatus { notInstalled, installed, update, disabled, removed }

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);

  final _PluginStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, color, label) = switch (status) {
      _PluginStatus.notInstalled => (
        Icons.download_outlined,
        theme.colorScheme.onSurfaceVariant,
        '未下载',
      ),
      _PluginStatus.installed => (
        Icons.check_circle_outline,
        theme.colorScheme.primary,
        '已下载',
      ),
      _PluginStatus.update => (
        Icons.system_update_alt,
        theme.colorScheme.primary,
        '待更新',
      ),
      _PluginStatus.disabled => (
        Icons.pause_circle_outline,
        theme.colorScheme.onSurfaceVariant,
        '未启用',
      ),
      _PluginStatus.removed => (
        Icons.remove_circle_outline,
        theme.colorScheme.onSurfaceVariant,
        '已移除',
      ),
    };
    return ui.Tooltip(
      tooltip: (context) => Text(label),
      child: Icon(icon, size: 18, color: color),
    );
  }
}
