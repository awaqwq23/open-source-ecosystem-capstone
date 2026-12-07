import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/data/info_source_api.dart';
import 'package:luotopia/features/pages/campus/sub_apps/info_source/domain/models/info_source_models.dart';

class InfoTimelineQuery {
  const InfoTimelineQuery({required this.sources, this.platform = ''});

  final List<String> sources;
  final String platform;

  @override
  bool operator ==(Object other) {
    return other is InfoTimelineQuery &&
        other.platform == platform &&
        listEquals(other.sources, sources);
  }

  @override
  int get hashCode => Object.hash(platform, Object.hashAll(sources));
}

class InfoTimelineState {
  const InfoTimelineState({
    this.items = const <InfoArticleSummary>[],
    this.nextCursor = '',
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.loadMoreError,
  });

  const InfoTimelineState.initial()
    : items = const <InfoArticleSummary>[],
      nextCursor = '',
      loading = true,
      loadingMore = false,
      error = null,
      loadMoreError = null;

  final List<InfoArticleSummary> items;
  final String nextCursor;
  final bool loading;
  final bool loadingMore;
  final String? error;
  final String? loadMoreError;

  bool get hasMore => nextCursor.isNotEmpty;

  static const Object _unset = Object();

  InfoTimelineState copyWith({
    List<InfoArticleSummary>? items,
    String? nextCursor,
    bool? loading,
    bool? loadingMore,
    Object? error = _unset,
    Object? loadMoreError = _unset,
  }) {
    return InfoTimelineState(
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

class InfoTimelineViewModel extends StateNotifier<InfoTimelineState> {
  InfoTimelineViewModel(this._api, this.query)
    : super(const InfoTimelineState.initial()) {
    load();
  }

  static const int _pageSize = 20;

  final InfoSourceApi _api;
  final InfoTimelineQuery query;

  Future<void> load({bool refresh = false}) async {
    if (!refresh && state.items.isEmpty) {
      final cached = await _api.readCachedTimeline(
        sourceIds: query.sources,
        platform: query.platform,
        limit: _pageSize,
      );
      if (!mounted) return;
      if (cached != null && state.items.isEmpty) {
        state = InfoTimelineState(
          items: cached.items,
          nextCursor: cached.nextCursor,
          loading: true,
        );
      }
    }
    state = state.copyWith(loading: true, error: null, loadMoreError: null);
    try {
      final page = await _api.listTimeline(
        sourceIds: query.sources,
        platform: query.platform,
        limit: _pageSize,
        refresh: refresh,
      );
      if (!mounted) return;
      state = InfoTimelineState(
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
      final page = await _api.listTimeline(
        sourceIds: query.sources,
        platform: query.platform,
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

final infoTimelineViewModelProvider = StateNotifierProvider.autoDispose
    .family<InfoTimelineViewModel, InfoTimelineState, InfoTimelineQuery>(
      (ref, query) {
        return InfoTimelineViewModel(ref.read(infoSourceApiProvider), query);
      },
    );
