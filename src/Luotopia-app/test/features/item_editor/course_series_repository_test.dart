import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/pages/item_editor/data/item_editor_repository.dart';
import 'package:luotopia/features/pages/item_editor/domain/course_quick_selection.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_defaults.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_prefill.dart';
import 'package:luotopia/shared/data/database/app_database.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';

void main() {
  test('a failed series save rolls back every occurrence', () async {
    final db = AppDatabase.withExecutor(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        agendaItemRepositoryProvider.overrideWith(
          _FailSecondCreateRepository.new,
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final repository = container.read(itemEditorRepositoryProvider);
    final draft = ItemEditorDefaults.createDraft(
      const ItemEditorPrefill(type: ItemType.course, title: '课程'),
    );
    final drafts = CourseQuickSelection(
      monday: DateTime(2026, 9, 7),
      weeks: {1, 2},
      weekdays: {1},
      periods: {1},
    ).expand(draft);
    await expectLater(
      repository.saveCourseSeries(existingIds: [], drafts: drafts),
      throwsStateError,
    );
    expect(await db.select(db.agendaItemRows).get(), isEmpty);
    expect(await db.select(db.courseItemDetailRows).get(), isEmpty);
  });
  test(
    'only the original imported occurrence keeps foreign provenance',
    () async {
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final repository = container.read(itemEditorRepositoryProvider);
      final draft = ItemEditorDefaults.createDraft(
        ItemEditorPrefill(
          type: ItemType.course,
          title: '导入课程',
          startAt: DateTime(2026, 9, 7, 8),
          endAt: DateTime(2026, 9, 7, 9, 35),
          sourceKind: AgendaItemSourceKind.whuCourse,
          sourceRef: 'foreign-ref',
          courseDetails: const ItemCourseDetails(
            sourceKind: CourseItemSourceKind.whuJw,
            sourceCourseId: 'foreign-course',
            occurrenceId: 'foreign-occurrence',
            instructor: '教师',
            courseNature: '必修',
          ),
        ),
      );
      final original = await repository.createItem(draft);
      final secondDate = draft.copyWith(
        scheduleStartAt: DateTime(2026, 9, 14, 8),
        scheduleEndAt: DateTime(2026, 9, 14, 9, 35),
      );
      final saved = await repository.saveCourseSeries(
        existingIds: [original.id],
        drafts: [draft, secondDate],
      );
      expect(saved.first.id, original.id);
      expect(saved.first.courseDetails.occurrenceId, 'foreign-occurrence');
      expect(saved.first.sourceRef, 'foreign-ref');
      expect(saved.last.courseDetails.occurrenceId, isEmpty);
      expect(saved.last.courseDetails.sourceCourseId, isEmpty);
      expect(saved.last.sourceRef, isEmpty);
      expect(saved.last.sourceKind, AgendaItemSourceKind.manual);
      expect(saved.last.courseDetails.instructor, '教师');
      final moved = await repository.saveCourseSeries(
        existingIds: [original.id],
        drafts: [secondDate],
      );
      expect(moved.single.id, original.id);
      expect(moved.single.courseDetails.occurrenceId, isEmpty);
    },
  );
  test(
    'series edits preserve ids, remove deselected dates and avoid duplicate saves',
    () async {
      final db = AppDatabase.withExecutor(NativeDatabase.memory());
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final repository = container.read(itemEditorRepositoryProvider);
      final base = ItemEditorDefaults.createDraft(
        const ItemEditorPrefill(type: ItemType.course, title: '课程'),
      );
      var drafts = CourseQuickSelection(
        monday: DateTime(2026, 9, 7),
        weeks: {1, 3},
        weekdays: {2},
        periods: {1, 2},
      ).expand(base);
      final first = await repository.saveCourseSeries(
        existingIds: [],
        drafts: drafts,
      );
      expect(first, hasLength(2));
      drafts = CourseQuickSelection(
        monday: DateTime(2026, 9, 7),
        weeks: {3, 5},
        weekdays: {2},
        periods: {1, 2},
      ).expand(base.copyWith(title: '修改'));
      final second = await repository.saveCourseSeries(
        existingIds: first.map((i) => i.id).toList(),
        drafts: drafts,
      );
      expect(second.first.id, first.last.id);
      await repository.saveCourseSeries(
        existingIds: second.map((i) => i.id).toList(),
        drafts: drafts,
      );
      final rows = await (db.select(
        db.agendaItemRows,
      )..where((r) => r.deletedAt.isNull())).get();
      expect(rows, hasLength(2));
      expect(rows.every((r) => r.title == '修改'), isTrue);
      expect(container.read(agendaItemRepositoryProvider.notifier), isNotNull);
    },
  );
}

class _FailSecondCreateRepository extends InMemoryAgendaItemRepository {
  var _creates = 0;

  @override
  Future<AgendaItem> createItem(ItemDraft draft) {
    if (++_creates == 2) throw StateError('simulated write failure');
    return super.createItem(draft);
  }
}
