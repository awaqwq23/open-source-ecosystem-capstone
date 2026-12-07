import 'package:luotopia/features/whu_auth/data/whu_auth_storage.dart';
import 'package:luotopia/features/whu_auth/domain/models/whu_auth_snapshot.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class WhuSessionReporter {
  const WhuSessionReporter(this._storage);

  final WhuAuthStorage _storage;

  static const _deviceIdKey = 'openclaw.device_id';
  static const _uuid = Uuid();

  WhuAuthSnapshot? snapshot(SharedPreferences? preferences) {
    return _storage.readSnapshot(preferences);
  }

  String ensureDeviceId(SharedPreferences? preferences) {
    final existing = preferences?.getString(_deviceIdKey);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing;
    }
    final generated = _uuid.v4();
    preferences?.setString(_deviceIdKey, generated);
    return generated;
  }
}
