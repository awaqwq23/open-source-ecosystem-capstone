import 'package:geolocator/geolocator.dart';

/// Foreground device location exposed to external plugins through
/// `host.location.get()`. Returns null when location is unavailable or denied.
class PluginLocation {
  static const _cacheTtl = Duration(seconds: 60);
  static const _deniedTtl = Duration(minutes: 5);
  static const _requestTimeout = Duration(seconds: 10);
  Map<String, dynamic>? _cached;
  DateTime? _cachedAt;
  DateTime? _deniedAt;

  /// Requests the OS foreground permission once when a plugin that declares
  /// `location.read` is opened, so the first render does not race a dialog.
  Future<void> ensurePermission() async {
    if (_cached != null) return;
    try {
      await _ensurePermission().timeout(
        const Duration(seconds: 12),
        onTimeout: () => _deniedAt = DateTime.now(),
      );
    } catch (_) {
      // Location is optional; the plugin renders without a user marker.
    }
  }

  Future<void> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _deniedAt = DateTime.now();
    }
  }

  Future<Map<String, dynamic>?> get() async {
    final cached = _cached;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }
    final deniedAt = _deniedAt;
    if (deniedAt != null &&
        DateTime.now().difference(deniedAt) < _deniedTtl) {
      return null;
    }
    try {
      // The engine request budget is 15s; never let a pending permission
      // dialog keep a plugin render alive past its limit.
      return await _read().timeout(_requestTimeout, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _read() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      _deniedAt = DateTime.now();
      return null;
    }
    if (permission == LocationPermission.deniedForever) {
      _deniedAt = DateTime.now();
      return null;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 6),
      ),
    );
    final result = <String, dynamic>{
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracyMeters': position.accuracy,
    };
    _cached = result;
    _cachedAt = DateTime.now();
    return result;
  }
}
