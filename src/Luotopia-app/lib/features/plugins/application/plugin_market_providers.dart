import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';

import '../data/plugin_market_service.dart';

final pluginMarketServiceProvider = Provider<PluginMarketService>(
  (ref) => PluginMarketService(),
);

class MarketRepoSources {
  const MarketRepoSources({required this.selected, required this.custom});

  final Set<String> selected;
  final List<String> custom;

  bool isSelected(String repo) => selected.contains(repo);
}

class PluginMarketRepoSourcesNotifier extends Notifier<MarketRepoSources> {
  static const _key = 'plugin_market_repo_sources_v1';

  @override
  MarketRepoSources build() {
    final raw = ref.watch(sharedPreferencesProvider)?.getString(_key);
    if (raw != null) {
      try {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        return MarketRepoSources(
          selected: (data['selected'] as List? ?? const [])
              .cast<String>()
              .toSet(),
          custom: (data['custom'] as List? ?? const []).cast<String>().toList(),
        );
      } catch (_) {
        // 持久化数据损坏时退回默认仓库，不影响使用。
      }
    }
    return MarketRepoSources(
      selected: {PluginMarketService.defaultRepository},
      custom: const [],
    );
  }

  void _save(MarketRepoSources value) {
    state = value;
    ref
        .read(sharedPreferencesProvider)
        ?.setString(
          _key,
          jsonEncode({
            'selected': value.selected.toList(),
            'custom': value.custom,
          }),
        );
  }

  void toggle(String repo, bool selected) {
    final next = {...state.selected};
    if (selected) {
      next.add(repo);
    } else {
      next.remove(repo);
    }
    _save(MarketRepoSources(selected: next, custom: state.custom));
  }

  String addCustom(String input) {
    final repo = normalizeMarketRepoInput(input);
    final custom = [...state.custom];
    if (repo != PluginMarketService.defaultRepository &&
        !custom.contains(repo)) {
      custom.add(repo);
    }
    _save(
      MarketRepoSources(selected: {...state.selected, repo}, custom: custom),
    );
    return repo;
  }

  void removeCustom(String repo) {
    final custom = state.custom.where((entry) => entry != repo).toList();
    _save(
      MarketRepoSources(
        selected: {...state.selected}..remove(repo),
        custom: custom,
      ),
    );
  }
}

final pluginMarketRepoSourcesProvider =
    NotifierProvider<PluginMarketRepoSourcesNotifier, MarketRepoSources>(
      PluginMarketRepoSourcesNotifier.new,
    );

String normalizeMarketRepoInput(String input) {
  var value = input.trim();
  for (final prefix in const [
    'https://github.com/',
    'http://github.com/',
    'github.com/',
  ]) {
    if (value.startsWith(prefix)) {
      value = value.substring(prefix.length);
      break;
    }
  }
  if (value.endsWith('.git')) {
    value = value.substring(0, value.length - 4);
  }
  if (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return PluginMarketService.repository(value);
}
