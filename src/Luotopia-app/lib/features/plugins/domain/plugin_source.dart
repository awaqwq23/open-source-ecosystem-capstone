import 'plugin_error.dart';
import 'plugin_manifest.dart';

/// Where an installed external plugin came from. This is persisted with the
/// plugin so updates can be checked without keeping a remote catalogue.
class PluginSourceRef {
  const PluginSourceRef._({
    required this.repo,
    required this.path,
    required this.ref,
    required this.digest,
  });

  factory PluginSourceRef({
    required String repo,
    required String path,
    required String ref,
    required String digest,
  }) {
    requirePlugin(
      RegExp(
            r'^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$',
          ).hasMatch(repo) &&
          !repo.endsWith('.'),
      '插件来源仓库无效',
      'INVALID_INPUT',
    );
    requirePlugin(
      RegExp(
            r'^[a-z0-9][a-z0-9._-]*(?:/[a-z0-9][a-z0-9._-]*)*$',
          ).hasMatch(path) &&
          !path.contains('..') &&
          path.length <= 200,
      '插件来源路径无效',
      'INVALID_INPUT',
    );
    requirePlugin(
      RegExp(r'^[A-Za-z0-9._/-]{1,100}$').hasMatch(ref) &&
          !ref.startsWith('/') &&
          !ref.contains('..'),
      '插件来源分支无效',
      'INVALID_INPUT',
    );
    requirePlugin(
      RegExp(r'^[a-f0-9]{64}$').hasMatch(digest),
      '插件来源摘要无效',
      'INVALID_INPUT',
    );
    return PluginSourceRef._(repo: repo, path: path, ref: ref, digest: digest);
  }

  final String repo, path, ref, digest;

  Map<String, dynamic> toJson() => {
    'repo': repo,
    'path': path,
    'ref': ref,
    'digest': digest,
  };

  static PluginSourceRef parse(
    Object? value, {
    String code = 'PERSISTENCE_FAILED',
  }) {
    final raw = pluginObject(value, code);
    pluginFields(raw, {'repo', 'path', 'ref', 'digest'}, code);
    try {
      return PluginSourceRef(
        repo: pluginText(raw['repo'], 140, code),
        path: pluginText(raw['path'], 200, code),
        ref: pluginText(raw['ref'], 100, code),
        digest: pluginText(raw['digest'], 64, code),
      );
    } on PluginException {
      rethrow;
    }
  }

  static PluginSourceRef? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    try {
      return parse(value);
    } on PluginException {
      return null;
    }
  }
}
