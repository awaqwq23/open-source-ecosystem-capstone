import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/data/info_source_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';

class InfoFeedState {
  const InfoFeedState({
    this.feed,
    this.items = const <InfoArticleSummary>[],
    this.nextCursor = '',
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.loadMoreError,
  });

  const InfoFeedState.initial()
    : feed = null,
      items = const <InfoArticleSummary>[],
      nextCursor = '',
      loading = true,
      loadingMore = false,
      error = null,
      loadMoreError = null;

  final InfoFeed? feed;
  final List<InfoArticleSummary> items;
  final String nextCursor;
  final bool loading;
  final bool loadingMore;
  final String? error;
  final String? loadMoreError;

  bool get hasMore => nextCursor.isNotEmpty;

  static const Object _unset = Object();

  InfoFeedState copyWith({
    InfoFeed? feed,
    List<InfoArticleSummary>? items,
    String? nextCursor,
    bool? loading,
    bool? loadingMore,
    Object? error = _unset,
    Object? loadMoreError = _unset,
  }) {
    return InfoFeedState(
      feed: feed ?? this.feed,
      items: items ?? this.items,
      nextCursor: nextCursor ?? this.nextCursor,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      error: identical(error, _unset) ? this.error : error as String?,
      loadMoreError: identical(loadMoreError, _unset)
          ? this.loadMoreError
          : loadMoreError as String?,
    );
  }
}

class InfoFeedViewModel extends StateNotifier<InfoFeedState> {
  InfoFeedViewModel(this._api, this.feedId)
    : super(const InfoFeedState.initial()) {
    load();
  }

  static const int _pageSize = 20;

  final InfoSourceApi _api;
  final String feedId;

  Future<void> load() async {
    state = state.copyWith(loading: true, error: null, loadMoreError: null);
    try {
      final results = await Future.wait<Object>([
        _api.getFeed(feedId),
        _api.listArticles(feedId, limit: _pageSize),
      ]);
      if (!mounted) return;
      final feed = results[0] as InfoFeed;
      final page = results[1] as InfoArticlePageResult;
      state = InfoFeedState(
        feed: feed,
        items: page.items,
        nextCursor: page.nextCursor,
      );
    } catch (error) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: error.toString());
    }
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || state.nextCursor.isEmpty) return;
    state = state.copyWith(loadingMore: true, loadMoreError: null);
    try {
      final page = await _api.listArticles(
        feedId,
        cursor: state.nextCursor,
        limit: _pageSize,
      );
      if (!mounted) return;
      state = state.copyWith(
        items: [...state.items, ...page.items],
        nextCursor: page.nextCursor,
        loadingMore: false,
      );
    } catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        loadingMore: false,
        loadMoreError: error.toString(),
      );
    }
  }
}

final infoFeedViewModelProvider = StateNotifierProvider.autoDispose
    .family<InfoFeedViewModel, InfoFeedState, String>((ref, feedId) {
      return InfoFeedViewModel(ref.read(infoSourceApiProvider), feedId);
    });
