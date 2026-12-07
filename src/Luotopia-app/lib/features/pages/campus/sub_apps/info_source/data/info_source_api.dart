import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/data/info_timeline_cache.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/unified_pull/presentation/providers/pull_providers.dart';
import 'package:luotopia/shared/data/api_client.dart';
import 'package:luotopia/shared/data/ttl_cache.dart';

/// 信息源 HTTP 层，复用统一 apiClientProvider。
class InfoSourceApi {
  InfoSourceApi(this._api);

  static const String _base = '/api/v1/info';

  final ApiClient _api;

  final _feedsCache = TtlCache<String, List<InfoFeed>>(
    ttl: const Duration(minutes: 2),
  );
  final _articleCache = TtlCache<int, InfoArticle>(
    ttl: const Duration(minutes: 30),
    maxEntries: 32,
  );
  final _timelineCache = TtlCache<String, InfoArticlePageResult>(
    ttl: const Duration(seconds: 45),
    maxEntries: 48,
  );
  final _feedItemsCache = TtlCache<String, InfoArticlePageResult>(
    ttl: const Duration(seconds: 60),
    maxEntries: 48,
  );
  final _timelineDisk = InfoTimelineCache();

  Future<List<InfoFeed>> listFeeds({bool refresh = false}) async {
    if (!refresh) {
      final cached = _feedsCache.read('feeds');
      if (cached != null) return cached;
    }
    final json = await _api.get('$_base/feeds');
    final feeds = (json['feeds'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => InfoFeed.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
    _feedsCache.write('feeds', feeds);
    return feeds;
  }

  Future<InfoFeed> getFeed(String feedId) async {
    final json = await _api.get('$_base/feeds/$feedId');
    final feed = json['feed'];
    if (feed is Map) {
      return InfoFeed.fromJson(Map<String, dynamic>.from(feed));
    }
    throw const FormatException('信息源数据格式异常');
  }

  Future<InfoArticlePageResult> listArticles(
    String feedId, {
    String cursor = '',
    int limit = 20,
    String query = '',
    bool refresh = false,
  }) async {
    final key = '$feedId|$cursor|$limit|$query';
    if (!refresh) {
      final cached = _feedItemsCache.read(key);
      if (cached != null) return cached;
    }
    final params = <String, String>{'limit': '$limit'};
    if (cursor.isNotEmpty) params['cursor'] = cursor;
    if (query.isNotEmpty) params['q'] = query;
    final path = Uri(
      path: '$_base/feeds/$feedId/items',
      queryParameters: params,
    ).toString();
    final page = _parseArticlePage(await _api.get(path));
    _feedItemsCache.write(key, page);
    return page;
  }

  Future<InfoArticlePageResult> listTimeline({
    Iterable<String> sourceIds = const [],
    String platform = '',
    String cursor = '',
    int limit = 20,
    String query = '',
    bool refresh = false,
  }) async {
    final sources = sourceIds.where((id) => id.isNotEmpty).join(',');
    final key = '$sources|$platform|$cursor|$limit|$query';
    if (!refresh) {
      final cached = _timelineCache.read(key);
      if (cached != null) return cached;
    }
    final params = <String, String>{'limit': '$limit'};
    if (cursor.isNotEmpty) params['cursor'] = cursor;
    if (query.isNotEmpty) params['q'] = query;
    if (platform.isNotEmpty) params['platform'] = platform;
    if (sources.isNotEmpty) params['sources'] = sources;
    final path = Uri(
      path: '$_base/timeline',
      queryParameters: params,
    ).toString();
    final page = _parseArticlePage(await _api.get(path));
    _timelineCache.write(key, page);
    if (cursor.isEmpty && query.isEmpty) {
      unawaited(
        _timelineDisk.write(
          _timelineDiskKey(sources, platform, limit),
          page.toJson(),
        ),
      );
    }
    return page;
  }

  Future<InfoArticlePageResult?> readCachedTimeline({
    Iterable<String> sourceIds = const [],
    String platform = '',
    int limit = 20,
  }) async {
    final sources = sourceIds.where((id) => id.isNotEmpty).join(',');
    final payload = await _timelineDisk.read(
      _timelineDiskKey(sources, platform, limit),
    );
    if (payload == null) return null;
    try {
      return InfoArticlePageResult.fromJson(payload);
    } catch (_) {
      return null;
    }
  }

  String _timelineDiskKey(String sources, String platform, int limit) {
    return '$sources|$platform|$limit';
  }

  InfoArticlePageResult _parseArticlePage(Map<String, dynamic> json) {
    final items = json['items'] as List? ?? const [];
    return InfoArticlePageResult(
      items: items
          .whereType<Map>()
          .map(
            (item) =>
                InfoArticleSummary.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
      nextCursor: (json['next_cursor'] as String?) ?? '',
    );
  }

  Future<InfoArticle> getArticle(int articleId, {bool refresh = false}) async {
    if (!refresh) {
      final cached = _articleCache.read(articleId);
      if (cached != null) return cached;
    }
    final json = await _api.get('$_base/items/$articleId');
    final article = json['article'];
    if (article is Map) {
      final parsed = InfoArticle.fromJson(Map<String, dynamic>.from(article));
      _articleCache.write(articleId, parsed);
      return parsed;
    }
    throw const FormatException('文章数据格式异常');
  }

  void clearCache() {
    _feedsCache.clear();
    _articleCache.clear();
    _timelineCache.clear();
    _feedItemsCache.clear();
  }
}

final infoSourceApiProvider = Provider<InfoSourceApi>((ref) {
  return InfoSourceApi(ref.read(apiClientProvider));
});
