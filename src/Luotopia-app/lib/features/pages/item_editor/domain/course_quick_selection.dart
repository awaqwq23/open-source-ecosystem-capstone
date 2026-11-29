import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/course_period_schedule.dart';

/// The selected numbers describe a Cartesian product; period gaps stay separate.
class CourseQuickSelection {
  const CourseQuickSelection({
    required this.monday,
    this.weeks = const {},
    this.weekdays = const {},
    this.periods = const {},
  });

  final DateTime? monday;
  final Set<int> weeks;
  final Set<int> weekdays;
  final Set<int> periods;

  factory CourseQuickSelection.fromDrafts(
    List<ItemDraft> drafts,
    DateTime? monday,
  ) {
    final weeks = <int>{};
    final weekdays = <int>{};
    final periods = <int>{};
    for (final draft in drafts) {
      final start = draft.timelineStartAt!;
      final end = draft.timelineEndAt!;
      weekdays.add(start.weekday);
      if (monday != null) {
        final days = DateTime(
          start.year,
          start.month,
          start.day,
        ).difference(monday).inDays;
        if (days >= 0 && days ~/ 7 < 60) weeks.add(days ~/ 7 + 1);
      }
      final startMinute = start.hour * 60 + start.minute;
      final endMinute = end.hour * 60 + end.minute;
      final matching = CoursePeriodSchedule.periods
          .where(
            (p) => p.startMinute >= startMinute && p.endMinute <= endMinute,
          )
          .toList();
      if (matching.isNotEmpty &&
          matching.first.startMinute == startMinute &&
          matching.last.endMinute == endMinute) {
        periods.addAll(matching.map((p) => p.period));
      }
    }
    return CourseQuickSelection(
      monday: monday,
      weeks: weeks,
      weekdays: weekdays,
      periods: periods,
    );
  }

  CourseQuickSelection copyWith({
    DateTime? monday,
    Set<int>? weeks,
    Set<int>? weekdays,
    Set<int>? periods,
  }) => CourseQuickSelection(
    monday: monday ?? this.monday,
    weeks: weeks ?? this.weeks,
    weekdays: weekdays ?? this.weekdays,
    periods: periods ?? this.periods,
  );

  List<ItemDraft> expand(ItemDraft draft) {
    if (monday == null || weeks.isEmpty || weekdays.isEmpty) return [];
    final runs = <List<int>>[];
    for (final p in periods.toList()..sort()) {
      if (runs.isEmpty || runs.last.last + 1 != p) {
        runs.add([p]);
      } else {
        runs.last.add(p);
      }
    }
    final ranges = runs.isEmpty
        ? <List<int>>[
            [
              draft.timelineStartAt!.hour * 60 + draft.timelineStartAt!.minute,
              draft.timelineEndAt!.hour * 60 + draft.timelineEndAt!.minute,
            ],
          ]
        : [
            for (final run in runs)
              [
                CoursePeriodSchedule.period(run.first)!.startMinute,
                CoursePeriodSchedule.period(run.last)!.endMinute,
              ],
          ];
    return [
      for (final week in weeks.toList()..sort())
        for (final weekday in weekdays.toList()..sort())
          for (final range in ranges)
            draft.copyWith(
              scheduleStartAt: _at((week - 1) * 7 + weekday - 1, range.first),
              scheduleEndAt: _at((week - 1) * 7 + weekday - 1, range.last),
              scheduleIsAllDay: false,
            ),
    ];
  }

  DateTime _at(int days, int minute) {
    final date = DateTime(monday!.year, monday!.month, monday!.day + days);
    return DateTime(date.year, date.month, date.day, minute ~/ 60, minute % 60);
  }
}
