import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../domain/plugin_error.dart';
import '../domain/plugin_manifest.dart';
import '../domain/plugin_source.dart';
import '../runtime/plugin_http.dart'
    show isPublicPluginAddress, startPinnedHttpsConnection;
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

/// Reads plugins from a Git repository. A plugin folder is the package:
/// `function-plugins/<id>/manifest.json`, `main.js` and `LICENSE.txt` are
/// fetched directly from Git; there is no catalogue file to keep in sync.
class PluginMarketService {
  static const defaultRef = 'main';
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
  static const _limits = {
    'manifest.json': 64 * 1024,
    'main.js': 2 * 1024 * 1024,
    'LICENSE.txt': 1024 * 1024,
  };
  static const _cacheTtl = Duration(minutes: 10);
  final _cache = <String, _CachedPlugins>{};
  final _packages = <String, PluginPackage>{};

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
    final tree = await _tree(targetRepo, targetRef);
    final plugins = <MarketPlugin>[];
    for (final entry in tree.entries) {
      final manifestFile = entry.value['manifest.json']!;
      try {
        final text = await _blobText(
          targetRepo,
          manifestFile.sha,
          _limits['manifest.json']!,
        );
        final manifest = PluginManifest.fromJson(jsonDecode(text));
        if (manifest.id != entry.key) continue;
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
    return _cache[key]!.plugins;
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

  Future<Map<String, Map<String, MarketFile>>> _tree(
    String repo,
    String ref,
  ) async {
    final raw = await _getJson(
      _api('/repos/$repo/git/trees/${Uri.encodeComponent(ref)}', {
        'recursive': '1',
      }),
      limit: 4 * 1024 * 1024,
    );
    final root = pluginObject(raw, 'NETWORK_ERROR');
    if (root['truncated'] == true) return _treeFromContents(repo, ref);
    return parseFunctionTree(root);
  }

  Future<Map<String, Map<String, MarketFile>>> _treeFromContents(
    String repo,
    String ref,
  ) async {
    final raw = await _getJson(
      _api('/repos/$repo/contents/$_folder', {'ref': ref}),
      limit: 1024 * 1024,
    );
    requirePlugin(raw is List, '仓库目录格式不正确', 'NETWORK_ERROR');
    final result = <String, Map<String, MarketFile>>{};
    for (final entry in raw as List) {
      if (entry is! Map || entry['type'] != 'dir') continue;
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
    return result;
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
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      pluginFail('NETWORK_ERROR', '仓库文件不是 UTF-8');
    }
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
