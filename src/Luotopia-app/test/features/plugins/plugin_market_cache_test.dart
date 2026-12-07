import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/plugins/data/plugin_market_cache.dart';

void main() {
  late Directory directory;
  late PluginMarketCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('luotopia-market-cache');
    cache = PluginMarketCache(directory);
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('round-trips snapshots and content-addressed blobs', () async {
    final snapshot = {
      'schema': 1,
      'repo@main': {
        'plugins': [
          {'id': 'org.example.study-time'},
        ],
      },
    };
    await cache.writeSnapshots(snapshot);
    expect(await cache.readSnapshots(), snapshot);

    const sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    await cache.writeBlob(sha, 'globalThis.luotopiaPlugin = {};');
    expect(await cache.readBlob(sha), 'globalThis.luotopiaPlugin = {};');
    expect(await cache.readBlob('../outside'), isNull);

    await cache.deleteBlob(sha);
    expect(await cache.readBlob(sha), isNull);
  });
}
