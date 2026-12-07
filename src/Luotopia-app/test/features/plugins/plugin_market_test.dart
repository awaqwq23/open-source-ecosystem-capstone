import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/data/plugin_market_service.dart';
import 'package:luotopia/features/plugins/data/plugin_package.dart';
import 'package:luotopia/features/plugins/domain/plugin_manifest.dart';

import 'plugin_manifest_test.dart' show exampleManifest, pluginError;

void main() {
  Map<String, dynamic> file(String path, String sha, int size) => {
    'path': path,
    'type': 'blob',
    'sha': sha,
    'size': size,
  };

  test('groups a Git tree into complete plugin folders', () {
    final tree = {
      'truncated': false,
      'tree': [
        file('function-plugins/org.example.study-time/manifest.json', 'a', 10),
        file('function-plugins/org.example.study-time/main.js', 'b', 20),
        file('function-plugins/org.example.study-time/LICENSE.txt', 'c', 5),
        file('function-plugins/org.example.study-time/README.md', 'd', 5),
        file('function-plugins/org.example.partial/manifest.json', 'e', 10),
        file('function-plugins/org.example.partial/main.js', 'f', 20),
        file(
          'function-plugins/org.example.oversized/main.js',
          'g',
          3 * 1024 * 1024,
        ),
        file('function-plugins/org.example.oversized/manifest.json', 'h', 10),
        file('function-plugins/org.example.oversized/LICENSE.txt', 'i', 5),
        file('other/org.example.ignored/main.js', 'j', 10),
      ],
    };
    final result = PluginMarketService.parseFunctionTree(tree);
    expect(result.keys, ['org.example.study-time']);
    expect(result['org.example.study-time']!['main.js']!.sha, 'b');
    expect(result['org.example.study-time']!['main.js']!.size, 20);
  });

  test('rejects unsafe repository and URL inputs', () {
    expect(
      PluginMarketService.repository('Enchograph/luotopia-plugins'),
      'Enchograph/luotopia-plugins',
    );
    for (final value in [
      'https://github.com/a/b',
      'a/b/../c',
      '../b',
      'a/..',
      'a/b?x=1',
    ]) {
      expect(
        () => PluginMarketService.repository(value),
        throwsA(isA<Exception>()),
      );
    }
    for (final value in [
      'http://api.github.com/a',
      'https://localhost/a',
      'https://github.com/a',
      'https://api.github.com:444/a',
      'https://user:pass@api.github.com/a',
      'https://api.github.com/a#x',
    ]) {
      expect(
        () => PluginMarketService.validateUrl(Uri.parse(value)),
        throwsA(isA<Exception>()),
      );
    }
    expect(
      PluginMarketService.validateUrl(
        Uri.parse('https://api.github.com/repos/a/b'),
      ).host,
      'api.github.com',
    );
  });

  test('builds a source package with a deterministic digest', () {
    final manifest = jsonEncode(exampleManifest());
    final first = PluginPackage.fromSource(
      manifestText: manifest,
      script: 'globalThis.luotopiaPlugin = {};',
      license: 'MIT',
      repo: 'Enchograph/luotopia-plugins',
      path: 'function-plugins/org.example.study-time',
      ref: 'main',
    );
    final second = PluginPackage.fromSource(
      manifestText: manifest,
      script: 'globalThis.luotopiaPlugin = {};',
      license: 'MIT',
      repo: 'Enchograph/luotopia-plugins',
      path: 'function-plugins/org.example.study-time',
      ref: 'main',
    );
    expect(first.digest, hasLength(64));
    expect(first.digest, second.digest);
    expect(first.source!.digest, first.digest);
    expect(first.source!.path, 'function-plugins/org.example.study-time');
    expect(
      () => PluginPackage.fromSource(
        manifestText: manifest,
        script: 'changed();',
        license: 'MIT',
      ),
      returnsNormally,
    );
    expect(
      second.source!.toJson(),
      containsPair('repo', 'Enchograph/luotopia-plugins'),
    );
  });

  test('rejects a malformed source manifest', () {
    final manifest = exampleManifest();
    final text = jsonEncode(manifest).replaceFirst('}', ',"id":"duplicate"}');
    expect(
      () => PluginPackage.fromSource(
        manifestText: text,
        script: 'globalThis.luotopiaPlugin = {};',
        license: 'MIT',
      ),
      throwsA(pluginError('INVALID_PACKAGE')),
    );
  });

  test('compares versions numerically', () {
    expect(comparePluginVersions('1.2.10', '1.2.9'), greaterThan(0));
    expect(comparePluginVersions('2.0.0', '10.0.0'), lessThan(0));
    expect(comparePluginVersions('1.0.0', '1.0.0'), 0);
  });
}
