import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _disabledFeedsKey = 'info.disabledFeeds';

/// 本地记录“不想在信息页看到”的源；新源默认可见。
class InfoSelectionController extends StateNotifier<Set<String>> {
  InfoSelectionController() : super(const <String>{}) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    state = (prefs.getStringList(_disabledFeedsKey) ?? const <String>[])
        .toSet();
  }

  bool isEnabled(String feedId) => !state.contains(feedId);

  Future<void> setEnabled(String feedId, bool enabled) async {
    final next = {...state};
    if (enabled) {
      next.remove(feedId);
    } else {
      next.add(feedId);
    }
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_disabledFeedsKey, next.toList(growable: false));
  }

  Future<void> setAll(Iterable<String> feedIds, bool enabled) async {
    final next = enabled ? <String>{} : feedIds.toSet();
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_disabledFeedsKey, next.toList(growable: false));
  }
}

final infoSelectionProvider =
    StateNotifierProvider<InfoSelectionController, Set<String>>((ref) {
      return InfoSelectionController();
    });
