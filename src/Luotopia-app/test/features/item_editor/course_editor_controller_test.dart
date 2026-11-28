import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_validator.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_args.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_prefill.dart';
import 'package:luotopia/features/pages/item_editor/presentation/viewmodels/item_editor_header_view_model.dart';
import 'package:luotopia/shared/data/database/app_database.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_defaults.dart';
import 'package:luotopia/core/storage/shared_preferences_provider.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/data/repositories/timetable_week_one.dart';
import 'package:luotopia/shared/domain/entities/course_timetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final existingTimetable in [false, true]) {
    test(
      'date picker defers term preference until save (existing=$existingTimetable)',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase.withExecutor(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
        );
        final sub = container.listen(
          itemEditorPageControllerProvider,
          (_, _) {},
        );
        addTearDown(() async {
          sub.close();
          container.dispose();
          await db.close();
        });
        var timetableId = '';
        if (existingTimetable) {
          final timetable = await container
              .read(courseTimetableRepositoryProvider.notifier)
              .createTimetable(
                name: '课表',
                source: CourseTimetableSource.manual,
              );
          timetableId = timetable.id;
          await container
              .read(timetableWeekOneProvider.notifier)
              .setMonday(timetableId, DateTime(2026, 9, 7));
          await pumpEventQueue();
        }
        final before = {for (final key in prefs.getKeys()) key: prefs.get(key)};
        final editor = container.read(
          itemEditorPageControllerProvider.notifier,
        );
        editor.initialize(
          ItemEditorArgs(
            prefill: ItemEditorPrefill(
              type: ItemType.course,
              title: '课程',
              startAt: DateTime(2026, 9, 14, 8),
              endAt: DateTime(2026, 9, 14, 9, 35),
              courseDetails: ItemCourseDetails(timetableId: timetableId),
            ),
          ),
        );
        await editor.setCourseMonday(DateTime(2026, 9, 14));
        expect({
          for (final key in prefs.getKeys()) key: prefs.get(key),
        }, before);
        expect(
          container.read(timetableWeekOneProvider)[timetableId],
          existingTimetable ? DateTime(2026, 9, 7) : isNull,
        );
        expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
        final savedId = container
            .read(itemEditorPageControllerProvider)
            .draft
            .courseDetails
            .timetableId;
        expect(savedId, isNotEmpty);
        expect(
          container.read(timetableWeekOneProvider)[savedId],
          DateTime(2026, 9, 14),
        );
        expect(
          prefs.getString('course.weekOne.$savedId'),
          DateTime(2026, 9, 14).toIso8601String(),
        );
        expect(prefs.containsKey('course.weekOne.'), isFalse);
      },
    );
  }
  test(
    'an imported id with the local series prefix does not group foreign occurrences',
    () async {
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      final sub = container.listen(itemEditorPageControllerProvider, (_, _) {});
      addTearDown(() async {
        sub.close();
        container.dispose();
        await db.close();
      });
      final repository = container.read(agendaItemRepositoryProvider.notifier);
      final draft = ItemEditorDefaults.createDraft(
        ItemEditorPrefill(
          type: ItemType.course,
          title: '导入课程',
          startAt: DateTime(2026, 9, 7, 8),
          endAt: DateTime(2026, 9, 7, 9, 35),
          sourceKind: AgendaItemSourceKind.whuCourse,
          courseDetails: const ItemCourseDetails(
            sourceKind: CourseItemSourceKind.whuJw,
            sourceCourseId: 'editor-series-foreign',
            occurrenceId: 'foreign',
          ),
        ),
      );
      final original = await repository.createItem(draft);
      final sibling = await repository.createItem(
        draft.copyWith(
          scheduleStartAt: DateTime(2026, 9, 14, 8),
          scheduleEndAt: DateTime(2026, 9, 14, 9, 35),
        ),
      );
      await pumpEventQueue();
      final editor = container.read(itemEditorPageControllerProvider.notifier);
      editor.initialize(
        ItemEditorArgs(
          itemId: original.id,
          prefill: ItemEditorPrefill(
            type: ItemType.course,
            title: draft.title,
            startAt: draft.timelineStartAt,
            endAt: draft.timelineEndAt,
            sourceKind: draft.sourceKind,
            courseDetails: draft.courseDetails,
          ),
        ),
      );
      editor.updateTitle('只改本次');
      expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
      final rows = await (db.select(
        db.agendaItemRows,
      )..where((r) => r.deletedAt.isNull())).get();
      expect(rows.firstWhere((r) => r.id == original.id).title, '只改本次');
      expect(rows.firstWhere((r) => r.id == sibling.id).title, '导入课程');
      expect(
        container
            .read(itemEditorPageControllerProvider)
            .draft
            .courseDetails
            .occurrenceId,
        'foreign',
      );
    },
  );
  test(
    'single course saves without term setup, and time edit keeps its id',
    () async {
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      final sub = container.listen(itemEditorPageControllerProvider, (_, _) {});
      addTearDown(() async {
        sub.close();
        container.dispose();
        await db.close();
      });
      final editor = container.read(itemEditorPageControllerProvider.notifier);
      editor.initialize(
        ItemEditorArgs(
          prefill: ItemEditorPrefill(
            type: ItemType.course,
            title: '临时课',
            startAt: DateTime(2026, 9, 8, 8, 17),
            endAt: DateTime(2026, 9, 8, 10, 7),
          ),
        ),
      );
      expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
      var state = container.read(itemEditorPageControllerProvider);
      final id = state.itemId;
      expect(state.draft.timelineStartAt, DateTime(2026, 9, 8, 8, 17));
      expect(state.draft.courseDetails.timetableId, isNotEmpty);
      editor.updateStartTime(8, 30);
      expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
      state = container.read(itemEditorPageControllerProvider);
      expect(state.itemId, id);
      expect(state.draft.timelineStartAt, DateTime(2026, 9, 8, 8, 30));
      final rows = await (db.select(
        db.agendaItemRows,
      )..where((r) => r.deletedAt.isNull())).get();
      expect(rows, hasLength(1));
      expect(await db.select(db.courseTimetableRows).get(), hasLength(1));
    },
  );

  test(
    'explicit incomplete grid is rejected and noncontiguous selection edits round trip',
    () async {
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      final sub = container.listen(itemEditorPageControllerProvider, (_, _) {});
      addTearDown(() async {
        sub.close();
        container.dispose();
        await db.close();
      });
      final editor = container.read(itemEditorPageControllerProvider.notifier);
      editor.initialize(
        ItemEditorArgs(
          prefill: ItemEditorPrefill(
            type: ItemType.course,
            title: '多次课',
            startAt: DateTime(2026, 9, 7, 8),
            endAt: DateTime(2026, 9, 7, 9, 35),
          ),
        ),
      );
      editor.toggleCourseNumber('week', 3);
      expect(await editor.submit(const ItemEditorValidationErrors()), isFalse);
      expect(await db.select(db.courseTimetableRows).get(), isEmpty);
      await editor.setCourseMonday(DateTime(2026, 9, 7));
      editor.toggleCourseNumber('week', 1);
      editor.toggleCourseNumber('day', 4);
      editor.toggleCourseNumber('period', 5);
      expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
      expect(
        await (db.select(
          db.agendaItemRows,
        )..where((r) => r.deletedAt.isNull())).get(),
        hasLength(8),
      );
      final saved = container.read(itemEditorPageControllerProvider);
      await pumpEventQueue();
      expect(container.read(agendaItemRepositoryProvider), hasLength(8));
      editor.initialize(
        ItemEditorArgs(
          itemId: saved.itemId,
          prefill: ItemEditorPrefill(
            type: ItemType.course,
            title: saved.draft.title,
            startAt: saved.draft.timelineStartAt,
            endAt: saved.draft.timelineEndAt,
            courseDetails: saved.draft.courseDetails,
          ),
        ),
      );
      expect(
        container.read(itemEditorPageControllerProvider).courseSelection!.weeks,
        {1, 3},
      );
      expect(
        container
            .read(itemEditorPageControllerProvider)
            .courseSelection!
            .periods,
        {1, 2, 5},
      );
      editor.toggleCourseNumber('week', 1);
      expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
      expect(
        await (db.select(
          db.agendaItemRows,
        )..where((r) => r.deletedAt.isNull())).get(),
        hasLength(4),
      );
      expect(await editor.submit(const ItemEditorValidationErrors()), isTrue);
      expect(
        await (db.select(
          db.agendaItemRows,
        )..where((r) => r.deletedAt.isNull())).get(),
        hasLength(4),
      );
    },
  );
}
