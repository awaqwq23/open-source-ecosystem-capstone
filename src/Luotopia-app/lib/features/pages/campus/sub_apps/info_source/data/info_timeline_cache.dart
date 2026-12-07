import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 信息时间线首屏的磁盘缓存。
///
/// 冷启动或切换标签时先展示上次结果，再由网络请求覆盖；缓存失败不影响阅读。
class InfoTimelineCache {
  InfoTimelineCache({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  static const _folder = 'info-cache';
  static const _fileName = 'timeline.json';
  static const _pendingName = 'timeline.pending.json';
  static const _version = 1;
  static const _maxEntries = 12;
  static const _maxBytes = 2 * 1024 * 1024;

  final Future<Directory> Function() _directory;
  Map<String, _Entry>? _entries;
  bool _failed = false;
  Future<void> _writes = Future.value();

  Future<File> _file() async {
    final base = await _directory();
    return File('${base.path}/$_folder/$_fileName');
  }

  Future<Map<String, _Entry>> _load() async {
    final loaded = _entries;
    if (loaded != null) return loaded;
    final result = <String, _Entry>{};
    if (!_failed) {
      try {
        final file = await _file();
        if (await file.exists() && await file.length() <= _maxBytes) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map) {
            final entries = decoded['entries'];
            if (entries is Map) {
              for (final item in entries.entries) {
                final key = item.key;
                final value = item.value;
                if (key is! String || value is! Map) continue;
                final savedAt = (value['saved_at'] as num?)?.toInt();
                final payload = value['payload'];
                if (savedAt == null || payload is! Map) continue;
                result[key] = _Entry(
                  savedAt: savedAt,
                  payload: Map<String, dynamic>.from(payload),
                );
              }
            }
          }
        }
      } catch (_) {
        _failed = true;
      }
    }
    _entries = result;
    return result;
  }

  Future<Map<String, dynamic>?> read(String key) async {
    final entries = await _load();
    return entries[key]?.payload;
  }

  Future<void> write(String key, Map<String, dynamic> payload) {
    return _enqueue(() async {
      final entries = await _load();
      entries[key] = _Entry(
        savedAt: DateTime.now().millisecondsSinceEpoch,
        payload: payload,
      );
      _evict(entries, _maxEntries);
      await _persist(entries);
    });
  }

  Future<void> remove(String key) {
    return _enqueue(() async {
      final entries = await _load();
      if (entries.remove(key) == null) return;
      await _persist(entries);
    });
  }

  Future<void> clear() {
    return _enqueue(() async {
      _entries = <String, _Entry>{};
      try {
        final file = await _file();
        if (await file.exists()) await file.delete();
      } catch (_) {
        _failed = true;
      }
    });
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _writes.then((_) => action()).catchError((_) {});
    _writes = next;
    return next;
  }

  Future<void> _persist(Map<String, _Entry> entries) async {
    if (_failed) return;
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      var text = _encode(entries);
      while (utf8.encode(text).length > _maxBytes && entries.length > 1) {
        _evict(entries, entries.length - 1);
        text = _encode(entries);
      }
      if (utf8.encode(text).length > _maxBytes) return;
      final pending = File('${file.parent.path}/$_pendingName');
      await pending.writeAsString(text, flush: true);
      try {
        await pending.rename(file.path);
      } on FileSystemException {
        if (await file.exists()) await file.delete();
        await pending.rename(file.path);
      }
    } catch (_) {
      _failed = true;
    }
  }

  String _encode(Map<String, _Entry> entries) {
    return jsonEncode({
      'version': _version,
      'entries': entries.map(
        (key, value) => MapEntry(key, {
          'saved_at': value.savedAt,
          'payload': value.payload,
        }),
      ),
    });
  }

  void _evict(Map<String, _Entry> entries, int keep) {
    if (entries.length <= keep) return;
    final ordered = entries.entries.toList()
      ..sort((a, b) => b.value.savedAt.compareTo(a.value.savedAt));
    entries
      ..clear()
      ..addEntries(ordered.take(keep));
  }
}

class _Entry {
  const _Entry({required this.savedAt, required this.payload});

  final int savedAt;
  final Map<String, dynamic> payload;
}
