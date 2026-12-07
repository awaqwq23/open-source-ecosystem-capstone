import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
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
  int _section = 0;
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

  Widget _menu(BuildContext context) {
    final canImport = widget.onFile != null;
    return PopupMenuButton<int>(
      tooltip: '更多',
      icon: const Icon(Icons.more_vert, size: 20),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 0,
          height: 44,
          enabled: canImport && !widget.working,
          child: const Row(
            children: [
              Icon(AppIcons.import, size: 20),
              SizedBox(width: 12),
              Text('导入本地插件'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 1,
          height: 44,
          child: Row(
            children: [
              Icon(Icons.source_outlined, size: 20),
              SizedBox(width: 12),
              Text('仓库源选择'),
            ],
          ),
        ),
      ],
      onSelected: (value) {
        if (value == 0) {
          widget.onFile?.call();
        } else {
          context.push('/market/sources');
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ref.listen(pluginMarketRepoSourcesProvider, (_, _) => _refresh());
    final sources = ref.watch(pluginMarketRepoSourcesProvider);
    final manager = ref.watch(pluginManagerProvider);
    final installed = {for (final p in manager.list()) p.id: p};
    final rows = <Widget>[];
    if (_section == 0) {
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
          _MarketRow(
            title: plugin.manifest.name,
            version: plugin.version,
            description: plugin.manifest.description,
            icon: pluginIcon(entry.icon),
            accent: pluginColor(entry.color, theme.brightness),
            status: status,
            onTap: _loading || widget.working
                ? null
                : () => _openDetail(pluginId: plugin.id, marketPlugin: plugin),
          ),
        );
      }
    } else if (_section == 1) {
      for (final p in installed.values.where(
        (p) => p.source == PluginSource.external,
      )) {
        final update = _availableUpdate(p);
        final entry = p.contributions.first;
        rows.add(
          _MarketRow(
            title: p.name,
            version: _displayVersion(p),
            description: p.manifest?.description ?? '',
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
          _MarketRow(
            title: p.name,
            version: p.manifest?.version ?? '',
            description: p.manifest?.description ?? '',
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
          title: '插件广场',
          trailing: [
            ui.IconButton.ghost(
              icon: const Icon(AppIcons.refresh, size: 20),
              onPressed: _loading ? null : () => _refresh(force: true),
            ),
            _menu(context),
          ],
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ui.TabList(
            index: _section,
            onChanged: (index) => setState(() => _section = index),
            children: [
              for (final section in _sections)
                ui.TabChildWidget(
                  child: Text(
                    section,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Column(
                      children: [
                        Text(
                          '无法读取插件仓库',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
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
                ],
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: ui.CircularProgressIndicator()),
                  ),
                if (!_loading && rows.isEmpty && _error == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        _section == 0
                            ? sources.selected.isEmpty
                                  ? '未选择任何仓库，请在「仓库源选择」中勾选。'
                                  : '仓库中没有可安装的插件。'
                            : _section == 1
                            ? '还没有安装插件，去「发现」选一个吧。'
                            : '暂无系统功能',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                for (var index = 0; index < rows.length; index++) ...[
                  rows[index],
                  if (index != rows.length - 1)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.45,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _PluginStatus { notInstalled, installed, update, disabled, removed }

class _MarketRow extends StatelessWidget {
  const _MarketRow({
    required this.title,
    required this.version,
    required this.description,
    required this.icon,
    required this.accent,
    required this.status,
    required this.onTap,
  });

  final String title;
  final String version;
  final String description;
  final IconData icon;
  final Color accent;
  final _PluginStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = [
      if (version.isNotEmpty) 'v$version',
      if (description.isNotEmpty) description,
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 24, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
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
                ],
              ),
            ),
            const SizedBox(width: 8),
            _StatusChip(status),
            const SizedBox(width: 2),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: colors.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);

  final _PluginStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const amber = Color(0xFFD97706);
    final (label, foreground, background) = switch (status) {
      _PluginStatus.notInstalled => (
        '未安装',
        colors.onSurfaceVariant,
        colors.onSurfaceVariant.withValues(alpha: 0.08),
      ),
      _PluginStatus.installed => (
        '已安装',
        colors.primary,
        colors.primary.withValues(alpha: 0.10),
      ),
      _PluginStatus.update => (
        '待更新',
        amber,
        amber.withValues(alpha: 0.12),
      ),
      _PluginStatus.disabled => (
        '未启用',
        colors.onSurfaceVariant,
        colors.onSurfaceVariant.withValues(alpha: 0.08),
      ),
      _PluginStatus.removed => (
        '已移除',
        colors.onSurfaceVariant,
        colors.onSurfaceVariant.withValues(alpha: 0.08),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }
}
