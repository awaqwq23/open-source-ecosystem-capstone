import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';

final timetableWeekOneProvider =
    NotifierProvider<TimetableWeekOne, Map<String, DateTime>>(
      TimetableWeekOne.new,
    );

class TimetableWeekOne extends Notifier<Map<String, DateTime>> {
  static const _prefix = 'course.weekOne.';

  @override
  Map<String, DateTime> build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs == null) return {};
    final dates = <String, DateTime>{};
    for (final key in prefs.getKeys().where((key) => key.startsWith(_prefix))) {
      final date = DateTime.tryParse(prefs.getString(key) ?? '');
      if (date != null) dates[key.substring(_prefix.length)] = date;
    }
    return dates;
  }

  Future<void> setMonday(String timetableId, DateTime date) async {
    final monday = DateTime(date.year, date.month, date.day - date.weekday + 1);
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs != null &&
        !await prefs.setString(
          '$_prefix$timetableId',
          monday.toIso8601String(),
        )) {
      throw StateError('开学日期保存失败');
    }
    state = {...state, timetableId: monday};
  }
}
