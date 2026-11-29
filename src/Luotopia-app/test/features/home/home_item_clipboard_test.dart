import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_item_clipboard.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/agenda_item_details.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';

void main() {
  test(
    'paste shifts the copied course without retaining imported identity',
    () {
      final originalStart = DateTime(2026, 11, 23, 8);
      final item = AgendaItem.fromDraft(
        id: 'imported-instance-1',
        draft: ItemDraft(
          type: ItemType.course,
          title: '数学',
          notes: 'notes',
          location: 'A101',
          color: ItemColorOption.sky,
          reminder: ReminderOption.none,
          repeatRule: RepeatRule.everyWeek,
          sourceKind: AgendaItemSourceKind.whuCourse,
          sourceRef: 'original-source',
          details: CourseAgendaItemDetails(
            startAt: originalStart,
            endAt: originalStart.add(const Duration(minutes: 95)),
            isAllDay: false,
            course: const ItemCourseDetails(
              timetableId: 'table-1',
              sourceKind: CourseItemSourceKind.whuJw,
              occurrenceId: 'occurrence-1',
              instructor: '老师',
            ),
          ),
        ),
        createdAt: originalStart,
        updatedAt: originalStart,
        sortOrder: 0,
      );
      final target = DateTime(2026, 11, 25, 10);
      final pasted = homeItemPastePrefill(item, target);
      expect(pasted.startAt, target);
      expect(pasted.endAt, target.add(const Duration(minutes: 95)));
      expect(pasted.title, item.title);
      expect(pasted.location, item.location);
      expect(pasted.sourceKind, AgendaItemSourceKind.manual);
      expect(pasted.sourceRef, '');
      expect(pasted.repeatRule, RepeatRule.none);
      expect(pasted.courseDetails?.timetableId, 'table-1');
      expect(pasted.courseDetails?.instructor, '老师');
      expect(pasted.courseDetails?.occurrenceId, '');
      expect(item.id, 'imported-instance-1');
      expect(item.timelineStartAt, originalStart);
      expect(item.courseDetails.occurrenceId, 'occurrence-1');
    },
  );
  test('pasting a task moves its deadline to the selected cell', () {
    final date = DateTime(2026, 11, 25, 8);
    final item = AgendaItem.fromDraft(
      id: 'task',
      createdAt: date,
      updatedAt: date,
      sortOrder: 0,
      draft: ItemDraft(
        type: ItemType.task,
        title: '实验报告',
        notes: '',
        location: '',
        color: ItemColorOption.sky,
        reminder: ReminderOption.none,
        repeatRule: RepeatRule.none,
        details: TaskItemDetails(deadlineAt: date),
      ),
    );
    final target = DateTime(2026, 11, 26, 14, 5);
    final pasted = homeItemPastePrefill(item, target);
    expect(pasted.type, ItemType.task);
    expect(pasted.deadlineAt, target);
    expect(pasted.startAt, isNull);
  });
}
