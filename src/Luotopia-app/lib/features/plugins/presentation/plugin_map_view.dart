import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

import 'plugin_image.dart';

/// Map node rendered by the host. Plugins only provide WGS-84 coordinates and
/// plain text; the host owns the tile source, permissions and animation.
class PluginMapView extends StatefulWidget {
  const PluginMapView({
    super.key,
    required this.node,
    required this.onMarkerAction,
    this.busy = false,
    this.fill = false,
  });

  final Map<String, dynamic> node;
  final Future<void> Function(String actionId, String markerId) onMarkerAction;
  final bool busy;
  final bool fill;

  @override
  State<PluginMapView> createState() => _PluginMapViewState();
}

class _PluginMapViewState extends State<PluginMapView>
    with TickerProviderStateMixin {
  late _MapData _data;
  final _controller = MapController();
  bool _ready = false;
  bool _pendingSequence = false;
  int _sequenceToken = 0;
  AnimationController? _cameraAnimation;
  String? _highlightedId;
  String? _selectedId;
  bool _calloutVisible = false;
  bool _cycling = false;

  @override
  void initState() {
    super.initState();
    _data = _MapData.parse(widget.node);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleSequence());
  }

  @override
  void didUpdateWidget(covariant PluginMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.node, widget.node)) return;
    if (jsonEncode(oldWidget.node) == jsonEncode(widget.node)) return;
    _data = _MapData.parse(widget.node);
    _sequenceToken++;
    _cameraAnimation?.stop(canceled: true);
    _cameraAnimation = null;
    _highlightedId = null;
    _selectedId = null;
    _calloutVisible = false;
    _cycling = false;
    _scheduleSequence();
  }

  @override
  void dispose() {
    _sequenceToken++;
    _cameraAnimation?.stop(canceled: true);
    _controller.dispose();
    super.dispose();
  }

  void _scheduleSequence() {
    if (!mounted) return;
    if (!_ready) {
      _pendingSequence = true;
      return;
    }
    _playSequence();
  }

  Future<void> _playSequence() async {
    final spotlight = _data.spotlight;
    if (spotlight != null) {
      await _playSpotlight(spotlight);
      return;
    }
    final focus = _data.focus;
    if (focus == null) {
      final callout = _data.callout;
      if (callout == null) return;
      _selectedId = callout.markerId;
      _calloutVisible = true;
      setState(() {});
      return;
    }
    final marker = _data.marker(focus);
    if (marker == null) return;
    final token = ++_sequenceToken;
    _selectedId = focus;
    _calloutVisible = false;
    setState(() {});
    await _flyTo(_gcj(marker.position), 16.2);
    if (!mounted || token != _sequenceToken) return;
    setState(() => _calloutVisible = _data.callout?.markerId == focus);
  }

  Future<void> _playSpotlight(_Spotlight spotlight) async {
    final token = ++_sequenceToken;
    setState(() {
      _cycling = true;
      _highlightedId = null;
      _selectedId = null;
      _calloutVisible = false;
    });
    final started = DateTime.now();
    var index = 0;
    while (true) {
      if (!mounted || token != _sequenceToken) return;
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      if (elapsed >= spotlight.durationMs) break;
      setState(() {
        _highlightedId =
            spotlight.candidates[index % spotlight.candidates.length];
      });
      index++;
      final progress = elapsed / spotlight.durationMs;
      final delay = (55 + 230 * progress * progress).round();
      await Future<void>.delayed(Duration(milliseconds: delay));
    }
    if (!mounted || token != _sequenceToken) return;
    final marker = _data.marker(spotlight.selected);
    if (marker == null) {
      setState(() => _cycling = false);
      return;
    }
    setState(() => _highlightedId = spotlight.selected);
    await _flyTo(_gcj(marker.position), 16.6);
    if (!mounted || token != _sequenceToken) return;
    setState(() {
      _cycling = false;
      _highlightedId = null;
      _selectedId = spotlight.selected;
      _calloutVisible = _data.callout?.markerId == spotlight.selected;
    });
  }

  Future<void> _flyTo(LatLng target, double zoom) async {
    if (!_ready) return;
    _cameraAnimation?.stop(canceled: true);
    final animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 750),
    );
    _cameraAnimation = animation;
    final camera = _controller.camera;
    final startCenter = camera.center;
    final startZoom = camera.zoom;
    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeInOutCubic,
    );
    void tick() {
      final t = curve.value;
      _controller.move(
        LatLng(
          startCenter.latitude + (target.latitude - startCenter.latitude) * t,
          startCenter.longitude +
              (target.longitude - startCenter.longitude) * t,
        ),
        startZoom + (zoom - startZoom) * t,
        offset: const Offset(0, 76),
      );
    }

    animation.addListener(tick);
    try {
      await animation.forward().orCancel;
    } on TickerCanceled {
      // A newer draw or page dispose replaced this animation.
    } finally {
      animation.dispose();
      if (identical(_cameraAnimation, animation)) _cameraAnimation = null;
    }
  }

  void _dismissCallout() {
    if (!_calloutVisible) return;
    setState(() => _calloutVisible = false);
  }

  Future<void> _tapMarker(_MapMarker marker) async {
    if (widget.busy || _cycling) return;
    final actionId = marker.actionId;
    if (actionId == null) return;
    await widget.onMarkerAction(actionId, marker.id);
  }

  @override
  Widget build(BuildContext context) {
    final map = _buildMap(context);
    final height = _data.height;
    if (widget.fill || height == null) return map;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(height: height, child: map),
    );
  }

  Widget _buildMap(BuildContext context) {
    final colors = ui.Theme.of(context).colorScheme;
    final markers = <Marker>[
      for (final marker in _data.markers)
        if (marker.kind == 'user')
          Marker(
            point: _gcj(marker.position),
            width: 56,
            height: 56,
            child: const _UserMarker(),
          ),
    ];
    final highlighted = _highlightedId;
    final selected = _calloutVisible ? _selectedId : null;
    final prominent = <Marker>[];
    for (final marker in _data.markers) {
      if (marker.kind == 'user') continue;
      final isSelected = marker.id == selected;
      final isHighlighted = marker.id == selected || marker.id == highlighted;
      (isSelected || isHighlighted ? prominent : markers).add(
        Marker(
          key: ValueKey('plugin-map-marker-${marker.id}'),
          point: _gcj(marker.position),
          width: isSelected ? 300 : 160,
          height: isSelected ? 280 : 78,
          alignment: Alignment.topCenter,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: isSelected
                ? _SelectedMarker(
                    marker: marker,
                    callout: _data.callout,
                    highlighted: true,
                    onTap: () => _tapMarker(marker),
                  )
                : _MerchantMarker(
                    marker: marker,
                    highlighted: isHighlighted,
                    showLabel: marker.id == highlighted,
                    onTap: () => _tapMarker(marker),
                  ),
          ),
        ),
      );
    }
    markers.addAll(prominent);
    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: _gcj(_data.center),
            initialZoom: _data.zoom,
            minZoom: 4,
            maxZoom: 19,
            backgroundColor: const Color(0xFFE8E6E1),
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onTap: (_, _) => _dismissCallout(),
            onMapReady: () {
              _ready = true;
              if (_pendingSequence) {
                _pendingSequence = false;
                _playSequence();
              }
            },
          ),
          children: [
            TileLayer(
              urlTemplate:
                  'https://webrd0{s}.is.autonavi.com/appmaptile'
                  '?lang=zh_cn&size=1&scale=1&style=8&x={x}&y={y}&z={z}',
              subdomains: const ['1', '2', '3', '4'],
              userAgentPackageName: 'com.luotopia.ecosystem',
              maxNativeZoom: 18,
            ),
            MarkerLayer(markers: markers),
          ],
        ),
        Positioned(
          right: 8,
          bottom: 4,
          child: IgnorePointer(
            child: Text(
              '© 高德地图',
              style: TextStyle(
                fontSize: 9,
                color: Colors.black.withValues(alpha: 0.5),
              ),
            ),
          ),
        ),
        if (_cycling)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.border,
                    width: 1,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Text(
                    '正在抽取…',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.foreground,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MapMarker {
  const _MapMarker({
    required this.id,
    required this.position,
    required this.title,
    required this.kind,
    required this.color,
    required this.actionId,
    required this.image,
  });

  final String id, title, kind;
  final LatLng position;
  final String? color, actionId, image;
}

class _Spotlight {
  const _Spotlight({
    required this.candidates,
    required this.selected,
    required this.durationMs,
  });

  final List<String> candidates;
  final String selected;
  final int durationMs;
}

class _Callout {
  const _Callout({
    required this.markerId,
    required this.title,
    required this.lines,
    required this.accent,
  });

  final String markerId, title;
  final List<String> lines;
  final String? accent;
}

class _MapData {
  const _MapData({
    required this.center,
    required this.zoom,
    required this.height,
    required this.markers,
    required this.focus,
    required this.spotlight,
    required this.callout,
  });

  final LatLng center;
  final double zoom;
  final double? height;
  final List<_MapMarker> markers;
  final String? focus;
  final _Spotlight? spotlight;
  final _Callout? callout;

  _MapMarker? marker(String id) {
    for (final marker in markers) {
      if (marker.id == id) return marker;
    }
    return null;
  }

  static _MapData parse(Map<String, dynamic> node) {
    final center = node['center'] as Map<String, dynamic>;
    final rawMarkers = node['markers'] as List? ?? const [];
    final markers = <_MapMarker>[
      for (final raw in rawMarkers)
        _MapMarker(
          id: raw['id'] as String,
          position: LatLng(
            (raw['position']['lat'] as num).toDouble(),
            (raw['position']['lng'] as num).toDouble(),
          ),
          title: raw['title'] as String,
          kind: raw['kind'] as String? ?? 'default',
          color: raw['color'] as String?,
          actionId: raw['actionId'] as String?,
          image: raw['image'] as String?,
        ),
    ];
    final rawSpotlight = node['spotlight'] as Map<String, dynamic>?;
    final rawCallout = node['callout'] as Map<String, dynamic>?;
    return _MapData(
      center: LatLng(
        (center['lat'] as num).toDouble(),
        (center['lng'] as num).toDouble(),
      ),
      zoom: (node['zoom'] as num).toDouble(),
      height: (node['height'] as num?)?.toDouble(),
      markers: markers,
      focus: node['focus'] as String?,
      spotlight: rawSpotlight == null
          ? null
          : _Spotlight(
              candidates: List<String>.from(
                rawSpotlight['candidates'] as List,
              ),
              selected: rawSpotlight['selected'] as String,
              durationMs: (rawSpotlight['durationMs'] as num).round(),
            ),
      callout: rawCallout == null
          ? null
          : _Callout(
              markerId: rawCallout['markerId'] as String,
              title: rawCallout['title'] as String,
              lines: List<String>.from(
                rawCallout['lines'] as List? ?? const [],
              ),
              accent: rawCallout['accent'] as String?,
            ),
    );
  }
}

const _markerColors = {
  'sky': Color(0xFF3B82F6),
  'blue': Color(0xFF2563EB),
  'green': Color(0xFF16A34A),
  'amber': Color(0xFFF59E0B),
  'purple': Color(0xFF9333EA),
  'pink': Color(0xFFEC4899),
  'slate': Color(0xFF64748B),
};

const _calloutAccents = {
  'sky': Color(0xFF3B82F6),
  'blue': Color(0xFF2563EB),
  'green': Color(0xFF16A34A),
  'amber': Color(0xFFF59E0B),
  'purple': Color(0xFF9333EA),
  'pink': Color(0xFFEC4899),
  'slate': Color(0xFF64748B),
};

class _UserMarker extends StatelessWidget {
  const _UserMarker();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF2F80ED).withValues(alpha: 0.16),
        ),
        child: Center(
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF2F80ED),
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x552F80ED),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MerchantMarker extends StatelessWidget {
  const _MerchantMarker({
    required this.marker,
    required this.highlighted,
    required this.showLabel,
    required this.onTap,
  });

  final _MapMarker marker;
  final bool highlighted;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _markerColors[marker.color] ?? _markerColors['amber']!;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 26,
            child: showLabel
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0xFF1C1B1F),
                        width: 1.6,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        marker.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1C1B1F),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
          if (showLabel) const SizedBox(height: 2),
          AnimatedScale(
            scale: highlighted ? 1.16 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            alignment: Alignment.bottomCenter,
            child: _PinIcon(
              color: color,
              title: marker.title,
              imageUrl: marker.image,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectedMarker extends StatelessWidget {
  const _SelectedMarker({
    required this.marker,
    required this.callout,
    required this.highlighted,
    required this.onTap,
  });

  final _MapMarker marker;
  final _Callout? callout;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _markerColors[marker.color] ?? _markerColors['amber']!;
    final bubble = callout;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (bubble != null)
          _ComicCallout(
            callout: bubble,
            accent:
                _calloutAccents[bubble.accent] ??
                _calloutAccents[marker.color] ??
                color,
          ),
        if (bubble != null) const SizedBox(height: 2),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedScale(
            scale: highlighted ? 1.22 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            alignment: Alignment.bottomCenter,
            child: _PinIcon(
              color: color,
              title: marker.title,
              imageUrl: marker.image,
              size: 52,
            ),
          ),
        ),
      ],
    );
  }
}

class _PinIcon extends StatelessWidget {
  const _PinIcon({
    required this.color,
    required this.title,
    this.imageUrl,
    this.size = 44,
  });

  final Color color;
  final String title;
  final String? imageUrl;
  final double size;

  String get _initial {
    var name = title.replaceFirst(RegExp(r'^(武汉大学|武大)\s*'), '');
    if (name.isEmpty) name = title;
    final runes = name.runes;
    return runes.isEmpty ? '餐' : String.fromCharCodes([runes.first]);
  }

  Widget _fallbackBadge() {
    return Center(
      child: Text(
        _initial,
        maxLines: 1,
        style: TextStyle(
          fontSize: size * 0.23,
          height: 1,
          fontWeight: FontWeight.w800,
          color: color,
          fontFamily: 'sans-serif',
          fontFamilyFallback: const [
            'Noto Sans CJK SC',
            'Noto Sans SC',
            'Roboto',
          ],
        ),
      ),
    );
  }

  Widget _badge() {
    final fallback = _fallbackBadge();
    final url = imageUrl;
    if (url == null) return fallback;
    return ClipOval(
      child: PluginImage(
        url: url,
        width: size * 0.52,
        height: size * 0.52,
        fallback: fallback,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Icon(
          Icons.location_on,
          size: size,
          color: color,
          shadows: const [
            Shadow(
              color: Color(0x44000000),
              blurRadius: 6,
              offset: Offset(0, 3),
            ),
          ],
        ),
        Positioned(
          top: size * 0.16,
          child: Container(
            width: size * 0.52,
            height: size * 0.52,
            padding: const EdgeInsets.all(1.5),
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: _badge(),
          ),
        ),
      ],
    );
  }
}

class _ComicCallout extends StatelessWidget {
  const _ComicCallout({required this.callout, required this.accent});

  final _Callout callout;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 480),
      curve: Curves.elasticOut,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 280),
            padding: const EdgeInsets.fromLTRB(15, 11, 15, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFF1C1B1F),
                width: 2.4,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        callout.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF141414),
                        ),
                      ),
                    ),
                  ],
                ),
                for (final line in callout.lines)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF4A4A4A),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          CustomPaint(
            size: const Size(26, 14),
            painter: _BubbleTailPainter(
              fill: Colors.white,
              border: const Color(0xFF1C1B1F),
            ),
          ),
        ],
      ),
      builder: (context, value, child) {
        final clamped = value.clamp(0.0, 1.0);
        return Opacity(
          opacity: clamped,
          child: Transform.scale(
            scale: 0.72 + 0.28 * value.clamp(0.0, 1.4),
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        );
      },
    );
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.fill, required this.border});

  final Color fill, border;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(1, 0)
      ..lineTo(size.width - 1, 0)
      ..lineTo(size.width / 2, size.height - 2)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.border != border;
}

// WGS-84 -> GCJ-02, so real GPS positions and plugin coordinates line up with
// the GCJ-02 based AMap raster tiles.
LatLng _gcj(LatLng point) {
  const a = 6378245.0;
  const ee = 0.00669342162296594323;
  if (point.longitude < 72.004 ||
      point.longitude > 137.8347 ||
      point.latitude < 0.8293 ||
      point.latitude > 55.8271) {
    return point;
  }
  double transformLat(double x, double y) =>
      -100.0 +
      2.0 * x +
      3.0 * y +
      0.2 * y * y +
      0.1 * x * y +
      0.2 * math.sqrt(x.abs()) +
      (20.0 * math.sin(6.0 * x * math.pi) +
          20.0 * math.sin(2.0 * x * math.pi)) *
          2.0 /
          3.0 +
      (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) *
          2.0 /
          3.0 +
      (160.0 * math.sin(y / 12.0 * math.pi) +
          320 * math.sin(y * math.pi / 30.0)) *
          2.0 /
          3.0;
  double transformLng(double x, double y) =>
      300.0 +
      x +
      2.0 * y +
      0.1 * x * x +
      0.1 * x * y +
      0.1 * math.sqrt(x.abs()) +
      (20.0 * math.sin(6.0 * x * math.pi) +
          20.0 * math.sin(2.0 * x * math.pi)) *
          2.0 /
          3.0 +
      (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) *
          2.0 /
          3.0 +
      (150.0 * math.sin(x / 12.0 * math.pi) +
          300.0 * math.sin(x / 30.0 * math.pi)) *
          2.0 /
          3.0;
  var latitude = point.latitude;
  var longitude = point.longitude;
  final deltaLat = transformLat(longitude - 105.0, latitude - 35.0);
  final deltaLng = transformLng(longitude - 105.0, latitude - 35.0);
  final radLat = latitude / 180.0 * math.pi;
  var magic = math.sin(radLat);
  magic = 1 - ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  final dLat = (deltaLat * 180.0) /
      ((a * (1 - ee)) / (magic * sqrtMagic) * math.pi);
  final dLng = (deltaLng * 180.0) /
      (a / sqrtMagic * math.cos(radLat) * math.pi);
  return LatLng(latitude + dLat, longitude + dLng);
}
