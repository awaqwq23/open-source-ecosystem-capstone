import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';

/// 信息源定义仓库。当前仅保存前端选择，服务端同步尚未接入。
const defaultInfoRepository = 'Enchograph/luotopia-plugins';

class InfoRepoSources {
  const InfoRepoSources({required this.selected, required this.custom});

  final Set<String> selected;
  final List<String> custom;
}

String normalizeInfoRepositoryInput(String input) {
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
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  if (!RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(value)) {
    throw const FormatException('请输入 owner/repo 或 GitHub 仓库地址');
  }
  return value;
}

class InfoRepoSourcesNotifier extends Notifier<InfoRepoSources> {
  static const _key = 'info.sourceRepositories';

  @override
  InfoRepoSources build() {
    final raw = ref.read(sharedPreferencesProvider)?.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is Map) {
          return InfoRepoSources(
            selected: (data['selected'] as List? ?? const [])
                .whereType<String>()
                .toSet(),
            custom: (data['custom'] as List? ?? const [])
                .whereType<String>()
                .toList(),
          );
        }
      } catch (_) {
        // 持久化数据损坏时退回默认仓库，不影响页面。
      }
    }
    return const InfoRepoSources(
      selected: {defaultInfoRepository},
      custom: [],
    );
  }

  void _save(InfoRepoSources value) {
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
    _save(InfoRepoSources(selected: next, custom: state.custom));
  }

  String addCustom(String input) {
    final repo = normalizeInfoRepositoryInput(input);
    final custom = [...state.custom];
    if (repo != defaultInfoRepository && !custom.contains(repo)) {
      custom.add(repo);
    }
    _save(
      InfoRepoSources(
        selected: {...state.selected, repo},
        custom: custom,
      ),
    );
    return repo;
  }

  void removeCustom(String repo) {
    final custom = state.custom.where((entry) => entry != repo).toList();
    _save(
      InfoRepoSources(
        selected: {...state.selected}..remove(repo),
        custom: custom,
      ),
    );
  }
}

final infoRepoSourcesProvider =
    NotifierProvider<InfoRepoSourcesNotifier, InfoRepoSources>(
      InfoRepoSourcesNotifier.new,
    );
