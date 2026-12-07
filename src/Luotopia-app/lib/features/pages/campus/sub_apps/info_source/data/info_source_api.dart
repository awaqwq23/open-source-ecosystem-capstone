import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';
import 'package:luotopia/features/unified_pull/presentation/providers/pull_providers.dart';
import 'package:luotopia/shared/data/api_client.dart';

/// 信息源 HTTP 层，复用统一 apiClientProvider。
class InfoSourceApi {
  InfoSourceApi(this._api);

  static const String _base = '/api/v1/info';

  final ApiClient _api;

  Future<List<InfoFeed>> listFeeds() async {
    final json = await _api.get('$_base/feeds');
    final feeds = json['feeds'] as List? ?? const [];
    return feeds
        .whereType<Map>()
        .map((item) => InfoFeed.fromJson(Map<String, dynamic>.from(item)))
        .toList(growable: false);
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
  }) async {
    final params = <String, String>{'limit': '$limit'};
    if (cursor.isNotEmpty) params['cursor'] = cursor;
    if (query.isNotEmpty) params['q'] = query;
    final path = Uri(
      path: '$_base/feeds/$feedId/items',
      queryParameters: params,
    ).toString();
    return _parseArticlePage(await _api.get(path));
  }

  Future<InfoArticlePageResult> listTimeline({
    Iterable<String> sourceIds = const [],
    String platform = '',
    String cursor = '',
    int limit = 20,
    String query = '',
  }) async {
    final params = <String, String>{'limit': '$limit'};
    if (cursor.isNotEmpty) params['cursor'] = cursor;
    if (query.isNotEmpty) params['q'] = query;
    if (platform.isNotEmpty) params['platform'] = platform;
    final sources = sourceIds.where((id) => id.isNotEmpty).join(',');
    if (sources.isNotEmpty) params['sources'] = sources;
    final path = Uri(
      path: '$_base/timeline',
      queryParameters: params,
    ).toString();
    return _parseArticlePage(await _api.get(path));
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

  Future<InfoArticle> getArticle(int articleId) async {
    final json = await _api.get('$_base/items/$articleId');
    final article = json['article'];
    if (article is Map) {
      return InfoArticle.fromJson(Map<String, dynamic>.from(article));
    }
    throw const FormatException('文章数据格式异常');
  }
}

final infoSourceApiProvider = Provider<InfoSourceApi>((ref) {
  return InfoSourceApi(ref.read(apiClientProvider));
});
