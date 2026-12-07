import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'plugin_labels.dart';
import 'plugin_icons.dart';
import '../domain/plugin_manifest.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../application/plugin_manager.dart';
import '../data/plugin_market_service.dart';
import '../data/plugin_package.dart';
import '../domain/plugin_error.dart';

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
  final _repository = TextEditingController();
  final _service = PluginMarketService();
  final List<PluginPackage> _local = [];
  List<String> _catalogue = [];
  List<PluginMarketAsset> _assets = [];
  final Map<String, PluginPackage> _previews = {};
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _run(() async {
      final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
      final paths =
          assets
              .listAssets()
              .where(
                (p) =>
                    p.startsWith('assets/market/') && p.endsWith('.luoplugin'),
              )
              .toList()
            ..sort();
      for (final path in paths) {
        final bytes = await rootBundle.load(path);
        final package = PluginPackage.decode(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
        if (!mounted) return;
        _local.add(package);
      }
    });
  }

  @override
  void dispose() {
    _repository.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await task();
    } catch (e) {
      if (mounted) _message = e is PluginException ? e.toString() : '操作失败，请重试';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search() => _run(() async {
    _assets = [];
    _previews.clear();
    final assets = await _service.discover(_repository.text);
    if (!mounted) return;
    _assets = assets;
    if (assets.isEmpty) _message = '最近 20 个正式发布中没有 .luoplugin 文件';
  });

  String _section = '发现';

  void _install(PluginPackage package) {
    if (widget.onInstall == null) {
      Navigator.pop(context, package);
    } else {
      widget.onInstall!(package);
    }
  }

  PluginPackage? _availableUpdate(PluginSummary plugin) {
    final current = plugin.manifest?.version;
    if (current == null) return null;
    int compare(String left, String right) {
      final a = left.split('.').map(int.parse).toList(),
          b = right.split('.').map(int.parse).toList();
      for (var i = 0; i < 3; i++) {
        final diff = a[i].compareTo(b[i]);
        if (diff != 0) return diff;
      }
      return 0;
    }

    final candidates =
        [..._local, ..._previews.values]
            .where(
              (p) =>
                  p.manifest.id == plugin.id &&
                  compare(p.manifest.version, current) > 0,
            )
            .toList()
          ..sort((a, b) => compare(b.manifest.version, a.manifest.version));
    return candidates.firstOrNull;
  }

  Future<void> _options(String id) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => Consumer(
        builder: (context, ref, _) {
          final manager = ref.watch(pluginManagerProvider);
          final plugin = manager.details(id);
          final update = _availableUpdate(plugin);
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
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    plugin.name,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (plugin.manifest != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(plugin.manifest!.description),
                    ),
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
                    for (final slot in [
                      ContributionSlot.campusCard,
                      ContributionSlot.navigation,
                    ])
                      Builder(
                        builder: (context) {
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
                            secondary: Icon(
                              slot == ContributionSlot.navigation
                                  ? Icons.space_dashboard_outlined
                                  : Icons.dashboard_outlined,
                            ),
                            title: Text(
                              slot == ContributionSlot.navigation
                                  ? '底部栏'
                                  : '校园卡片',
                            ),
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
                      widget.onConfigure != null)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.tune),
                      label: const Text('插件参数'),
                      onPressed: () {
                        Navigator.pop(sheet);
                        widget.onConfigure!(plugin);
                      },
                    ),
                  if (update != null)
                    FilledButton.icon(
                      icon: const Icon(Icons.system_update_alt),
                      label: Text('更新到 ${update.manifest.version}'),
                      onPressed: widget.working
                          ? null
                          : () {
                              Navigator.pop(sheet);
                              _install(update);
                            },
                    ),
                  if (widget.onUninstall != null &&
                      plugin.source == PluginSource.external)
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('卸载插件'),
                      onPressed: () {
                        Navigator.pop(sheet);
                        widget.onUninstall!(plugin);
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _card(
    String title,
    String description,
    PluginContribution entry,
    String action,
    VoidCallback? tap,
  ) {
    final theme = Theme.of(context);
    final accent = pluginColor(entry.color);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(pluginIcon(entry.icon), color: accent),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text(
                action,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(pluginManagerProvider);
    final installed = {for (final p in manager.list()) p.id: p};
    final standalone = widget.onInstall != null;
    final cards = <Widget>[];
    if (_section == '发现') {
      for (final package in _local) {
        final m = package.manifest;
        final p = installed[m.id];
        if (standalone && p != null) continue;
        final same = p?.digest == package.digest;
        cards.add(
          _card(
            m.name,
            m.description,
            m.contributions.first,
            same
                ? (standalone ? '管理插件' : '已安装')
                : p == null
                ? '预览并授权安装'
                : '查看更新',
            _busy || widget.working
                ? null
                : same
                ? (standalone ? () => _options(m.id) : null)
                : () => _install(package),
          ),
        );
      }
    } else {
      for (final p in installed.values.where(
        (p) => _section == '已安装'
            ? p.source == PluginSource.external
            : p.source == PluginSource.system &&
                  p.contributions.any(
                    (c) =>
                        c.slot != ContributionSlot.settingsRow &&
                        (c.nativeRoute != null || p.script != null),
                  ),
      )) {
        cards.add(
          _card(
            p.name,
            p.manifest?.description ?? p.name,
            p.contributions.first,
            _availableUpdate(p) != null
                ? '有可用更新'
                : p.enabled
                ? '管理插件'
                : '已停用',
            () => _options(p.id),
          ),
        );
      }
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !standalone,
        title: Text(standalone ? '插件广场' : '插件市场'),
        actions: [
          if (standalone)
            PopupMenuButton<String>(
              tooltip: '更多管理操作',
              onSelected: (path) => context.push(path),
              itemBuilder: (_) => const [
                PopupMenuItem(value: '/market/manage', child: Text('高级管理')),
                PopupMenuItem(
                  value: '/settings/data-updates',
                  child: Text('用户数据备份与恢复'),
                ),
              ],
            ),
          if (widget.onFile != null)
            IconButton(
              onPressed: widget.working ? null : widget.onFile,
              tooltip: '导入插件文件',
              icon: const Icon(Icons.file_open_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (standalone)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final section in ['发现', '已安装', '系统功能'])
                    ChoiceChip(
                      label: Text(section),
                      selected: _section == section,
                      onSelected: (_) => setState(() => _section = section),
                    ),
                ],
              ),
            ),
          if (widget.message != null) Text(widget.message!),
          if (cards.isEmpty && !_busy)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                _section == '发现'
                    ? '当前没有待安装的推荐插件，可展开下方在线目录继续查找。'
                    : _section == '已安装'
                    ? '还没有安装插件，去「发现」选一个吧。'
                    : '暂无系统功能',
              ),
            ),
          LayoutBuilder(
            builder: (context, box) {
              final columns = (box.maxWidth / 162).floor().clamp(1, 4);
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final card in cards)
                    SizedBox(
                      width: (box.maxWidth - 12 * (columns - 1)) / columns,
                      child: card,
                    ),
                ],
              );
            },
          ),
          if (_section == '发现')
            ExpansionTile(
              title: const Text('在线插件目录'),
              children: [
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          _catalogue = await _service.catalogue();
                          if (_catalogue.isEmpty) {
                            _message = '暂无公开目录结果，可填写仓库查找。';
                          }
                        }),
                  child: const Text('浏览 GitHub 在线目录'),
                ),
                const Text(
                  '浏览标记 luotopia-plugin 的 GitHub 仓库，或填写 owner/repo。第三方资源未经审核，下载预览后仍需确认权限。',
                ),
                for (final repo in _catalogue)
                  ListTile(
                    title: Text(repo),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy
                        ? null
                        : () {
                            _repository.text = repo;
                            _search();
                          },
                  ),
                TextField(
                  controller: _repository,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'GitHub owner/repo',
                  ),
                  onSubmitted: (_) => _search(),
                ),
                FilledButton(
                  onPressed: _busy ? null : _search,
                  child: const Text('查找发布插件'),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_message != null) Text(_message!),
                for (final asset in _assets.where(
                  (a) =>
                      !standalone ||
                      !installed.containsKey(
                        _previews[a.url.toString()]?.manifest.id,
                      ),
                ))
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Builder(
                        builder: (context) {
                          final package = _previews[asset.url.toString()];
                          final installed = package == null
                              ? null
                              : manager
                                    .list()
                                    .where((p) => p.id == package.manifest.id)
                                    .firstOrNull;
                          final same =
                              package != null &&
                              installed?.digest == package.digest &&
                              installed?.manifest?.version ==
                                  package.manifest.version;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(asset.name),
                              Text('发布：${asset.release} · ${asset.size} 字节'),
                              if (package != null) ...[
                                Text(
                                  '${package.manifest.name} ${package.manifest.version}',
                                ),
                                Text(package.manifest.description),
                                Text(
                                  installed == null
                                      ? '未安装'
                                      : '已安装 ${installed.manifest?.version ?? ""} · ${installed.enabled ? "已启用" : "已停用"}',
                                ),
                                Text(
                                  '申请权限：${package.manifest.permissions.isEmpty ? "无" : package.manifest.permissions.map(pluginPermissionLabel).join("、")}',
                                ),
                                if (package.manifest.networkHosts.isNotEmpty)
                                  Text(
                                    '网站：${package.manifest.networkHosts.join("、")}',
                                  ),
                                SelectableText('SHA-256：${package.digest}'),
                                const Text('摘要不能证明作者身份。请核实来源。'),
                              ],
                              TextButton(
                                onPressed: _busy || same
                                    ? null
                                    : () {
                                        if (package != null) {
                                          _install(package);
                                          return;
                                        }
                                        _run(() async {
                                          final preview = await _service
                                              .download(asset);
                                          if (mounted) {
                                            _previews[asset.url.toString()] =
                                                preview;
                                            if (standalone &&
                                                manager.list().any(
                                                  (p) =>
                                                      p.id ==
                                                      preview.manifest.id,
                                                )) {
                                              _message =
                                                  '这个插件已安装，请到「已安装」查看和更新。';
                                            }
                                          }
                                        });
                                      },
                                child: Text(
                                  package == null
                                      ? '下载并预览'
                                      : same
                                      ? '已安装'
                                      : '查看授权并安装 / 更新',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          if (_section != '发现' && _message != null) Text(_message!),
        ],
      ),
    );
  }
}
