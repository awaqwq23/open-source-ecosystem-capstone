import 'dart:convert';
import 'dart:collection';
import 'plugin_manifest.dart';

// Walk before encoding, so cycles, non-JSON values and deep data cannot reach
// jsonEncode or a renderer unchecked.
void _jsonBudget(Object? value, int bytes, String code) {
  final active = HashSet<Object>.identity();
  void visit(Object? item, int depth) {
    requirePlugin(depth <= 16, 'JSON 嵌套过深', code);
    if (item == null || item is String || item is bool) return;
    if (item is num) {
      requirePlugin(item.isFinite, '数值必须有限', code);
      return;
    }
    requirePlugin(
      item is List || item is Map<String, dynamic>,
      '只接受 JSON 数据',
      code,
    );
    requirePlugin(active.add(item), 'JSON 不能包含循环引用', code);
    if (item is List) {
      for (final child in item) {
        visit(child, depth + 1);
      }
    } else {
      for (final child in (item as Map<String, dynamic>).values) {
        visit(child, depth + 1);
      }
    }
    active.remove(item);
  }

  visit(value, 0);
  requirePlugin(
    utf8.encode(jsonEncode(value)).length <= bytes,
    'JSON 数据超出大小限制',
    code,
  );
}

/// Validates plugin-owned state that is forwarded between views, such as the
/// payload of `host.openView`.
void validatePluginState(Object? value, [String code = 'INVALID_INPUT']) {
  _jsonBudget(value, 64 * 1024, code);
}

String _id(Object? value) => pluginText(value, 128, 'INVALID_VIEW');
String _text(Object? value, [int max = 4096]) {
  requirePlugin(
    value is String && value.length <= max,
    '文本超出长度限制',
    'INVALID_VIEW',
  );
  return value as String;
}

void _textField(Map<String, dynamic> value, String key, int max) {
  if (value.containsKey(key)) _text(value[key], max);
}

void _latLng(Object? value) {
  final point = pluginObject(value, 'INVALID_VIEW');
  pluginFields(point, {'lat', 'lng'}, 'INVALID_VIEW');
  final lat = point['lat'], lng = point['lng'];
  requirePlugin(
    lat is num && lat.isFinite && lat >= -90 && lat <= 90,
    '纬度不正确',
    'INVALID_VIEW',
  );
  requirePlugin(
    lng is num && lng.isFinite && lng >= -180 && lng <= 180,
    '经度不正确',
    'INVALID_VIEW',
  );
}

bool _finiteInRange(Object? value, num min, num max) =>
    value is num && value.isFinite && value >= min && value <= max;

void _validateImageUrl(Object? value, Set<String> hosts) {
  requirePlugin(
    value is String && value.length <= 2048,
    '图片地址不正确',
    'INVALID_VIEW',
  );
  final uri = Uri.tryParse(value as String);
  requirePlugin(
    uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        (!uri.hasPort || uri.port == 443) &&
        hosts.contains(uri.host.toLowerCase()),
    '图片主机未授权',
    'INVALID_VIEW',
  );
}

void _validateMapNode(
  Map<String, dynamic> node,
  String layout,
  Set<String> imageHosts,
) {
  pluginFields(node, {
    'type',
    'id',
    'center',
    'zoom',
    'height',
    'markers',
    'focus',
    'spotlight',
    'callout',
  }, 'INVALID_VIEW');
  _latLng(node['center']);
  requirePlugin(
    _finiteInRange(node['zoom'], 3, 19),
    '地图缩放级别不正确',
    'INVALID_VIEW',
  );
  if (node.containsKey('height')) {
    requirePlugin(
      _finiteInRange(node['height'], 160, 800),
      '地图高度不正确',
      'INVALID_VIEW',
    );
  } else {
    requirePlugin(layout == 'fill', '滚动布局的地图必须提供高度', 'INVALID_VIEW');
  }
  final rawMarkers = node['markers'];
  requirePlugin(
    rawMarkers is List && rawMarkers.length <= 1000,
    '地图标记数量超限',
    'INVALID_VIEW',
  );
  final markerIds = <String>{};
  var userMarkers = 0;
  for (final raw in rawMarkers as List) {
    final marker = pluginObject(raw, 'INVALID_VIEW');
    pluginFields(marker, {
      'id',
      'position',
      'title',
      'kind',
      'color',
      'actionId',
      'image',
    }, 'INVALID_VIEW');
    requirePlugin(
      markerIds.add(_id(marker['id'])),
      '地图标记标识重复',
      'INVALID_VIEW',
    );
    _latLng(marker['position']);
    pluginText(marker['title'], 64, 'INVALID_VIEW');
    final kind = marker['kind'] ?? 'default';
    requirePlugin(
      kind == 'default' || kind == 'user',
      '地图标记类型不受支持',
      'INVALID_VIEW',
    );
    if (kind == 'user') {
      requirePlugin(++userMarkers <= 1, '最多只能有一个定位标记', 'INVALID_VIEW');
    }
    if (marker.containsKey('color')) {
      requirePlugin(
        pluginColors.contains(marker['color']),
        '地图标记颜色不受支持',
        'INVALID_VIEW',
      );
    }
    if (marker.containsKey('actionId')) _id(marker['actionId']);
    if (marker.containsKey('image')) {
      _validateImageUrl(marker['image'], imageHosts);
    }
  }
  if (node.containsKey('focus')) {
    requirePlugin(
      markerIds.contains(node['focus']),
      '聚焦标记不存在',
      'INVALID_VIEW',
    );
  }
  if (node.containsKey('spotlight')) {
    final spotlight = pluginObject(node['spotlight'], 'INVALID_VIEW');
    pluginFields(spotlight, {
      'candidates',
      'selected',
      'durationMs',
    }, 'INVALID_VIEW');
    final candidates = spotlight['candidates'];
    requirePlugin(
      candidates is List &&
          candidates.length >= 2 &&
          candidates.length <= 1000 &&
          candidates.every(
            (item) => item is String && markerIds.contains(item),
          ) &&
          candidates.toSet().length == candidates.length,
      '抽取候选标记不正确',
      'INVALID_VIEW',
    );
    requirePlugin(
      spotlight['selected'] is String &&
          markerIds.contains(spotlight['selected']) &&
          (candidates as List).contains(spotlight['selected']),
      '抽取结果标记不正确',
      'INVALID_VIEW',
    );
    requirePlugin(
      _finiteInRange(spotlight['durationMs'], 600, 4000),
      '抽取动画时长不正确',
      'INVALID_VIEW',
    );
  }
  if (node.containsKey('callout')) {
    final callout = pluginObject(node['callout'], 'INVALID_VIEW');
    pluginFields(callout, {
      'markerId',
      'title',
      'lines',
      'style',
      'accent',
    }, 'INVALID_VIEW');
    requirePlugin(
      callout['markerId'] is String && markerIds.contains(callout['markerId']),
      '气泡标记不存在',
      'INVALID_VIEW',
    );
    pluginText(callout['title'], 64, 'INVALID_VIEW');
    if (callout.containsKey('lines')) {
      final lines = callout['lines'];
      requirePlugin(
        lines is List && lines.length <= 4,
        '气泡行数超限',
        'INVALID_VIEW',
      );
      for (final line in lines as List) {
        _text(line, 120);
      }
    }
    final style = callout['style'] ?? 'comic';
    requirePlugin(
      style == 'comic' || style == 'plain',
      '气泡样式不受支持',
      'INVALID_VIEW',
    );
    if (callout.containsKey('accent')) {
      requirePlugin(
        pluginColors.contains(callout['accent']),
        '气泡颜色不受支持',
        'INVALID_VIEW',
      );
    }
  }
}

void _validateCatalogNode(
  Map<String, dynamic> node,
  Set<String> imageHosts,
  int apiVersion,
) {
  pluginFields(node, {
    'type',
    'id',
    'searchPlaceholder',
    'emptyText',
    'caption',
    'items',
    'filters',
    'search',
    'selectedId',
    if (apiVersion >= 4) 'variant',
    if (apiVersion >= 4) 'imageSize',
  }, 'INVALID_VIEW');
  _textField(node, 'searchPlaceholder', 64);
  _textField(node, 'emptyText', 64);
  _textField(node, 'caption', 160);
  if (node.containsKey('search')) {
    requirePlugin(node['search'] is bool, 'search 必须是布尔值', 'INVALID_VIEW');
  }
  if (node.containsKey('variant')) {
    requirePlugin(
      {'plain', 'editorial', 'photo'}.contains(node['variant']),
      '列表样式不受支持',
      'INVALID_VIEW',
    );
  }
  if (node.containsKey('imageSize')) {
    final size = node['imageSize'];
    requirePlugin(
      size is int && size >= 36 && size <= 72,
      '列表图片尺寸不正确',
      'INVALID_VIEW',
    );
  }

  final rawFilters = node['filters'] ?? const [];
  requirePlugin(
    rawFilters is List && rawFilters.length <= 6,
    '筛选条件数量超限',
    'INVALID_VIEW',
  );
  final filterOptions = <String, Set<String>>{};
  for (final raw in rawFilters as List) {
    final filter = pluginObject(raw, 'INVALID_VIEW');
    pluginFields(filter, {
      'id',
      'label',
      'options',
      'multi',
    }, 'INVALID_VIEW');
    final filterId = _id(filter['id']);
    requirePlugin(
      !filterOptions.containsKey(filterId),
      '筛选条件标识重复',
      'INVALID_VIEW',
    );
    pluginText(filter['label'], 32, 'INVALID_VIEW');
    if (filter.containsKey('multi')) {
      requirePlugin(filter['multi'] is bool, '筛选方式不正确', 'INVALID_VIEW');
    }
    final options = filter['options'];
    requirePlugin(
      options is List && options.isNotEmpty && options.length <= 50,
      '筛选项数量不正确',
      'INVALID_VIEW',
    );
    final values = <String>{};
    for (final rawOption in options as List) {
      final option = pluginObject(rawOption, 'INVALID_VIEW');
      pluginFields(option, {'value', 'label'}, 'INVALID_VIEW');
      requirePlugin(
        values.add(pluginText(option['value'], 64, 'INVALID_VIEW')),
        '筛选项重复',
        'INVALID_VIEW',
      );
      pluginText(option['label'], 64, 'INVALID_VIEW');
    }
    filterOptions[filterId] = values;
  }

  final rawItems = node['items'];
  requirePlugin(
    rawItems is List && rawItems.isNotEmpty && rawItems.length <= 1000,
    '列表条目数量不正确',
    'INVALID_VIEW',
  );
  final itemIds = <String>{};
  for (final raw in rawItems as List) {
    final item = pluginObject(raw, 'INVALID_VIEW');
    pluginFields(item, {
      'id',
      'title',
      'subtitle',
      'meta',
      'tag',
      'keywords',
      'facets',
      'actionId',
      'image',
    }, 'INVALID_VIEW');
    requirePlugin(
      itemIds.add(_id(item['id'])),
      '列表条目标识重复',
      'INVALID_VIEW',
    );
    pluginText(item['title'], 80, 'INVALID_VIEW');
    _textField(item, 'subtitle', 160);
    _textField(item, 'meta', 80);
    _textField(item, 'tag', 32);
    _textField(item, 'keywords', 512);
    if (item.containsKey('actionId')) _id(item['actionId']);
    if (item.containsKey('image')) {
      _validateImageUrl(item['image'], imageHosts);
    }
    if (item.containsKey('facets')) {
      final facets = pluginObject(item['facets'], 'INVALID_VIEW');
      for (final entry in facets.entries) {
        final options = filterOptions[entry.key];
        requirePlugin(options != null, '条目包含未知筛选条件', 'INVALID_VIEW');
        final values = entry.value is List ? entry.value as List : [entry.value];
        requirePlugin(
          values.isNotEmpty &&
              values.every((value) => value is String && options!.contains(value)),
          '条目的筛选值不正确',
          'INVALID_VIEW',
        );
      }
    }
  }
  if (node.containsKey('selectedId')) {
    requirePlugin(
      itemIds.contains(_id(node['selectedId'])),
      '选中条目不存在',
      'INVALID_VIEW',
    );
  }
}

void _validateButtonNode(
  Map<String, dynamic> button,
  Set<String> ids,
  int apiVersion,
) {
  pluginFields(button, {
    'type',
    'id',
    'label',
    'actionId',
    'style',
    if (apiVersion >= 4) 'copyText',
  }, 'INVALID_VIEW');
  requirePlugin(
    ids.add(_id(button['id'])),
    '操作按钮标识重复',
    'INVALID_VIEW',
  );
  pluginText(button['label'], 128, 'INVALID_VIEW');
  _id(button['actionId']);
  requirePlugin(
    !button.containsKey('style') ||
        {'primary', 'secondary', 'ghost', 'destructive'}.contains(button['style']),
    '按钮样式不受支持',
    'INVALID_VIEW',
  );
  if (button.containsKey('copyText')) {
    _text(button['copyText'], 4096);
  }
}

void _validateActionsNode(Map<String, dynamic> node, int apiVersion) {
  pluginFields(node, {'type', 'id', 'buttons'}, 'INVALID_VIEW');
  final buttons = node['buttons'];
  requirePlugin(
    buttons is List && buttons.isNotEmpty && buttons.length <= 6,
    '操作按钮数量不正确',
    'INVALID_VIEW',
  );
  final ids = <String>{};
  for (final raw in buttons as List) {
    _validateButtonNode(pluginObject(raw, 'INVALID_VIEW'), ids, apiVersion);
  }
}

class PluginView {
  PluginView._(
    this.title,
    this.nodes,
    this.layout,
    this.appearance,
    this.entrance,
    this.maxWidth,
    this.tabs,
  );
  final String title;
  final List<Map<String, dynamic>> nodes;
  final String layout;
  final String appearance;
  final String entrance;
  final double? maxWidth;
  final List<Map<String, dynamic>> tabs;

  factory PluginView.fromJson(
    Object? value, {
    int apiVersion = 1,
    Set<String> imageHosts = const {},
  }) {
    _jsonBudget(value, 1024 * 1024, 'INVALID_VIEW');
    final object = pluginObject(value, 'INVALID_VIEW');
    pluginFields(object, {
      'title',
      'nodes',
      if (apiVersion >= 2) 'layout',
      if (apiVersion >= 4) 'appearance',
      if (apiVersion >= 4) 'entrance',
      if (apiVersion >= 4) 'maxWidth',
      if (apiVersion >= 4) 'tabs',
    }, 'INVALID_VIEW');
    final title = pluginText(object['title'], 128, 'INVALID_VIEW');
    final layout = object['layout'] ?? 'scroll';
    requirePlugin(
      layout == 'scroll' || layout == 'fill',
      '页面布局不受支持',
      'INVALID_VIEW',
    );
    final appearance = object['appearance'] ?? 'plain';
    requirePlugin(
      {'plain', 'paper', 'ember'}.contains(appearance),
      '页面外观不受支持',
      'INVALID_VIEW',
    );
    final entrance = object['entrance'] ?? 'none';
    requirePlugin(
      {'none', 'fade'}.contains(entrance),
      '页面动效不受支持',
      'INVALID_VIEW',
    );
    final rawMaxWidth = object['maxWidth'];
    requirePlugin(
      rawMaxWidth == null ||
          (rawMaxWidth is num &&
              rawMaxWidth.isFinite &&
              rawMaxWidth >= 320 &&
              rawMaxWidth <= 900),
      '页面内容宽度不正确',
      'INVALID_VIEW',
    );
    final maxWidth = (rawMaxWidth as num?)?.toDouble();
    final rawTabs = object['tabs'] ?? const [];
    requirePlugin(
      rawTabs is List &&
          (rawTabs.isEmpty || (rawTabs.length >= 2 && rawTabs.length <= 5)),
      '标签数量应为 2–5',
      'INVALID_VIEW',
    );
    final tabs = <Map<String, dynamic>>[];
    final tabViews = <String>{};
    for (final raw in rawTabs as List) {
      final tab = pluginObject(raw, 'INVALID_VIEW');
      pluginFields(tab, {'label', 'viewId'}, 'INVALID_VIEW');
      pluginText(tab['label'], 16, 'INVALID_VIEW');
      requirePlugin(
        tabViews.add(_id(tab['viewId'])),
        '标签页面重复',
        'INVALID_VIEW',
      );
      tabs.add(_freezeJson(Map<String, dynamic>.from(tab)) as Map<String, dynamic>);
    }
    requirePlugin(
      object['nodes'] is List && (object['nodes'] as List).length <= 100,
      '节点数量超限',
      'INVALID_VIEW',
    );
    final ids = <String>{};
    var mapCount = 0;
    var nodeCount = 0;

    List<Map<String, dynamic>> parseNodes(
      List rawNodes, {
      required int depth,
    }) {
      final parsed = <Map<String, dynamic>>[];
      for (final raw in rawNodes) {
        nodeCount++;
        requirePlugin(nodeCount <= 100, '节点数量超限', 'INVALID_VIEW');
        final node = pluginObject(raw, 'INVALID_VIEW');
        requirePlugin(ids.add(_id(node['id'])), '节点标识重复', 'INVALID_VIEW');
        final common = {'type', 'id'};
        var snapshot = node;
        switch (node['type']) {
          case 'text':
            pluginFields(node, {
              ...common,
              'text',
              'tone',
              'style',
              if (apiVersion >= 4) 'align',
              if (apiVersion >= 4) 'selectable',
            }, 'INVALID_VIEW');
            _text(node['text']);
            requirePlugin(
              !node.containsKey('tone') ||
                  {'normal', 'muted', 'error'}.contains(node['tone']),
              '文本样式不受支持',
              'INVALID_VIEW',
            );
            requirePlugin(
              !node.containsKey('style') ||
                  {
                    'title',
                    'subtitle',
                    'caption',
                    'quote',
                    'serif',
                    if (apiVersion >= 4) ...{
                      'serifTitle',
                      'label',
                      'numeric',
                    },
                  }.contains(node['style']),
              '文本层级不受支持',
              'INVALID_VIEW',
            );
            if (apiVersion >= 4) {
              requirePlugin(
                !node.containsKey('align') ||
                    node['align'] == 'left' ||
                    node['align'] == 'center',
                '文本对齐方式不受支持',
                'INVALID_VIEW',
              );
              requirePlugin(
                !node.containsKey('selectable') ||
                    node['selectable'] is bool,
                'selectable 必须是布尔值',
                'INVALID_VIEW',
              );
            }
          case 'input':
          case 'number':
          case 'toggle':
          case 'select':
            final extra = switch (node['type']) {
              'input' => {'maxLength', 'multiline'},
              'number' => {'min', 'max'},
              'select' => {'options'},
              _ => <String>{},
            };
            pluginFields(node, {
              ...common,
              'label',
              'value',
              ...extra,
            }, 'INVALID_VIEW');
            pluginText(node['label'], 128, 'INVALID_VIEW');
            requirePlugin(
              !node.containsKey('multiline') || node['multiline'] is bool,
              'multiline 必须是布尔值',
              'INVALID_VIEW',
            );
            validatePluginField(node, node['value'], 'INVALID_VIEW');
          case 'button':
            _validateButtonNode(node, <String>{}, apiVersion);
          case 'list':
            pluginFields(node, {...common, 'items'}, 'INVALID_VIEW');
            requirePlugin(
              node['items'] is List && (node['items'] as List).length <= 200,
              '列表行数超限',
              'INVALID_VIEW',
            );
            final itemIds = <String>{};
            for (final rawItem in node['items'] as List) {
              final item = pluginObject(rawItem, 'INVALID_VIEW');
              pluginFields(item, {'id', 'title', 'subtitle'}, 'INVALID_VIEW');
              requirePlugin(
                itemIds.add(_id(item['id'])),
                '列表标识重复',
                'INVALID_VIEW',
              );
              _text(item['title']);
              if (item.containsKey('subtitle')) _text(item['subtitle']);
            }
          case 'card':
            requirePlugin(
              apiVersion >= 2,
              '当前插件接口版本不支持卡片节点',
              'INVALID_VIEW',
            );
            requirePlugin(depth == 0, '卡片不能嵌套', 'INVALID_VIEW');
            pluginFields(node, {...common, 'children'}, 'INVALID_VIEW');
            final children = node['children'];
            requirePlugin(
              children is List && children.isNotEmpty && children.length <= 24,
              '卡片节点数量不正确',
              'INVALID_VIEW',
            );
            snapshot = Map<String, dynamic>.from(node)
              ..['children'] = parseNodes(children, depth: depth + 1);
          case 'media':
            requirePlugin(
              apiVersion >= 2,
              '当前插件接口版本不支持媒体节点',
              'INVALID_VIEW',
            );
            pluginFields(node, {
              ...common,
              'image',
              'title',
              'subtitle',
              'caption',
            }, 'INVALID_VIEW');
            pluginText(node['title'], 80, 'INVALID_VIEW');
            _textField(node, 'subtitle', 160);
            _textField(node, 'caption', 160);
            if (node.containsKey('image')) {
              _validateImageUrl(node['image'], imageHosts);
            }
          case 'map':
            requirePlugin(
              apiVersion >= 2,
              '当前插件接口版本不支持地图节点',
              'INVALID_VIEW',
            );
            requirePlugin(depth == 0, '地图必须位于页面顶层', 'INVALID_VIEW');
            requirePlugin(
              ++mapCount <= 1,
              '每个页面最多一个地图节点',
              'INVALID_VIEW',
            );
            _validateMapNode(node, layout as String, imageHosts);
          case 'catalog':
            requirePlugin(
              apiVersion >= 2,
              '当前插件接口版本不支持列表目录节点',
              'INVALID_VIEW',
            );
            requirePlugin(depth == 0, '列表目录必须位于页面顶层', 'INVALID_VIEW');
            _validateCatalogNode(node, imageHosts, apiVersion);
          case 'actions':
            requirePlugin(
              apiVersion >= 2,
              '当前插件接口版本不支持操作按钮组',
              'INVALID_VIEW',
            );
            _validateActionsNode(node, apiVersion);
          case 'hero':
            requirePlugin(
              apiVersion >= 4,
              '当前插件接口版本不支持大图节点',
              'INVALID_VIEW',
            );
            requirePlugin(depth == 0, '大图节点必须位于页面顶层', 'INVALID_VIEW');
            pluginFields(node, {
              ...common,
              'image',
              'eyebrow',
              'title',
              'subtitle',
              'caption',
              'style',
              'actions',
              'bleed',
              'animate',
            }, 'INVALID_VIEW');
            pluginText(node['title'], 80, 'INVALID_VIEW');
            _textField(node, 'eyebrow', 32);
            _textField(node, 'subtitle', 160);
            _textField(node, 'caption', 160);
            requirePlugin(
              !node.containsKey('style') ||
                  {'plain', 'overlay', 'paper'}.contains(node['style']),
              '大图样式不受支持',
              'INVALID_VIEW',
            );
            requirePlugin(
              !node.containsKey('bleed') || node['bleed'] is bool,
              'bleed 必须是布尔值',
              'INVALID_VIEW',
            );
            requirePlugin(
              !node.containsKey('animate') || node['animate'] is bool,
              'animate 必须是布尔值',
              'INVALID_VIEW',
            );
            if (node.containsKey('image')) {
              _validateImageUrl(node['image'], imageHosts);
            }
            final heroActions = node['actions'] ?? const [];
            requirePlugin(
              heroActions is List && heroActions.length <= 3,
              '大图按钮数量不正确',
              'INVALID_VIEW',
            );
            final heroButtonIds = <String>{};
            for (final raw in heroActions as List) {
              _validateButtonNode(
                pluginObject(raw, 'INVALID_VIEW'),
                heroButtonIds,
                apiVersion,
              );
            }
          case 'stats':
            requirePlugin(
              apiVersion >= 4,
              '当前插件接口版本不支持统计节点',
              'INVALID_VIEW',
            );
            pluginFields(node, {...common, 'items'}, 'INVALID_VIEW');
            final statsItems = node['items'];
            requirePlugin(
              statsItems is List &&
                  statsItems.isNotEmpty &&
                  statsItems.length <= 4,
              '统计项数量不正确',
              'INVALID_VIEW',
            );
            for (final raw in statsItems as List) {
              final item = pluginObject(raw, 'INVALID_VIEW');
              pluginFields(item, {'label', 'value'}, 'INVALID_VIEW');
              pluginText(item['label'], 16, 'INVALID_VIEW');
              pluginText(item['value'], 32, 'INVALID_VIEW');
            }
          case 'section':
            requirePlugin(
              apiVersion >= 4,
              '当前插件接口版本不支持分组标题',
              'INVALID_VIEW',
            );
            pluginFields(node, {
              ...common,
              'title',
              'trailing',
            }, 'INVALID_VIEW');
            pluginText(node['title'], 64, 'INVALID_VIEW');
            _textField(node, 'trailing', 32);
          case 'chips':
            requirePlugin(
              apiVersion >= 4,
              '当前插件接口版本不支持标签组',
              'INVALID_VIEW',
            );
            pluginFields(node, {
              ...common,
              'items',
              'tone',
            }, 'INVALID_VIEW');
            final chips = node['items'];
            requirePlugin(
              chips is List && chips.isNotEmpty && chips.length <= 20,
              '标签数量不正确',
              'INVALID_VIEW',
            );
            for (final raw in chips as List) {
              pluginText(raw, 32, 'INVALID_VIEW');
            }
            requirePlugin(
              !node.containsKey('tone') ||
                  {'neutral', 'accent'}.contains(node['tone']),
              '标签色调不受支持',
              'INVALID_VIEW',
            );
          default:
            requirePlugin(false, '不支持的节点类型', 'INVALID_VIEW');
        }
        // Snapshot nested options/items too, so plugin-owned maps cannot
        // mutate an already validated view after parsing.
        parsed.add(_freezeJson(snapshot) as Map<String, dynamic>);
      }
      return parsed;
    }

    final nodes = parseNodes(object['nodes'] as List, depth: 0);
    return PluginView._(
      title,
      List.unmodifiable(nodes),
      layout as String,
      appearance as String,
      entrance as String,
      maxWidth,
      List.unmodifiable(tabs),
    );
  }

  Map<String, dynamic> validateAction(
    String actionId,
    Map<String, dynamic> input, {
    String? target,
  }) {
    final all = <Map<String, dynamic>>[];
    void collect(List<dynamic> list) {
      for (final node in list) {
        final map = node as Map<String, dynamic>;
        all.add(map);
        if (map['type'] == 'card') {
          collect(map['children'] as List<dynamic>);
        }
        if (map['type'] == 'hero' && map['actions'] is List) {
          for (final button in map['actions'] as List) {
            all.add({
              'type': 'button',
              ...(button as Map<String, dynamic>),
            });
          }
        }
      }
    }

    collect(nodes);
    if (target == null) {
      requirePlugin(
        all.any(
          (n) =>
              (n['type'] == 'button' && n['actionId'] == actionId) ||
              (n['type'] == 'actions' &&
                  (n['buttons'] as List).any(
                    (button) => button['actionId'] == actionId,
                  )),
        ),
        '操作不属于当前界面',
        'INVALID_INPUT',
      );
    } else {
      var found = false;
      for (final node in all) {
        if (node['type'] == 'catalog') {
          for (final item in node['items'] as List) {
            if (item['id'] == target && item['actionId'] == actionId) {
              found = true;
            }
          }
        } else if (node['type'] == 'map') {
          for (final marker in node['markers'] as List) {
            if (marker['id'] == target && marker['actionId'] == actionId) {
              found = true;
            }
          }
        }
      }
      requirePlugin(found, '操作不属于当前界面', 'INVALID_INPUT');
    }
    _jsonBudget(input, 64 * 1024, 'INVALID_INPUT');
    final fields = all.where(
      (n) => {'input', 'number', 'toggle', 'select'}.contains(n['type']),
    );
    final ids = fields.map((n) => n['id'] as String).toSet();
    requirePlugin(
      input.keys.toSet().containsAll(ids) && ids.containsAll(input.keys),
      '表单字段不完整或包含未知字段',
      'INVALID_INPUT',
    );
    for (final field in fields) {
      validatePluginField(field, input[field['id']], 'INVALID_INPUT');
    }
    return Map<String, dynamic>.unmodifiable(input);
  }
}

Object? _freezeJson(Object? value) {
  if (value is Map<String, dynamic>) {
    return Map<String, dynamic>.unmodifiable(
      value.map((key, item) => MapEntry(key, _freezeJson(item))),
    );
  }
  if (value is List) {
    return List<dynamic>.unmodifiable(value.map(_freezeJson));
  }
  return value;
}

class PluginResult {
  PluginResult._(this.state, this.view);
  final Object? state;
  final PluginView view;
  factory PluginResult.fromJson(
    Object? value, {
    int apiVersion = 1,
    Set<String> imageHosts = const {},
  }) {
    _jsonBudget(value, 1536 * 1024, 'INVALID_VIEW');
    final object = pluginObject(value, 'INVALID_VIEW');
    pluginFields(object, {'state', 'view'}, 'INVALID_VIEW');
    requirePlugin(
      object.containsKey('state') && object.containsKey('view'),
      '结果缺少 state 或 view',
      'INVALID_VIEW',
    );
    _jsonBudget(object['state'], 64 * 1024, 'INVALID_VIEW');
    return PluginResult._(
      _freezeJson(object['state']),
      PluginView.fromJson(
        object['view'],
        apiVersion: apiVersion,
        imageHosts: imageHosts,
      ),
    );
  }
}
