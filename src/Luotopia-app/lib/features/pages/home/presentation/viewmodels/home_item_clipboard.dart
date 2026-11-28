import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_prefill.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';

ItemEditorPrefill homeItemPastePrefill(AgendaItem item, DateTime startAt) {
  final originalStart = item.timelineStartAt;
  final duration = originalStart == null
      ? null
      : item.timelineEndAt?.difference(originalStart);
  return ItemEditorPrefill(
    type: item.type,
    title: item.title,
    notes: item.notes,
    location: item.location,
    color: item.color,
    isAllDay: item.timelineIsAllDay,
    countdownEnabled: item.scheduleCountdownEnabled,
    reminder: item.reminder,
    repeatRule: RepeatRule.none,
    startAt: duration == null ? null : startAt,
    endAt: duration == null ? null : startAt.add(duration),
    deadlineAt: item.deadlineAt == null ? null : startAt,
    courseDetails: ItemCourseDetails(
      timetableId: item.courseDetails.timetableId,
      instructor: item.courseDetails.instructor,
      courseNature: item.courseDetails.courseNature,
    ),
    sourceKind: AgendaItemSourceKind.manual,
    sourceRef: '',
  );
}
