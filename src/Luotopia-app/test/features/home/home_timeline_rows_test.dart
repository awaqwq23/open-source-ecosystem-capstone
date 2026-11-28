import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_header_view_model.dart';
import 'package:luotopia/features/pages/settings/domain/providers/settings_state_providers.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/domain/entities/course_timetable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:luotopia/app/app_bootstrap.dart';
import 'package:luotopia/features/pages/settings/data/settings_repository_impl.dart';
import 'package:luotopia/features/pages/settings/domain/models/home_settings.dart';
import 'package:luotopia/features/pages/home/domain/models/home_view_data.dart';
import 'package:luotopia/features/pages/home/domain/use_cases/build_home_grid.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/agenda_item_details.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/shared/domain/value_objects/course_period_schedule.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';

HomeViewData grid(
  HomeSettings settings, [
  List<HomeLaidOutItem> items = const [],
]) => const BuildHomeGridUseCase().build(
  localeTag: 'en',
  anchor: DateTime(2026, 11, 23),
  scope: HomeDisplayScope.week,
  selectedDate: null,
  selectedCell: null,
  settings: settings,
  items: items,
);

HomeLaidOutItem course(int start, int end) {
  final date = DateTime(2026, 11, 23);
  return HomeLaidOutItem(
    columnIndex: 0,
    startMinute: start,
    endMinute: end,
    item: AgendaItem.fromDraft(
      id: 'course',
      createdAt: date,
      updatedAt: date,
      sortOrder: 0,
      draft: ItemDraft(
        type: ItemType.course,
        title: 'Course',
        notes: '',
        location: '',
        color: ItemColorOption.sky,
        reminder: ReminderOption.none,
        repeatRule: RepeatRule.none,
        details: CourseAgendaItemDetails(
          startAt: date.add(Duration(minutes: start)),
          endAt: date.add(Duration(minutes: end)),
          isAllDay: false,
          course: const ItemCourseDetails(),
        ),
      ),
    ),
  );
}

class _Agenda extends InMemoryAgendaItemRepository {
  _Agenda(this.itemsForTest);
  final List<AgendaItem> itemsForTest;
  @override
  List<AgendaItem> build() => itemsForTest;
}

class _Timetables extends InMemoryCourseTimetableRepository {
  @override
  CourseTimetableStore build() =>
      const CourseTimetableStore(timetables: [], selectedTimetableIds: {''});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting());
  test(
    'provider keeps early late and midnight courses with custom grid hours',
    () {
      final early = course(420, 460).item.copyWith(id: 'early');
      final late = course(1290, 1350).item.copyWith(id: 'late');
      final midnight = course(1410, 1470).item.copyWith(id: 'midnight');
      final partial = course(450, 510).item.copyWith(id: 'partial');
      final container = ProviderContainer(
        overrides: [
          agendaItemRepositoryProvider.overrideWith(
            () => _Agenda([early, late, midnight, partial]),
          ),
          courseTimetableRepositoryProvider.overrideWith(_Timetables.new),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(homeHeaderViewModelProvider.notifier)
          .jumpToSelection(
            HomePeriodSelection(
              anchor: DateTime(2026, 11, 23),
              scope: HomeDisplayScope.week,
            ),
          );
      final provider = homeViewDataProvider(
        const HomeViewQuery(localeTag: 'en', allowMonthLayout: false),
      );
      for (final settings in [
        const HomeSettings.defaults(),
        const HomeSettings.defaults().copyWith(
          gridMode: HomeGridMode.timeGrid,
          dayStartTime: const TimeOfDay(hour: 10, minute: 0),
          blockCount: 1,
        ),
      ]) {
        container.read(appHomeSettingsProvider.notifier).state = settings;
        final view = container.read(provider);
        final earlySegment = view.items.singleWhere(
          (item) => item.item.id == 'early',
        );
        expect((earlySegment.startMinute, earlySegment.endMinute), (420, 460));
        final lateSegment = view.items.singleWhere(
          (item) => item.item.id == 'late',
        );
        expect((lateSegment.startMinute, lateSegment.endMinute), (1290, 1350));
        final partialSegment = view.items.singleWhere(
          (item) => item.item.id == 'partial',
        );
        expect(
          (partialSegment.startMinute, partialSegment.endMinute),
          (450, 510),
        );
        final midnightSegments = view.items
            .where((item) => item.item.id == 'midnight')
            .toList();
        expect(midnightSegments, hasLength(2));
        expect(
          (
            midnightSegments[0].columnIndex,
            midnightSegments[0].startMinute,
            midnightSegments[0].endMinute,
          ),
          (0, 1410, 1440),
        );
        expect(
          (
            midnightSegments[1].columnIndex,
            midnightSegments[1].startMinute,
            midnightSegments[1].endMinute,
          ),
          (1, 0, 30),
        );
        expect(view.timeSlots.first.startMinute, 0);
        expect(view.timeSlots.last.endMinute, 1440);
      }
    },
  );

  test(
    'provider preserves occupied hidden rows and selects the final row after lunch',
    () {
      final lunch = course(760, 800).item;
      final first = course(480, 525).item.copyWith(id: 'first');
      final container = ProviderContainer(
        overrides: [
          agendaItemRepositoryProvider.overrideWith(
            () => _Agenda([lunch, first]),
          ),
          courseTimetableRepositoryProvider.overrideWith(_Timetables.new),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(homeHeaderViewModelProvider.notifier);
      notifier.jumpToSelection(
        HomePeriodSelection(
          anchor: DateTime(2026, 11, 23),
          scope: HomeDisplayScope.week,
        ),
      );
      final defaults = const HomeSettings.defaults();
      final allRows = grid(defaults).timeSlots;
      container.read(appHomeSettingsProvider.notifier).state = defaults
          .copyWith(
            timelineRows: {
              for (final row in allRows)
                'courseGrid:${row.startMinute}': const HomeTimelineRow(
                  label: 'Hidden',
                  alternateLabel: 'Time',
                  hidden: true,
                ),
            },
          );
      final query = HomeViewQuery(localeTag: 'en', allowMonthLayout: false);
      final provider = homeViewDataProvider(query);
      final hidden = container.read(provider);
      expect(
        hidden.items.map((item) => item.item.id),
        containsAll(['course', 'first']),
      );
      expect(
        hidden.timeSlots.map((slot) => slot.startMinute),
        containsAll([480, 735]),
      );

      container.read(appHomeSettingsProvider.notifier).state = defaults;
      final normal = container.read(provider);
      final afterLunch = normal.timeSlots.indexWhere(
        (slot) => slot.startMinute == 845,
      );
      expect(afterLunch, 6);
      notifier.selectCell(DateTime(2026, 11, 23), afterLunch);
      final selected = container.read(provider);
      expect(selected.selectedCell?.slot.startMinute, 845);
      expect(selected.selectedCell?.slot.index, afterLunch);
    },
  );

  test(
    'default timetable adds lunch without shifting the thirteen class numbers',
    () {
      final rows = grid(const HomeSettings.defaults()).timeSlots;
      expect(rows, hasLength(14));
      expect(rows.map((row) => row.shortLabel), [
        ...List.generate(5, (i) => 'Period ${i + 1}'),
        'Lunch',
        ...List.generate(8, (i) => 'Period ${i + 6}'),
      ]);
      expect((rows[5].startMinute, rows[5].endMinute), (735, 845));
      expect((rows[6].startMinute, rows[6].endMinute), (845, 890));
      expect(CoursePeriodSchedule.periods, hasLength(13));
      expect(CoursePeriodSchedule.period(6)?.startMinute, 845);
      expect(CoursePeriodSchedule.period(13)?.startMinute, 1210);
    },
  );
  test('custom labels, hidden rows and zero rows are applied', () {
    final defaults = const HomeSettings.defaults();
    final rows = grid(defaults).timeSlots;
    final hidden = defaults.copyWith(
      timelineRows: {
        for (final row in rows)
          'courseGrid:${row.startMinute}': const HomeTimelineRow(
            label: 'Custom',
            alternateLabel: 'Tapped',
            hidden: true,
          ),
      },
    );
    expect(grid(hidden).timeSlots, isEmpty);
    final occupied = grid(hidden, [course(480, 525)]).timeSlots;
    expect(occupied, hasLength(1));
    expect(occupied.single.shortLabel, 'Custom');
    expect(occupied.single.label, 'Tapped');
    expect(occupied.single.index, 0);
  });
  test('a lunch-only course gets a visible occupied row', () {
    final rows = grid(const HomeSettings.defaults(), [
      course(760, 800),
    ]).timeSlots;
    expect(
      rows.any(
        (row) =>
            row.startMinute == 735 &&
            row.endMinute == 845 &&
            row.shortLabel == 'Lunch',
      ),
      isTrue,
    );
  });
  test('lunch labels can be customized and its empty row removed', () {
    final custom = const HomeSettings.defaults().copyWith(
      timelineRows: {
        'courseGrid:735': const HomeTimelineRow(
          label: 'Break',
          alternateLabel: 'Custom lunch',
        ),
      },
    );
    final lunch = grid(custom).timeSlots[5];
    expect(lunch.shortLabel, 'Break');
    expect(lunch.label, 'Custom lunch');
    final hidden = custom.copyWith(
      timelineRows: {
        'courseGrid:735': const HomeTimelineRow(
          label: 'Break',
          alternateLabel: 'Custom lunch',
          hidden: true,
        ),
      },
    );
    expect(grid(hidden).timeSlots, hasLength(13));
    expect(
      grid(hidden).timeSlots.any((row) => row.startMinute == 735),
      isFalse,
    );
    expect(grid(hidden, [course(760, 800)]).timeSlots[5].startMinute, 735);
  });
  test(
    'both labels and removed state survive persistence and restore',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final settings = const HomeSettings.defaults().copyWith(
        timelineRows: {
          'courseGrid:480': const HomeTimelineRow(
            label: 'Custom',
            alternateLabel: 'Tapped',
            hidden: true,
          ),
        },
      );
      await container
          .read(settingsRepositoryProvider)
          .saveHomeSettings(settings);
      final loaded = (await AppBootstrapLoader.load(prefs)).homeSettings;
      expect(loaded.timelineRows['courseGrid:480']?.label, 'Custom');
      expect(loaded.timelineRows['courseGrid:480']?.alternateLabel, 'Tapped');
      expect(loaded.timelineRows['courseGrid:480']?.hidden, isTrue);
      expect(grid(loaded).timeSlots, hasLength(13));
      final restored = loaded.copyWith(
        timelineRows: {
          'courseGrid:480': const HomeTimelineRow(
            label: 'Custom',
            alternateLabel: 'Tapped',
          ),
        },
      );
      await container
          .read(settingsRepositoryProvider)
          .saveHomeSettings(restored);
      expect(
        grid((await AppBootstrapLoader.load(prefs)).homeSettings).timeSlots,
        hasLength(14),
      );
    },
  );
}
