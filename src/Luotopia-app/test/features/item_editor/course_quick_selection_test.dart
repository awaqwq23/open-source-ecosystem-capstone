import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/pages/item_editor/domain/course_quick_selection.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_defaults.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_prefill.dart';
import 'package:luotopia/shared/enums/item_type.dart';

void main() {
  test(
    'an occurrence outside the supported term does not seed thousands of weeks',
    () {
      final draft = ItemEditorDefaults.createDraft(
        ItemEditorPrefill(
          type: ItemType.course,
          startAt: DateTime(2099, 9, 7, 8),
          endAt: DateTime(2099, 9, 7, 9, 35),
        ),
      );
      final selection = CourseQuickSelection.fromDrafts([
        draft,
      ], DateTime(2000, 1, 3));
      expect(selection.weeks, isEmpty);
    },
  );
  test(
    'lunch custom times stay exact and numbered period 6 starts in the afternoon',
    () {
      final draft = ItemEditorDefaults.createDraft(
        ItemEditorPrefill(
          type: ItemType.course,
          title: '课时',
          startAt: DateTime(2026, 9, 7, 12, 15),
          endAt: DateTime(2026, 9, 7, 14, 5),
        ),
      );
      final lunch = CourseQuickSelection(
        monday: DateTime(2026, 9, 7),
        weeks: {1},
        weekdays: {1},
      ).expand(draft).single;
      final afternoon = CourseQuickSelection(
        monday: DateTime(2026, 9, 7),
        weeks: {1},
        weekdays: {1},
        periods: {6},
      ).expand(draft).single;
      expect(lunch.timelineStartAt, DateTime(2026, 9, 7, 12, 15));
      expect(lunch.timelineEndAt, DateTime(2026, 9, 7, 14, 5));
      expect(afternoon.timelineStartAt, DateTime(2026, 9, 7, 14, 5));
      expect(afternoon.timelineEndAt, DateTime(2026, 9, 7, 14, 50));
    },
  );
  test('noncontiguous weeks days and periods expand without filling gaps', () {
    final selection = CourseQuickSelection(
      monday: DateTime(2026, 9, 7),
      weeks: {1, 3},
      weekdays: {1, 4},
      periods: {1, 2, 5},
    );
    final drafts = selection.expand(
      ItemEditorDefaults.createDraft(
        const ItemEditorPrefill(type: ItemType.course, title: '数学'),
      ),
    );
    expect(drafts, hasLength(8));
    expect(drafts.map((d) => d.timelineStartAt!.day).toSet(), {7, 10, 21, 24});
    expect(drafts.where((d) => d.timelineStartAt!.hour == 8), hasLength(4));
    expect(drafts.first.timelineEndAt, DateTime(2026, 9, 7, 9, 35));
  });
  test('seeding an existing course uses real term week and exact periods', () {
    final draft = ItemEditorDefaults.createDraft(
      ItemEditorPrefill(
        type: ItemType.course,
        startAt: DateTime(2026, 9, 24, 9, 50),
        endAt: DateTime(2026, 9, 24, 11, 25),
      ),
    );
    final selection = CourseQuickSelection.fromDrafts([
      draft,
    ], DateTime(2026, 9, 7));
    expect(selection.weeks, {3});
    expect(selection.weekdays, {4});
    expect(selection.periods, {3, 4});
  });
  test('custom times stay exact until a period is selected', () {
    final draft = ItemEditorDefaults.createDraft(
      ItemEditorPrefill(
        type: ItemType.course,
        startAt: DateTime(2026, 9, 8, 8, 17),
        endAt: DateTime(2026, 9, 8, 10, 7),
      ),
    );
    final selection = CourseQuickSelection.fromDrafts([
      draft,
    ], DateTime(2026, 9, 7));
    expect(selection.periods, isEmpty);
    expect(
      selection.expand(draft).single.timelineStartAt,
      draft.timelineStartAt,
    );
    expect(selection.expand(draft).single.timelineEndAt, draft.timelineEndAt);
  });
}
