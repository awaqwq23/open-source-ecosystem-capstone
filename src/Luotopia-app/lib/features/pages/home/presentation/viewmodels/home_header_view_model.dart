import 'package:luotopia/shared/data/repositories/timetable_week_one.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/features/pages/home/domain/models/home_view_data.dart';
import 'package:luotopia/features/pages/home/domain/use_cases/build_home_grid.dart';
import 'package:luotopia/features/pages/home/domain/use_cases/layout_home_items.dart';
import 'package:luotopia/features/pages/settings/domain/models/home_settings.dart';
import 'package:luotopia/features/pages/settings/domain/providers/settings_state_providers.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/date_time_range.dart';

class HomeHeaderState {
  const HomeHeaderState({
    required this.anchor,
    this.selectedDate,
    this.selectedSlotIndex,
  });

  final DateTime anchor;
  final DateTime? selectedDate;
  final int? selectedSlotIndex;

  HomeHeaderState copyWith({
    DateTime? anchor,
    DateTime? selectedDate,
    int? selectedSlotIndex,
    bool clearSelectedSlotIndex = false,
  }) {
    return HomeHeaderState(
      anchor: anchor ?? this.anchor,
      selectedDate: selectedDate ?? this.selectedDate,
      selectedSlotIndex: clearSelectedSlotIndex
          ? null
          : (selectedSlotIndex ?? this.selectedSlotIndex),
    );
  }
}

class HomeViewQuery {
  const HomeViewQuery({
    required this.localeTag,
    required this.allowMonthLayout,
  });

  final String localeTag;
  final bool allowMonthLayout;
}

class HomeHeaderViewModel extends Notifier<HomeHeaderState> {
  static const _gridBuilder = BuildHomeGridUseCase();
  static const _itemLayoutBuilder = LayoutHomeItemsUseCase();

  @override
  HomeHeaderState build() {
    final now = DateUtils.dateOnly(DateTime.now());
    return HomeHeaderState(anchor: now, selectedDate: now);
  }

  void showPrevious(HomeDisplayScope scope) {
    _moveToAnchor(switch (scope) {
      HomeDisplayScope.week => state.anchor.subtract(const Duration(days: 7)),
      HomeDisplayScope.month => DateTime(
        state.anchor.year,
        state.anchor.month - 1,
        1,
      ),
    }, scope: scope);
  }

  void showNext(HomeDisplayScope scope) {
    _moveToAnchor(switch (scope) {
      HomeDisplayScope.week => state.anchor.add(const Duration(days: 7)),
      HomeDisplayScope.month => DateTime(
        state.anchor.year,
        state.anchor.month + 1,
        1,
      ),
    }, scope: scope);
  }

  void showCurrentPeriod(HomeDisplayScope scope) {
    final today = DateUtils.dateOnly(DateTime.now());
    _moveToAnchor(
      switch (scope) {
        HomeDisplayScope.week => today,
        HomeDisplayScope.month => DateTime(today.year, today.month, 1),
      },
      scope: scope,
      fallbackSelectedDate: today,
    );
  }

  void selectDate(DateTime date) {
    state = state.copyWith(selectedDate: DateUtils.dateOnly(date));
  }

  void selectCell(DateTime date, int slotIndex) {
    state = state.copyWith(
      selectedDate: DateUtils.dateOnly(date),
      selectedSlotIndex: slotIndex,
    );
  }

  void jumpToSelection(HomePeriodSelection selection) {
    _moveToAnchor(
      DateUtils.dateOnly(selection.anchor),
      scope: selection.scope,
      fallbackSelectedDate: DateUtils.dateOnly(selection.anchor),
    );
  }

  void _moveToAnchor(
    DateTime anchor, {
    required HomeDisplayScope scope,
    DateTime? fallbackSelectedDate,
  }) {
    final normalizedAnchor = DateUtils.dateOnly(anchor);
    final firstDay = ref.read(appHomeSettingsProvider).firstDayOfWeek;
    final visibleRange = _gridBuilder.visibleDateRange(
      normalizedAnchor,
      scope,
      firstDay,
    );
    final selectedDate = state.selectedDate == null
        ? fallbackSelectedDate
        : _normalizeSelectionWithinRange(
            selectedDate: state.selectedDate!,
            visibleRange: visibleRange,
            fallbackSelectedDate: fallbackSelectedDate ?? visibleRange.start,
          );
    state = state.copyWith(
      anchor: normalizedAnchor,
      selectedDate: selectedDate,
      clearSelectedSlotIndex: true,
    );
  }

  DateTime _normalizeSelectionWithinRange({
    required DateTime selectedDate,
    required DateTimeRangeValue visibleRange,
    required DateTime fallbackSelectedDate,
  }) {
    final normalizedSelectedDate = DateUtils.dateOnly(selectedDate);
    if (normalizedSelectedDate.isBefore(visibleRange.start) ||
        !normalizedSelectedDate.isBefore(visibleRange.end)) {
      return DateUtils.dateOnly(fallbackSelectedDate);
    }
    return normalizedSelectedDate;
  }
}

final homeHeaderViewModelProvider =
    NotifierProvider<HomeHeaderViewModel, HomeHeaderState>(
      HomeHeaderViewModel.new,
    );

final homeViewDataProvider = Provider.family<HomeViewData, HomeViewQuery>((
  ref,
  query,
) {
  final state = ref.watch(homeHeaderViewModelProvider);
  final settings = ref.watch(appHomeSettingsProvider);
  final repositoryItems = ref.watch(agendaItemRepositoryProvider);
  final timetableStore = ref.watch(courseTimetableRepositoryProvider);
  final selectedTimetableIds = timetableStore.selectedTimetableIds;
  final scope =
      query.allowMonthLayout &&
          settings.wideLayoutScope == HomeWideLayoutScope.month
      ? HomeDisplayScope.month
      : HomeDisplayScope.week;
  // Lay out items before hiding rows so occupied rows can be retained.
  final previewGrid = HomeHeaderViewModel._gridBuilder.build(
    localeTag: query.localeTag,
    anchor: state.anchor,
    scope: scope,
    selectedDate: state.selectedDate,
    selectedCell: null,
    settings: settings.copyWith(timelineRows: const {}),
    items: const [],
  );
  final visibleItems = [
    for (final item in repositoryItems)
      if (item.type == ItemType.task ||
          item.type == ItemType.schedule ||
          (item.type == ItemType.course &&
              selectedTimetableIds.contains(item.courseDetails.timetableId)))
        item,
  ];
  final laidOutItems = HomeHeaderViewModel._itemLayoutBuilder.build(
    items: visibleItems,
    visibleRange: previewGrid.visibleRange,
    timeSlots: previewGrid.timeSlots,
  );
  final populatedGrid = HomeHeaderViewModel._gridBuilder.build(
    localeTag: query.localeTag,
    anchor: state.anchor,
    scope: scope,
    selectedDate: state.selectedDate,
    selectedCell: null,
    settings: settings,
    items: laidOutItems,
  );
  final selectedCell =
      state.selectedDate == null || state.selectedSlotIndex == null
      ? null
      : () {
          final slotIndex = state.selectedSlotIndex!;
          if (slotIndex < 0 || slotIndex >= populatedGrid.timeSlots.length) {
            return null;
          }
          return HomeCellSelection(
            date: state.selectedDate!,
            slot: populatedGrid.timeSlots[slotIndex],
          );
        }();
  final baseViewData = populatedGrid.copyWith(selectedCell: selectedCell);
  final semesterWeekLabel = _buildSemesterWeekLabel(
    weekOneDates: ref.watch(timetableWeekOneProvider),
    localeTag: query.localeTag,
    scope: scope,
    visibleRangeStart: baseViewData.visibleRange.start,
    selectedTimetableIds: selectedTimetableIds,
    timetabledCourseItems: [
      for (final item in repositoryItems)
        if (item.type == ItemType.course &&
            item.courseDetails.timetableId.isNotEmpty)
          item,
    ],
  );
  final isCurrentWeek = _isCurrentWeek(baseViewData.visibleRange.start);

  if (isCurrentWeek) {
    return baseViewData.copyWith(
      periodLabel: baseViewData.periodSubtitle,
      periodSubtitle: semesterWeekLabel ?? baseViewData.periodLabel,
    );
  }

  if (semesterWeekLabel != null) {
    return baseViewData.copyWith(periodLabel: semesterWeekLabel);
  }

  return baseViewData;
});

bool _isCurrentWeek(DateTime visibleRangeStart) {
  final today = DateUtils.dateOnly(DateTime.now());
  final monday = today.subtract(
    Duration(days: today.weekday - DateTime.monday),
  );
  return DateUtils.isSameDay(monday, DateUtils.dateOnly(visibleRangeStart));
}

String? _buildSemesterWeekLabel({
  required Map<String, DateTime> weekOneDates,
  required String localeTag,
  required HomeDisplayScope scope,
  required DateTime visibleRangeStart,
  required Set<String> selectedTimetableIds,
  required List<AgendaItem> timetabledCourseItems,
}) {
  if (scope != HomeDisplayScope.week || timetabledCourseItems.isEmpty) {
    return null;
  }

  final String? targetTimetableId = () {
    if (selectedTimetableIds.length == 1) {
      return selectedTimetableIds.first;
    }
    final ids = <String>{
      for (final item in timetabledCourseItems) item.courseDetails.timetableId,
    };
    return ids.length == 1 ? ids.first : null;
  }();
  if (targetTimetableId == null) {
    return null;
  }

  DateTime? semesterFirstDay;
  for (final item in timetabledCourseItems) {
    if (item.courseDetails.timetableId != targetTimetableId) {
      continue;
    }
    final start = item.timelineStartAt;
    if (start == null) {
      continue;
    }
    final startDate = DateUtils.dateOnly(start);
    if (semesterFirstDay == null || startDate.isBefore(semesterFirstDay)) {
      semesterFirstDay = startDate;
    }
  }
  semesterFirstDay = weekOneDates[targetTimetableId] ?? semesterFirstDay;
  if (semesterFirstDay == null) {
    return null;
  }

  final semesterWeekOneMonday = semesterFirstDay.subtract(
    Duration(days: semesterFirstDay.weekday - DateTime.monday),
  );
  final currentMonday = DateUtils.dateOnly(
    visibleRangeStart,
  ).subtract(Duration(days: visibleRangeStart.weekday - DateTime.monday));
  final weekIndex =
      currentMonday.difference(semesterWeekOneMonday).inDays ~/ 7 + 1;
  if (weekIndex <= 0) {
    return null;
  }

  if (!localeTag.startsWith('zh')) {
    return 'Week $weekIndex';
  }
  return '第$weekIndex周';
}
