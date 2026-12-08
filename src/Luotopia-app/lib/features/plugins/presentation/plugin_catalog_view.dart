import 'package:flutter/material.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

import 'plugin_appearance.dart';
import 'plugin_image.dart';

/// Searchable, filterable directory rendered by the host. Search and filter
/// state stays local; only row taps reach the plugin.
class PluginCatalogView extends StatefulWidget {
  const PluginCatalogView({
    super.key,
    required this.node,
    required this.onItemAction,
    this.busy = false,
    this.fill = false,
    this.appearance = const PluginAppearance(
      id: 'plain',
      accent: Color(0xFF6B7280),
    ),
  });

  final Map<String, dynamic> node;
  final Future<void> Function(String actionId, String itemId) onItemAction;
  final bool busy;
  final bool fill;
  final PluginAppearance appearance;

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

  Widget _header(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_data.caption.isNotEmpty) ...[
          Text(
            _data.caption,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: colors.mutedForeground,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (_data.search)
          ui.TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            hintText: _data.searchPlaceholder,
            filled: true,
            borderRadius: BorderRadius.circular(10),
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
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final option in facet.options)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ui.Chip(
                      onPressed: widget.busy
                          ? null
                          : () => _toggleFacet(facet, option.value),
                      style:
                          (_selected[facet.id]?.contains(option.value) ??
                              false)
                          ? ui.ButtonVariance.primary
                          : ui.ButtonVariance.secondary,
                      child: Text(
                        option.label,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _row(BuildContext context, _CatalogItem item) {
    return _CatalogRow(
      item: item,
      selected: _data.selectedId == item.id,
      appearance: widget.appearance,
      variant: _data.variant,
      imageSize: _data.imageSize,
      onTap: widget.busy ? null : () => _open(item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final items = _visibleItems;
    final header = _header(context);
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
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: colors.border.withValues(alpha: 0.45),
    );
    if (widget.fill) {
      const horizontal = 16.0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: horizontal),
            child: header,
          ),
          Expanded(
            child: items.isEmpty
                ? empty
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      horizontal,
                      0,
                      horizontal,
                      12,
                    ),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => divider,
                    itemBuilder: (context, index) =>
                        _row(context, items[index]),
                  ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (items.isEmpty)
          empty
        else
          for (var index = 0; index < items.length; index++) ...[
            _row(context, items[index]),
            if (index != items.length - 1) divider,
          ],
      ],
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.item,
    required this.onTap,
    this.selected = false,
    this.appearance = const PluginAppearance(
      id: 'plain',
      accent: Color(0xFF6B7280),
    ),
    this.variant = 'plain',
    this.imageSize = 44,
  });

  final _CatalogItem item;
  final VoidCallback? onTap;
  final bool selected;
  final PluginAppearance appearance;
  final String variant;
  final double imageSize;

  @override
  Widget build(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final image = item.image;
    return InkWell(
      onTap: onTap,
      child: Container(
        color: selected ? colors.primary.withValues(alpha: 0.06) : null,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (image != null || variant == 'photo') ...[
              _CatalogAvatar(
                item: item,
                colors: colors,
                size: imageSize,
                radius: variant == 'photo' ? 12 : 10,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: variant == 'photo' ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (theme.textTheme.bodyMedium ??
                                      const TextStyle())
                                  .copyWith(
                                    fontSize: variant == 'editorial'
                                        ? 16.5
                                        : 15,
                                    fontWeight: FontWeight.w600,
                                    color: colors.foreground,
                                    height: 1.35,
                                    fontFamily: variant == 'editorial'
                                        ? 'serif'
                                        : null,
                                    fontFamilyFallback:
                                        variant == 'editorial'
                                        ? const [
                                            'Noto Serif CJK SC',
                                            'Noto Serif SC',
                                            'Songti SC',
                                            'serif',
                                          ]
                                        : null,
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
                            color: variant == 'editorial'
                                ? Colors.transparent
                                : colors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                            border: variant == 'editorial'
                                ? Border.all(
                                    color: appearance.accent.withValues(
                                      alpha: 0.45,
                                    ),
                                    width: 0.8,
                                  )
                                : null,
                          ),
                          child: Text(
                            item.tag,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: variant == 'editorial'
                                  ? appearance.accent
                                  : colors.primary,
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
                        fontSize: 12.5,
                        color: colors.mutedForeground,
                      ),
                    ),
                  ],
                  if (item.meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        color: colors.mutedForeground,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (selected)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 2),
                child: Icon(Icons.check, size: 18, color: colors.primary),
              )
            else if (item.actionId != null)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 1),
                child: Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: colors.mutedForeground.withValues(alpha: 0.7),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CatalogAvatar extends StatelessWidget {
  const _CatalogAvatar({
    required this.item,
    required this.colors,
    this.size = 44,
    this.radius = 10,
  });

  final _CatalogItem item;
  final ui.ColorScheme colors;
  final double size;
  final double radius;

  String get _initial {
    var name = item.title.replaceFirst(RegExp(r'^(武汉大学|武大)\s*'), '');
    if (name.isEmpty) name = item.title;
    final runes = name.runes;
    return runes.isEmpty ? '·' : String.fromCharCodes([runes.first]);
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.muted,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Text(
        _initial,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * 0.36,
          height: 1,
          fontWeight: FontWeight.w700,
          color: colors.mutedForeground,
          fontFamily: 'sans-serif',
          fontFamilyFallback: const [
            'Noto Sans CJK SC',
            'Noto Sans SC',
            'Roboto',
          ],
        ),
      ),
    );
    final image = item.image;
    if (image == null) return fallback;
    return PluginImage(
      url: image,
      width: size,
      height: size,
      borderRadius: BorderRadius.circular(radius),
      fallback: fallback,
      memCacheWidth: size.round(),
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
    required this.search,
    required this.selectedId,
    required this.facets,
    required this.items,
    required this.variant,
    required this.imageSize,
  });

  final String caption, searchPlaceholder, emptyText;
  final bool search;
  final String? selectedId;
  final List<_Facet> facets;
  final List<_CatalogItem> items;
  final String variant;
  final double imageSize;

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
    final variant = node['variant'] as String? ?? 'plain';
    final imageSize =
        (node['imageSize'] as num?)?.toDouble() ??
        switch (variant) {
          'editorial' => 56.0,
          'photo' => 64.0,
          _ => 44.0,
        };
    return _CatalogData(
      caption: node['caption'] as String? ?? '',
      searchPlaceholder:
          node['searchPlaceholder'] as String? ?? '搜索',
      emptyText: node['emptyText'] as String? ?? '没有匹配的条目',
      search: node['search'] as bool? ?? true,
      selectedId: node['selectedId'] as String?,
      facets: facets,
      items: items,
      variant: variant,
      imageSize: imageSize,
    );
  }
}
