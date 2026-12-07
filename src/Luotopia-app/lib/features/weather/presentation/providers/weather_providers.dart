import 'package:luotopia/features/weather/data/campus_weather.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/unified_pull/data/pull_response.dart';
import 'package:luotopia/features/unified_pull/domain/pull_service.dart';
import 'package:luotopia/features/unified_pull/data/pull_state_store.dart';
import 'package:luotopia/features/unified_pull/presentation/providers/pull_providers.dart';

class WeatherState {
  final WeatherBlock? weather;
  final bool loading;
  final bool failed;

  const WeatherState({this.weather, this.loading = false, this.failed = false});
}

final weatherProvider = StateNotifierProvider<WeatherNotifier, WeatherState>((
  ref,
) {
  final pullService = ref.read(unifiedPullServiceProvider);
  final stateStore = ref.read(pullStateStoreProvider);
  return WeatherNotifier(pullService, stateStore);
});

class WeatherNotifier extends StateNotifier<WeatherState> {
  WeatherNotifier(this._pullService, this._stateStore)
    : super(WeatherState(weather: _stateStore.readWeather()));

  final UnifiedPullService _pullService;
  final PullStateStore _stateStore;

  DateTime? _lastAttempt;

  Future<void> refreshIfNeeded() async {
    final now = DateTime.now();
    final cachedAt = state.weather?.cachedAt;
    if (cachedAt != null) {
      final age = now.difference(
        DateTime.fromMillisecondsSinceEpoch(cachedAt * 1000),
      );
      if (!age.isNegative && age < const Duration(minutes: 15)) return;
    }
    final last = _lastAttempt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (state.loading) return;
    _lastAttempt = DateTime.now();
    state = WeatherState(weather: state.weather, loading: true);
    final result = await _pullService.pullPublicScoped(
      trigger: 'manual',
      scopes: const ['weather'],
    );
    if (!mounted) return;
    final fresh = result.response?.weather;
    if (result.isSuccess && fresh?.data != null) {
      state = WeatherState(weather: fresh);
      return;
    }
    try {
      final campus = await fetchCampusWeather();
      if (!mounted) return;
      await _stateStore.apply(PullResponse(weather: campus));
      if (mounted) state = WeatherState(weather: campus);
    } catch (_) {
      if (!mounted) return;
      state = WeatherState(
        weather: _stateStore.readWeather() ?? state.weather,
        failed: true,
      );
    }
  }
}
