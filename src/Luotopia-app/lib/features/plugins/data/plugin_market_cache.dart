import 'dart:convert';
import 'dart:io';

/// Best-effort on-disk cache for the plugin repository. The snapshot is only a
/// fallback for discovery; every blob is content-addressed and re-verified by
/// SHA-256 before use.
class PluginMarketCache {
  PluginMarketCache(this.directory);
  final Directory directory;

  static const _snapshotName = 'market-snapshot.json';
  static const _snapshotPending = 'market-snapshot.pending.json';
  static const _blobDirectory = 'blobs';
  static const _maxSnapshotBytes = 4 * 1024 * 1024;
  static const _maxBlobBytes = 2 * 1024 * 1024;
  static const _maxBlobs = 64;
  static const _maxBlobTotalBytes = 16 * 1024 * 1024;
  static final _sha = RegExp(r'^(?:[a-f0-9]{40}|[a-f0-9]{64})$');

  File get _snapshot => File('${directory.path}/$_snapshotName');

  Future<Map<String, dynamic>?> readSnapshots() async {
    try {
      if (!await _snapshot.exists() ||
          await _snapshot.length() > _maxSnapshotBytes) {
        return null;
      }
      final value = jsonDecode(await _snapshot.readAsString());
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> writeSnapshots(Map<String, dynamic> value) async {
    final text = jsonEncode(value);
    if (utf8.encode(text).length > _maxSnapshotBytes) return;
    try {
      await directory.create(recursive: true);
      final pending = File('${directory.path}/$_snapshotPending');
      await pending.writeAsString(text, flush: true);
      try {
        await pending.rename(_snapshot.path);
      } on FileSystemException {
        if (await _snapshot.exists()) await _snapshot.delete();
        await pending.rename(_snapshot.path);
      }
    } catch (_) {
      // The snapshot is disposable; a network refresh can rebuild it.
    }
  }

  Future<String?> readBlob(String sha) async {
    if (!_sha.hasMatch(sha)) return null;
    try {
      final file = File('${directory.path}/$_blobDirectory/$sha.txt');
      if (!await file.exists() || await file.length() > _maxBlobBytes) {
        return null;
      }
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteBlob(String sha) async {
    if (!_sha.hasMatch(sha)) return;
    try {
      final file = File('${directory.path}/$_blobDirectory/$sha.txt');
      if (await file.exists()) await file.delete();
    } catch (_) {
      // A stale cache file can be overwritten or ignored on the next read.
    }
  }

  Future<void> writeBlob(String sha, String text) async {
    if (!_sha.hasMatch(sha)) return;
    if (utf8.encode(text).length > _maxBlobBytes) return;
    try {
      final blobs = Directory('${directory.path}/$_blobDirectory');
      await blobs.create(recursive: true);
      final file = File('${blobs.path}/$sha.txt');
      if (!await file.exists()) {
        await file.writeAsString(text, flush: true);
      }
      await _prune(blobs);
    } catch (_) {
      // Cache writes never fail an install.
    }
  }

  Future<void> _prune(Directory blobs) async {
    try {
      final files = await blobs
          .list()
          .where((entry) => entry is File && entry.path.endsWith('.txt'))
          .cast<File>()
          .toList();
      if (files.length <= _maxBlobs) {
        var total = 0;
        for (final file in files) {
          total += await file.length();
        }
        if (total <= _maxBlobTotalBytes) return;
      }
      final entries = <({File file, DateTime modified, int size})>[];
      for (final file in files) {
        final stat = await file.stat();
        entries.add((file: file, modified: stat.modified, size: stat.size));
      }
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      var total = entries.fold<int>(0, (sum, entry) => sum + entry.size);
      for (final entry in List.of(entries)) {
        if (entries.length <= _maxBlobs && total <= _maxBlobTotalBytes) break;
        try {
          await entry.file.delete();
          total -= entry.size;
          entries.remove(entry);
        } catch (_) {
          // Keep pruning; a locked file can be removed on a later pass.
        }
      }
    } catch (_) {
      // Pruning is best effort.
    }
  }
}
