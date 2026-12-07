import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:path_provider/path_provider.dart';
import '../domain/plugin_error.dart';
import '../domain/plugin_manifest.dart';
import '../domain/plugin_source.dart';
import '../runtime/plugin_http.dart'
    show isPublicPluginAddress, startPinnedHttpsConnection;
import 'plugin_market_cache.dart';
import 'plugin_package.dart';

class MarketFile {
  const MarketFile(this.sha, this.size);
  final String sha;
  final int size;
}

class MarketPlugin {
  const MarketPlugin({
    required this.repo,
    required this.ref,
    required this.id,
    required this.path,
    required this.files,
    required this.manifest,
    required this.manifestText,
  });
  final String repo, ref, id, path;
  final Map<String, MarketFile> files;
  final PluginManifest manifest;
  final String manifestText;
  String get version => manifest.version;
}

class _MarketResponse {
  const _MarketResponse(this.bytes, this.headers);
  final Uint8List bytes;
  final Map<String, String> headers;
}

class _CachedPlugins {
  _CachedPlugins(this.fetchedAt, this.plugins);
  final DateTime fetchedAt;
  final List<MarketPlugin> plugins;
}

class _RepoTree {
  const _RepoTree({required this.plugins, this.published});

  final Map<String, Map<String, MarketFile>> plugins;
  final MarketFile? published;
}

/// Reads plugins from a Git repository. A plugin folder is the package:
/// `function-plugins/<id>/manifest.json`, `main.js` and `LICENSE.txt` are
/// fetched directly from Git; there is no catalogue file to keep in sync.
class PluginMarketService {
  PluginMarketService({Future<Directory> Function()? cacheDirectory})
    : _cacheDirectory = cacheDirectory ?? getApplicationSupportDirectory;

  static const defaultRef = 'main';
  final Future<Directory> Function() _cacheDirectory;
  PluginMarketCache? _diskCache;
  bool _diskCacheFailed = false;
  final _blobCache = <String, String>{};
  int _blobBytes = 0;
  static const _maxMemoryBlobs = 48;
  static const _maxMemoryBlobBytes = 8 * 1024 * 1024;
  static String get defaultRepository =>
      repository(_env('LUOTOPIA_PLUGIN_REPOSITORY'));
  static String _env(String key) {
    try {
      final value = dotenv.env[key]?.trim();
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {
      // dotenv is not loaded in some unit tests; report the missing key below.
    }
    pluginFail('INVALID_INPUT', '未配置插件仓库地址 $key');
  }

  static const _folder = 'function-plugins';
  static const _requiredFiles = {'manifest.json', 'main.js', 'LICENSE.txt'};
  static const _publishedFile = 'published.json';
  static const _publishedLimit = 64 * 1024;
  static const _limits = {
    'manifest.json': 64 * 1024,
    'main.js': 2 * 1024 * 1024,
    'LICENSE.txt': 1024 * 1024,
  };
  static const _cacheTtl = Duration(minutes: 10);
  final _cache = <String, _CachedPlugins>{};
  final _packages = <String, PluginPackage>{};

  Future<PluginMarketCache?> _disk() async {
    if (_diskCacheFailed) return null;
    if (_diskCache != null) return _diskCache;
    try {
      _diskCache = PluginMarketCache(await _cacheDirectory());
      return _diskCache;
    } catch (_) {
      _diskCacheFailed = true;
      return null;
    }
  }

  Future<List<MarketPlugin>?> _readSnapshot(
    String key,
    String repo,
    String ref,
  ) async {
    final cache = await _disk();
    if (cache == null) return null;
    final root = await cache.readSnapshots();
    if (root == null || root['schema'] != 1) return null;
    final entry = root[key];
    if (entry is! Map) return null;
    final rawPlugins = entry['plugins'];
    if (rawPlugins is! List || rawPlugins.length > 200) return null;
    final plugins = <MarketPlugin>[];
    for (final raw in rawPlugins) {
      if (raw is! Map) continue;
      try {
        final id = raw['id'];
        final path = raw['path'];
        final manifestText = raw['manifestText'];
        final rawFiles = raw['files'];
        if (id is! String ||
            path is! String ||
            manifestText is! String ||
            rawFiles is! Map ||
            path != '$_folder/$id') {
          continue;
        }
        final manifest = PluginManifest.fromJson(jsonDecode(manifestText));
        if (manifest.id != id) continue;
        final files = <String, MarketFile>{};
        for (final name in _requiredFiles) {
          final file = rawFiles[name];
          if (file is! Map) continue;
          final sha = file['sha'];
          final size = file['size'];
          if (sha is String &&
              size is int &&
              size >= 0 &&
              size <= _limits[name]!) {
            files[name] = MarketFile(sha, size);
          }
        }
        if (!_requiredFiles.every(files.containsKey)) continue;
        plugins.add(
          MarketPlugin(
            repo: repo,
            ref: ref,
            id: id,
            path: path,
            files: Map.unmodifiable(files),
            manifest: manifest,
            manifestText: manifestText,
          ),
        );
      } catch (_) {
        // A single corrupt entry must not discard the rest of the snapshot.
      }
    }
    if (plugins.isEmpty) return null;
    plugins.sort((a, b) => a.manifest.name.compareTo(b.manifest.name));
    return List.unmodifiable(plugins);
  }

  Future<void> _writeSnapshot(String key, List<MarketPlugin> plugins) async {
    final cache = await _disk();
    if (cache == null) return;
    final root = await cache.readSnapshots() ?? <String, dynamic>{};
    final snapshots = Map<String, dynamic>.from(root)..['schema'] = 1;
    snapshots[key] = {
      'fetchedAt': DateTime.now().toUtc().toIso8601String(),
      'plugins': [
        for (final plugin in plugins)
          {
            'id': plugin.id,
            'path': plugin.path,
            'manifestText': plugin.manifestText,
            'files': {
              for (final entry in plugin.files.entries)
                entry.key: {'sha': entry.value.sha, 'size': entry.value.size},
            },
          },
      ],
    };
    final keys = snapshots.keys.where((name) => name != 'schema').toList();
    if (keys.length > 8) {
      keys.sort((a, b) {
        final left = snapshots[a];
        final right = snapshots[b];
        final leftAt = left is Map ? '${left['fetchedAt']}' : '';
        final rightAt = right is Map ? '${right['fetchedAt']}' : '';
        return leftAt.compareTo(rightAt);
      });
      while (keys.length > 8) {
        snapshots.remove(keys.removeAt(0));
      }
    }
    await cache.writeSnapshots(snapshots);
  }

  String? _cachedBlob(String repo, String sha) => _blobCache['$repo@$sha'];

  void _rememberBlob(String repo, String sha, String text) {
    final key = '$repo@$sha';
    if (_blobCache.containsKey(key)) return;
    final size = utf8.encode(text).length;
    if (size > _maxMemoryBlobBytes) return;
    while (_blobCache.isNotEmpty &&
        (_blobCache.length >= _maxMemoryBlobs ||
            _blobBytes + size > _maxMemoryBlobBytes)) {
      final first = _blobCache.keys.first;
      _blobBytes -= utf8.encode(_blobCache.remove(first)!).length;
    }
    _blobCache[key] = text;
    _blobBytes += size;
  }

  static bool _matchesSha(String text, String sha) =>
      _matchesBytes(utf8.encode(text), sha);

  /// GitHub's tree/blob API returns Git object IDs, not plain content hashes.
  static bool _matchesBytes(List<int> bytes, String sha) {
    final input = <int>[...utf8.encode('blob ${bytes.length}\u0000'), ...bytes];
    final digest = sha.length == 64
        ? sha256.convert(input)
        : sha1.convert(input);
    return digest.toString() == sha.toLowerCase();
  }

  static String repository(String input) {
    final value = input.trim();
    requirePlugin(
      RegExp(
            r'^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$',
          ).hasMatch(value) &&
          !{'.', '..'}.contains(value.split('/').last),
      '请输入 GitHub owner/repo，例如 Enchograph/luotopia-plugins',
      'INVALID_INPUT',
    );
    return value;
  }

  static Uri validateUrl(Uri uri) {
    requirePlugin(
      uri.scheme == 'https' &&
          uri.port == 443 &&
          uri.userInfo.isEmpty &&
          uri.fragment.isEmpty &&
          uri.host == 'api.github.com',
      '只允许 GitHub API 的 HTTPS 地址',
      'NETWORK_ERROR',
    );
    return uri;
  }

  /// Parses the recursive Git tree into plugin folders. Incomplete folders are
  /// ignored so a work-in-progress directory cannot break the whole market.
  static Map<String, Map<String, MarketFile>> parseFunctionTree(Object? raw) {
    final root = pluginObject(raw, 'NETWORK_ERROR');
    final tree = root['tree'];
    requirePlugin(tree is List, '仓库目录格式不正确', 'NETWORK_ERROR');
    final result = <String, Map<String, MarketFile>>{};
    for (final item in tree as List) {
      if (item is! Map) continue;
      if (item['type'] != 'blob') continue;
      final path = item['path'];
      if (path is! String) continue;
      final parts = path.split('/');
      if (parts.length != 3 || parts.first != _folder) continue;
      final id = parts[1];
      final name = parts[2];
      if (!RegExp(r'^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$').hasMatch(id)) {
        continue;
      }
      if (!_requiredFiles.contains(name)) continue;
      final sha = item['sha'];
      final size = item['size'];
      requirePlugin(
        sha is String && size is int && size >= 0,
        '仓库文件信息不完整',
        'NETWORK_ERROR',
      );
      if (size > _limits[name]!) continue;
      result.putIfAbsent(id, () => {})[name] = MarketFile(sha, size);
    }
    result.removeWhere((_, files) => !_requiredFiles.every(files.containsKey));
    return result;
  }

  Future<List<MarketPlugin>> listFunctionPlugins({
    String? repo,
    String? ref,
    bool refresh = false,
  }) async {
    final targetRepo = repo ?? defaultRepository;
    final targetRef = ref ?? defaultRef;
    repository(targetRepo);
    final key = '$targetRepo@$targetRef';
    final cached = _cache[key];
    if (!refresh &&
        cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _cacheTtl) {
      return cached.plugins;
    }
    try {
      final tree = await _tree(targetRepo, targetRef);
      final unpublished = await _unpublishedIds(targetRepo, tree.published);
      final plugins = <MarketPlugin>[];
      for (final entry in tree.plugins.entries) {
        final manifestFile = entry.value['manifest.json']!;
        try {
          final text = await _blobText(
            targetRepo,
            manifestFile.sha,
            _limits['manifest.json']!,
          );
          final manifest = PluginManifest.fromJson(jsonDecode(text));
          if (manifest.id != entry.key) continue;
          if (unpublished.contains(manifest.id)) continue;
          plugins.add(
            MarketPlugin(
              repo: targetRepo,
              ref: targetRef,
              id: manifest.id,
              path: '$_folder/${entry.key}',
              files: Map.unmodifiable(entry.value),
              manifest: manifest,
              manifestText: text,
            ),
          );
        } on PluginException catch (error) {
          if (error.code == 'NETWORK_ERROR' ||
              error.code == 'RESOURCE_LIMIT_EXCEEDED') {
            rethrow;
          }
          // A malformed folder is skipped; CI reports it before merge.
        } on FormatException {
          // Invalid JSON is a malformed folder, not a network failure.
        }
      }
      plugins.sort((a, b) => a.manifest.name.compareTo(b.manifest.name));
      _cache[key] = _CachedPlugins(DateTime.now(), List.unmodifiable(plugins));
      await _writeSnapshot(key, plugins);
      return _cache[key]!.plugins;
    } on PluginException catch (error) {
      if (error.code == 'NETWORK_ERROR' ||
          error.code == 'RESOURCE_LIMIT_EXCEEDED') {
        final snapshot = await _readSnapshot(key, targetRepo, targetRef);
        if (snapshot != null) {
          _cache[key] = _CachedPlugins(DateTime.now(), snapshot);
          return snapshot;
        }
      }
      rethrow;
    }
  }

  /// 读取仓库根部的分发元数据；`published: false` 的插件视为仓库中不存在。
  /// 文件缺失或格式不合法时不启用过滤，避免一个坏文件清空整个市场。
  Future<Set<String>> _unpublishedIds(String repo, MarketFile? file) async {
    if (file == null) return const <String>{};
    try {
      final text = await _blobText(repo, file.sha, _publishedLimit);
      final raw = jsonDecode(text);
      if (raw is! Map || raw['schema'] != 1) return const <String>{};
      final plugins = raw['plugins'];
      if (plugins is! Map) return const <String>{};
      return {
        for (final entry in plugins.entries)
          if (entry.key is String && entry.value == false) entry.key as String,
      };
    } on FormatException {
      return const <String>{};
    }
  }

  Future<MarketPlugin?> latestFor(
    String id,
    PluginSourceRef source, {
    bool refresh = false,
  }) async {
    final plugins = await listFunctionPlugins(
      repo: source.repo,
      ref: source.ref,
      refresh: refresh,
    );
    return plugins.where((plugin) => plugin.id == id).firstOrNull;
  }

  Future<PluginPackage> fetchPackage(MarketPlugin plugin) async {
    final key =
        '${plugin.repo}@${plugin.ref}/${plugin.id}/'
        '${plugin.files['manifest.json']!.sha}/'
        '${plugin.files['main.js']!.sha}/'
        '${plugin.files['LICENSE.txt']!.sha}';
    final cached = _packages[key];
    if (cached != null) return cached;
    final script = await _blobText(
      plugin.repo,
      plugin.files['main.js']!.sha,
      _limits['main.js']!,
    );
    final license = await _blobText(
      plugin.repo,
      plugin.files['LICENSE.txt']!.sha,
      _limits['LICENSE.txt']!,
    );
    final package = PluginPackage.fromSource(
      manifestText: plugin.manifestText,
      script: script,
      license: license,
      repo: plugin.repo,
      path: plugin.path,
      ref: plugin.ref,
    );
    requirePlugin(
      package.manifest.id == plugin.id &&
          package.manifest.version == plugin.version,
      '插件内容与仓库清单不一致',
      'INVALID_PACKAGE',
    );
    if (_packages.length >= 16) _packages.remove(_packages.keys.first);
    _packages[key] = package;
    return package;
  }

  Future<_RepoTree> _tree(String repo, String ref) async {
    final raw = await _getJson(
      _api('/repos/$repo/git/trees/${Uri.encodeComponent(ref)}', {
        'recursive': '1',
      }),
      limit: 4 * 1024 * 1024,
    );
    final root = pluginObject(raw, 'NETWORK_ERROR');
    if (root['truncated'] == true) return _treeFromContents(repo, ref);
    return _RepoTree(
      plugins: parseFunctionTree(root),
      published: _parsePublishedEntry(root),
    );
  }

  static MarketFile? _parsePublishedEntry(Object? raw) {
    final root = pluginObject(raw, 'NETWORK_ERROR');
    final tree = root['tree'];
    if (tree is! List) return null;
    for (final item in tree) {
      if (item is! Map || item['type'] != 'blob') continue;
      if (item['path'] != '$_folder/$_publishedFile') continue;
      final sha = item['sha'];
      final size = item['size'];
      if (sha is String &&
          size is int &&
          size >= 0 &&
          size <= _publishedLimit) {
        return MarketFile(sha, size);
      }
    }
    return null;
  }

  Future<_RepoTree> _treeFromContents(String repo, String ref) async {
    final raw = await _getJson(
      _api('/repos/$repo/contents/$_folder', {'ref': ref}),
      limit: 1024 * 1024,
    );
    requirePlugin(raw is List, '仓库目录格式不正确', 'NETWORK_ERROR');
    final result = <String, Map<String, MarketFile>>{};
    MarketFile? published;
    for (final entry in raw as List) {
      if (entry is! Map) continue;
      if (entry['type'] == 'file' && entry['name'] == _publishedFile) {
        final sha = entry['sha'];
        final size = entry['size'];
        if (sha is String &&
            size is int &&
            size >= 0 &&
            size <= _publishedLimit) {
          published = MarketFile(sha, size);
        }
        continue;
      }
      if (entry['type'] != 'dir') continue;
      final id = entry['name'];
      if (id is! String ||
          !RegExp(r'^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$').hasMatch(id)) {
        continue;
      }
      final listing = await _getJson(
        _api('/repos/$repo/contents/$_folder/$id', {'ref': ref}),
        limit: 1024 * 1024,
      );
      if (listing is! List) continue;
      final files = <String, MarketFile>{};
      for (final file in listing) {
        if (file is! Map || file['type'] != 'file') continue;
        final name = file['name'];
        final sha = file['sha'];
        final size = file['size'];
        if (name is String &&
            _requiredFiles.contains(name) &&
            sha is String &&
            size is int &&
            size >= 0 &&
            size <= _limits[name]!) {
          files[name] = MarketFile(sha, size);
        }
      }
      if (_requiredFiles.every(files.containsKey)) result[id] = files;
    }
    return _RepoTree(plugins: result, published: published);
  }

  static Uri _api(String path, [Map<String, String>? query]) =>
      Uri.https('api.github.com', path, query);

  Future<Object?> _getJson(Uri uri, {required int limit}) async {
    final response = await _request(uri, limit);
    try {
      return jsonDecode(utf8.decode(response.bytes));
    } on FormatException {
      pluginFail('NETWORK_ERROR', 'GitHub 返回内容无法解析');
    }
  }

  Future<String> _blobText(String repo, String sha, int limit) async {
    final memory = _cachedBlob(repo, sha);
    if (memory != null) return memory;
    final disk = await _disk();
    if (disk != null) {
      final text = await disk.readBlob(sha);
      if (text != null) {
        if (_matchesSha(text, sha)) {
          _rememberBlob(repo, sha, text);
          return text;
        }
        await disk.deleteBlob(sha);
      }
    }
    final raw = await _getJson(
      _api('/repos/$repo/git/blobs/$sha'),
      limit: limit * 2 + 64 * 1024,
    );
    final blob = pluginObject(raw, 'NETWORK_ERROR');
    requirePlugin(
      blob['encoding'] == 'base64' && blob['content'] is String,
      '仓库文件编码不正确',
      'NETWORK_ERROR',
    );
    final size = blob['size'];
    requirePlugin(
      size is int && size >= 0 && size <= limit,
      '仓库中的插件文件超出大小限制',
      'RESOURCE_LIMIT_EXCEEDED',
    );
    final bytes = base64Decode(
      (blob['content'] as String).replaceAll(RegExp(r'\s'), ''),
    );
    requirePlugin(bytes.length == size, '仓库文件大小与内容不一致', 'NETWORK_ERROR');
    requirePlugin(_matchesBytes(bytes, sha), '仓库文件哈希与目录不一致', 'NETWORK_ERROR');
    final String text;
    try {
      text = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      pluginFail('NETWORK_ERROR', '仓库文件不是 UTF-8');
    }
    _rememberBlob(repo, sha, text);
    if (disk != null) await disk.writeBlob(sha, text);
    return text;
  }

  Future<_MarketResponse> _request(Uri initial, int limit) async {
    final client = HttpClient()..autoUncompress = false;
    client.findProxy = (_) => 'DIRECT';
    try {
      return await (() async {
        var uri = initial;
        for (var redirect = 0; redirect <= 3; redirect++) {
          validateUrl(uri);
          final addresses = await InternetAddress.lookup(uri.host);
          requirePlugin(
            addresses.isNotEmpty && addresses.every(isPublicPluginAddress),
            '禁止连接非公网地址',
            'NETWORK_ERROR',
          );
          final target = uri;
          client.connectionFactory = (url, proxyHost, proxyPort) async {
            requirePlugin(
              url.host == target.host && url.port == 443 && proxyHost == null,
              '连接目标无效',
              'NETWORK_ERROR',
            );
            return startPinnedHttpsConnection(addresses.first, target.host);
          };
          final request = await client.getUrl(uri);
          request.followRedirects = false;
          request.persistentConnection = false;
          request.headers.set('user-agent', 'Luotopia-plugin-market');
          request.headers.set('accept', 'application/vnd.github+json');
          request.headers.set('accept-encoding', 'identity');
          final response = await request.close();
          final headers = <String, String>{};
          response.headers.forEach((name, values) {
            headers[name.toLowerCase()] = values.join(',');
          });
          if ({301, 302, 303, 307, 308}.contains(response.statusCode)) {
            final location = response.headers.value('location');
            requirePlugin(
              redirect < 3 && location != null,
              '下载重定向超限',
              'NETWORK_ERROR',
            );
            uri = uri.resolve(location!);
            await response.listen((_) {}).cancel();
            continue;
          }
          if (response.statusCode == 403 || response.statusCode == 429) {
            final remaining = headers['x-ratelimit-remaining'];
            final reset = int.tryParse(headers['x-ratelimit-reset'] ?? '');
            if (remaining == '0' && reset != null) {
              final at = DateTime.fromMillisecondsSinceEpoch(
                reset * 1000,
              ).toLocal();
              final hour = at.hour.toString().padLeft(2, '0');
              final minute = at.minute.toString().padLeft(2, '0');
              pluginFail(
                'NETWORK_ERROR',
                'GitHub API 配额已用尽，请于 $hour:$minute 后重试',
              );
            }
            pluginFail('NETWORK_ERROR', 'GitHub 请求被拒绝（${response.statusCode}）');
          }
          if (response.statusCode == 404) {
            pluginFail('NETWORK_ERROR', '仓库或插件目录不存在');
          }
          requirePlugin(
            response.statusCode == 200,
            'GitHub 请求失败（${response.statusCode}）',
            'NETWORK_ERROR',
          );
          requirePlugin(
            response.contentLength <= limit,
            '下载内容超过大小限制',
            'RESOURCE_LIMIT_EXCEEDED',
          );
          final output = BytesBuilder(copy: false);
          await for (final chunk in response) {
            requirePlugin(
              output.length + chunk.length <= limit,
              '下载内容超过大小限制',
              'RESOURCE_LIMIT_EXCEEDED',
            );
            output.add(chunk);
          }
          return _MarketResponse(output.takeBytes(), headers);
        }
        pluginFail('NETWORK_ERROR', '重定向超限');
      })().timeout(const Duration(seconds: 30));
    } on PluginException {
      rethrow;
    } catch (_) {
      pluginFail('NETWORK_ERROR', '无法连接 GitHub，请检查网络后重试');
    } finally {
      client.close(force: true);
    }
  }
}
