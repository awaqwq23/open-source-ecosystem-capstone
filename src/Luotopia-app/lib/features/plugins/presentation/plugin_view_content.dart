import 'package:flutter/material.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;
import '../domain/plugin_error.dart';
import 'plugin_image.dart';
import 'pomodoro_clock.dart';
import 'plugin_catalog_view.dart';
import 'plugin_map_view.dart';
import '../domain/plugin_view.dart';

part 'campus_plugin_layout.dart';

typedef PluginActionCallback =
    Future<void> Function(
      String actionId,
      Map<String, dynamic> input,
      String? target,
    );

class PluginViewContent extends StatefulWidget {
  const PluginViewContent({
    super.key,
    required this.view,
    required this.onAction,
    this.busy = false,
    this.pluginId,
  });
  final String? pluginId;
  final PluginView view;
  final PluginActionCallback onAction;
  final bool busy;

  @override
  State<PluginViewContent> createState() => _PluginViewContentState();
}

class _PluginViewContentState extends State<PluginViewContent> {
  final _controllers = <String, TextEditingController>{};
  final _values = <String, dynamic>{};
  bool _submitting = false;
  String? _error;
  bool get _busy => widget.busy || _submitting;

  Iterable<Map<String, dynamic>> _allNodes() sync* {
    Iterable<Map<String, dynamic>> walk(List<dynamic> nodes) sync* {
      for (final raw in nodes) {
        final node = raw as Map<String, dynamic>;
        yield node;
        if (node['type'] == 'card') {
          yield* walk(node['children'] as List);
        }
      }
    }

    yield* walk(widget.view.nodes);
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant PluginViewContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.view, widget.view)) _reset();
  }

  void _edit(VoidCallback change) => setState(change);

  void _reset() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    _values.clear();
    _error = null;
    for (final node in _allNodes()) {
      final id = node['id'] as String;
      if (node['type'] == 'input' || node['type'] == 'number') {
        _controllers[id] = TextEditingController(
          text: node['value'].toString(),
        );
      } else if (node['type'] == 'toggle' || node['type'] == 'select') {
        _values[id] = node['value'];
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(String actionId, {String? target}) async {
    if (_busy) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final input = <String, dynamic>{..._values};
      for (final node in _allNodes()) {
        final id = node['id'] as String;
        if (node['type'] == 'input') input[id] = _controllers[id]!.text;
        if (node['type'] == 'number') {
          final raw = _controllers[id]!.text;
          input[id] = num.tryParse(raw) ?? raw;
        }
      }
      await widget.onAction(
        actionId,
        widget.view.validateAction(actionId, input, target: target),
        target,
      );
    } on PluginException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '操作失败，请重试。');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _textNode(Map<String, dynamic> node) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    final style = node['style'];
    Color? color = switch (node['tone']) {
      'error' => colors.destructive,
      'muted' => colors.mutedForeground,
      _ => null,
    };
    if (style == 'caption' && color == null) color = colors.mutedForeground;
    final textStyle = switch (style) {
      'title' => (theme.textTheme.titleMedium ?? base).copyWith(
        fontWeight: FontWeight.w700,
        height: 1.35,
      ),
      'subtitle' => base.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      'caption' => base.copyWith(fontSize: 12.5, height: 1.4),
      'quote' => base.copyWith(
        fontSize: 13.5,
        height: 1.7,
        color: colors.foreground,
      ),
      'serif' => base.copyWith(
        fontSize: 16,
        height: 1.9,
        fontFamily: 'serif',
        fontFamilyFallback: const [
          'Noto Serif CJK SC',
          'Noto Serif SC',
          'Songti SC',
          'serif',
        ],
      ),
      _ => base.copyWith(fontSize: 15, height: 1.6),
    };
    final text = Text(
      node['text'] as String,
      style: color == null ? textStyle : textStyle.copyWith(color: color),
    );
    if (style != 'quote') return text;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: colors.muted,
        border: Border(
          left: BorderSide(
            color: colors.primary.withValues(alpha: 0.45),
            width: 3,
          ),
        ),
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
      ),
      child: text,
    );
  }

  Widget _labeledField({
    required Key key,
    required String label,
    required Widget field,
  }) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  Widget _button({
    required String label,
    required String? style,
    required VoidCallback? onPressed,
  }) {
    final child = Text(label);
    return switch (style) {
      'secondary' => ui.SecondaryButton(onPressed: onPressed, child: child),
      'ghost' => ui.GhostButton(onPressed: onPressed, child: child),
      'destructive' => ui.DestructiveButton(
        onPressed: onPressed,
        child: child,
      ),
      _ => ui.PrimaryButton(onPressed: onPressed, child: child),
    };
  }

  Widget _mediaNode(Map<String, dynamic> node) {
    final colors = ui.Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final image = node['image'] as String?;
    final title = node['title'] as String;
    final subtitle = node['subtitle'] as String?;
    final caption = node['caption'] as String?;
    final fallback = Container(
      color: colors.muted,
      alignment: Alignment.center,
      child: Icon(
        Icons.image_outlined,
        size: 28,
        color: colors.mutedForeground,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (image != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: PluginImage(
                url: image,
                fallback: fallback,
                memCacheWidth: 640,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: image == null ? 0 : 10),
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
        ),
        if (subtitle != null && subtitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.mutedForeground,
              ),
            ),
          ),
        if (caption != null && caption.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              caption,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: colors.mutedForeground,
              ),
            ),
          ),
      ],
    );
  }

  Widget _node(Map<String, dynamic> node) {
    final id = node['id'] as String;
    final key = ValueKey('plugin-field-$id');
    switch (node['type']) {
      case 'text':
        if (widget.pluginId == 'org.example.study-time' &&
            (id == 'clock' || id.startsWith('deadline_'))) {
          return PomodoroClock(
            initial: node['text'] as String,
            deadline: id == 'clock' ? null : int.tryParse(id.substring(9)),
          );
        }
        return _textNode(node);
      case 'input':
      case 'number':
        return _labeledField(
          key: key,
          label: node['label'] as String,
          field: ui.TextField(
            controller: _controllers[id],
            enabled: !_busy,
            keyboardType: node['type'] == 'number'
                ? const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  )
                : (node['multiline'] == true
                      ? TextInputType.multiline
                      : TextInputType.text),
            minLines: node['multiline'] == true ? 6 : 1,
            maxLines: node['multiline'] == true ? 10 : 1,
            filled: true,
            borderRadius: BorderRadius.circular(10),
          ),
        );
      case 'toggle':
        return Row(
          key: key,
          children: [
            Expanded(child: Text(node['label'] as String)),
            ui.Switch(
              value: _values[id] as bool,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _values[id] = value),
            ),
          ],
        );
      case 'select':
        final colors = ui.Theme.of(context).colorScheme;
        return DropdownButtonFormField<String>(
          key: key,
          isExpanded: true,
          initialValue: _values[id] as String,
          decoration: InputDecoration(
            labelText: node['label'] as String,
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: colors.border),
            ),
          ),
          items: [
            for (final option in node['options'] as List)
              DropdownMenuItem(
                value: option['value'] as String,
                child: Text(
                  option['label'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value != null) setState(() => _values[id] = value);
                },
        );
      case 'button':
        return SizedBox(
          width: double.infinity,
          child: _button(
            label: node['label'] as String,
            style: node['style'] as String?,
            onPressed: _busy
                ? null
                : () => _submit(node['actionId'] as String),
          ),
        );
      case 'actions':
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final button in node['buttons'] as List)
              _button(
                label: button['label'] as String,
                style: button['style'] as String?,
                onPressed: _busy
                    ? null
                    : () => _submit(button['actionId'] as String),
              ),
          ],
        );
      case 'card':
        final children = node['children'] as List;
        return ui.Card(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < children.length; index++)
                Padding(
                  padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
                  child: _node(children[index] as Map<String, dynamic>),
                ),
            ],
          ),
        );
      case 'media':
        return _mediaNode(node);
      case 'list':
        final colors = ui.Theme.of(context).colorScheme;
        final items = node['items'] as List;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < items.length; index++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      items[index]['title'] as String,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (items[index]['subtitle'] != null)
                      Text(
                        items[index]['subtitle'] as String,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                  ],
                ),
              ),
              if (index != items.length - 1)
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.border.withValues(alpha: 0.5),
                ),
            ],
          ],
        );
      case 'map':
        return PluginMapView(
          key: key,
          node: node,
          busy: _busy,
          fill: widget.view.layout == 'fill',
          onMarkerAction: (actionId, markerId) =>
              _submit(actionId, target: markerId),
        );
      case 'catalog':
        return PluginCatalogView(
          key: key,
          node: node,
          busy: _busy,
          fill: widget.view.layout == 'fill',
          onItemAction: (actionId, itemId) =>
              _submit(actionId, target: itemId),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _fillLayout(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final nodes = widget.view.nodes;
    final mapIndex = nodes.indexWhere((node) => node['type'] == 'map');
    final catalogIndex = mapIndex < 0
        ? nodes.indexWhere((node) => node['type'] == 'catalog')
        : -1;
    final expandIndex = mapIndex >= 0 ? mapIndex : catalogIndex;
    final others = [
      for (var index = 0; index < nodes.length; index++)
        if (index != expandIndex) nodes[index],
    ];
    Widget errorText() => Semantics(
      liveRegion: true,
      child: Text(_error!, style: TextStyle(color: colors.destructive)),
    );
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (expandIndex >= 0)
            Expanded(
              child: nodes[expandIndex]['type'] == 'catalog'
                  ? SafeArea(top: false, child: _node(nodes[expandIndex]))
                  : _node(nodes[expandIndex]),
            ),
          if (others.isNotEmpty || _error != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final node in others)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _node(node),
                      ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: errorText(),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_appearance != null) return _campusLayout(context);
    if (widget.view.layout == 'fill') return _fillLayout(context);
    final colors = ui.Theme.of(context).colorScheme;
    final nodes = widget.view.nodes;
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < nodes.length; index++)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
                child: _node(nodes[index]),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(color: colors.destructive),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
