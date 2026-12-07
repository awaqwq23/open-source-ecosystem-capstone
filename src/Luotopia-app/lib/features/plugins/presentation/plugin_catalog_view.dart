import 'package:flutter/material.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

/// Searchable, filterable directory rendered by the host. Search and filter
/// state stays local; only row taps reach the plugin.
class PluginCatalogView extends StatefulWidget {
  const PluginCatalogView({
    super.key,
    required this.node,
    required this.onItemAction,
    this.busy = false,
    this.fill = false,
  });

  final Map<String, dynamic> node;
  final Future<void> Function(String actionId, String itemId) onItemAction;
  final bool busy;
  final bool fill;

  @override
  State<PluginCatalogView> createState() => _PluginCatalogViewState();
}

class _PluginCatalogViewState extends State<PluginCatalogView> {
  late _CatalogData _data;
  late final TextEditingController _search;
  final _selected = <String, Set<String>>{};

  @override
  void initState() {
    super.initState();
    _data = _CatalogData.parse(widget.node);
    _search = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant PluginCatalogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.node, widget.node)) {
      _data = _CatalogData.parse(widget.node);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_CatalogItem> get _visibleItems {
    final query = _search.text.trim().toLowerCase();
    return _data.items.where((item) {
      if (query.isNotEmpty) {
        final haystack =
            '${item.title} ${item.subtitle} ${item.meta} ${item.tag} '
                    '${item.keywords}'
                .toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      for (final entry in _selected.entries) {
        if (entry.value.isEmpty) continue;
        final values = item.facets[entry.key];
        if (values == null || !values.any(entry.value.contains)) return false;
      }
      return true;
    }).toList();
  }

  void _toggleFacet(_Facet facet, String value) {
    setState(() {
      final selected = _selected.putIfAbsent(facet.id, () => <String>{});
      if (facet.multi) {
        if (!selected.add(value)) selected.remove(value);
      } else if (selected.contains(value)) {
        selected.clear();
      } else {
        selected
          ..clear()
          ..add(value);
      }
    });
  }

  Future<void> _open(_CatalogItem item) async {
    if (widget.busy) return;
    final actionId = item.actionId;
    if (actionId == null) return;
    await widget.onItemAction(actionId, item.id);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final items = _visibleItems;
    final header = <Widget>[
      if (_data.caption.isNotEmpty) ...[
        Text(
          _data.caption,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 10),
      ],
      ui.TextField(
        controller: _search,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        hintText: _data.searchPlaceholder,
        features: [
          const ui.InputLeadingFeature(Icon(Icons.search, size: 16)),
          if (_search.text.isNotEmpty)
            ui.InputTrailingFeature(
              ui.IconButton.ghost(
                onPressed: () {
                  _search.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.close, size: 16),
              ),
            ),
        ],
      ),
      for (final facet in _data.facets) ...[
        const SizedBox(height: 12),
        Text(
          facet.label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final option in facet.options)
              FilterChip(
                label: Text(option.label),
                selected:
                    _selected[facet.id]?.contains(option.value) ?? false,
                onSelected: widget.busy
                    ? null
                    : (_) => _toggleFacet(facet, option.value),
              ),
          ],
        ),
      ],
      const SizedBox(height: 14),
    ];
    final empty = Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Text(
          _data.emptyText,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.mutedForeground,
          ),
        ),
      ),
    );
    if (widget.fill) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...header,
          Expanded(
            child: items.isEmpty
                ? empty
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _CatalogRow(
                          item: item,
                          onTap: widget.busy ? null : () => _open(item),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...header,
        if (items.isEmpty)
          empty
        else
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _CatalogRow(
                item: item,
                onTap: widget.busy ? null : () => _open(item),
              ),
            ),
      ],
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({required this.item, required this.onTap});

  final _CatalogItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return ui.Card(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CatalogAvatar(item: item, colors: colors, theme: theme),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.foreground,
                            ),
                          ),
                        ),
                        if (item.tag.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              item.tag,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                    ],
                    if (item.meta.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.meta,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: colors.mutedForeground,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CatalogAvatar extends StatelessWidget {
  const _CatalogAvatar({
    required this.item,
    required this.colors,
    required this.theme,
  });

  final _CatalogItem item;
  final ui.ColorScheme colors;
  final ThemeData theme;

  String get _initial {
    var name = item.title.replaceFirst(RegExp(r'^(武汉大学|武大)\s*'), '');
    if (name.isEmpty) name = item.title;
    final runes = name.runes;
    return runes.isEmpty ? '餐' : String.fromCharCodes([runes.first]);
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Text(
          _initial,
          maxLines: 1,
          style: TextStyle(
            fontSize: 18,
            height: 1,
            fontWeight: FontWeight.w800,
            color: colors.primary,
          ),
        ),
      ),
    );
    final image = item.image;
    if (image == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        image,
        width: 42,
        height: 42,
        fit: BoxFit.cover,
        cacheWidth: 120,
        cacheHeight: 120,
        errorBuilder: (_, _, _) => fallback,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
            wasSynchronouslyLoaded || frame != null ? child : fallback,
      ),
    );
  }
}

class _FacetOption {
  const _FacetOption(this.value, this.label);
  final String value, label;
}

class _Facet {
  const _Facet({
    required this.id,
    required this.label,
    required this.options,
    required this.multi,
  });

  final String id, label;
  final List<_FacetOption> options;
  final bool multi;
}

class _CatalogItem {
  const _CatalogItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.tag,
    required this.keywords,
    required this.facets,
    required this.actionId,
    required this.image,
  });

  final String id, title, subtitle, meta, tag, keywords;
  final Map<String, Set<String>> facets;
  final String? actionId, image;
}

class _CatalogData {
  const _CatalogData({
    required this.caption,
    required this.searchPlaceholder,
    required this.emptyText,
    required this.facets,
    required this.items,
  });

  final String caption, searchPlaceholder, emptyText;
  final List<_Facet> facets;
  final List<_CatalogItem> items;

  static _CatalogData parse(Map<String, dynamic> node) {
    final rawFacets = node['filters'] as List? ?? const [];
    final facets = <_Facet>[
      for (final raw in rawFacets)
        _Facet(
          id: raw['id'] as String,
          label: raw['label'] as String,
          multi: raw['multi'] as bool? ?? true,
          options: [
            for (final option in raw['options'] as List)
              _FacetOption(
                option['value'] as String,
                option['label'] as String,
              ),
          ],
        ),
    ];
    final rawItems = node['items'] as List;
    final items = <_CatalogItem>[
      for (final raw in rawItems)
        _CatalogItem(
          id: raw['id'] as String,
          title: raw['title'] as String,
          subtitle: raw['subtitle'] as String? ?? '',
          meta: raw['meta'] as String? ?? '',
          tag: raw['tag'] as String? ?? '',
          keywords: raw['keywords'] as String? ?? '',
          actionId: raw['actionId'] as String?,
          image: raw['image'] as String?,
          facets: {
            for (final entry
                in (raw['facets'] as Map<String, dynamic>? ?? const {})
                    .entries)
              entry.key: entry.value is List
                  ? Set<String>.from(entry.value as List)
                  : {entry.value as String},
          },
        ),
    ];
    return _CatalogData(
      caption: node['caption'] as String? ?? '',
      searchPlaceholder:
          node['searchPlaceholder'] as String? ?? '搜索',
      emptyText: node['emptyText'] as String? ?? '没有匹配的条目',
      facets: facets,
      items: items,
    );
  }
}
