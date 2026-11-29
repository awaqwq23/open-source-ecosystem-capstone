import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:luotopia/features/pages/item_editor/domain/course_quick_selection.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/data/repositories/timetable_week_one.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/course_timetable.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_defaults.dart';
import 'package:luotopia/features/pages/item_editor/domain/item_editor_validator.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_args.dart';
import 'package:luotopia/features/pages/item_editor/domain/repositories/item_editor_repository_provider.dart';
import 'package:luotopia/features/pages/item_editor/domain/use_cases/build_item_editor_draft.dart';
import 'package:luotopia/features/pages/item_editor/domain/use_cases/save_item_draft.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/agenda_item_details.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';

enum CourseColorUpdateScope { singleItem, sameTitleCourses }

class ItemEditorPageState {
  const ItemEditorPageState({
    required this.itemId,
    required this.draft,
    this.errors = const ItemEditorValidationErrors(),
    this.isSubmitting = false,
    this.submitSucceeded = false,
    this.courseSelection,
    this.submitError,
  });

  final String? itemId;
  final ItemDraft draft;
  final ItemEditorValidationErrors errors;
  final bool isSubmitting;
  final bool submitSucceeded;
  final CourseQuickSelection? courseSelection;
  final String? submitError;

  bool get canSubmit => !isSubmitting;
  bool get isEditing => itemId != null;

  ItemEditorPageState copyWith({
    String? itemId,
    bool clearItemId = false,
    ItemDraft? draft,
    ItemEditorValidationErrors? errors,
    bool? isSubmitting,
    bool? submitSucceeded,
    CourseQuickSelection? courseSelection,
    String? submitError,
  }) {
    return ItemEditorPageState(
      itemId: clearItemId ? null : (itemId ?? this.itemId),
      draft: draft ?? this.draft,
      errors: errors ?? this.errors,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      submitSucceeded: submitSucceeded ?? this.submitSucceeded,
      courseSelection: courseSelection ?? this.courseSelection,
      submitError: submitError,
    );
  }
}

class ItemEditorPageController
    extends AutoDisposeNotifier<ItemEditorPageState> {
  static const _buildDraft = BuildItemEditorDraftUseCase();
  ItemEditorArgs? _args;
  List<AgendaItem> _courseItems = [];
  bool _courseSelectionChanged = false;
  bool _courseQuickTouched = false;
  String? _seriesId;
  CourseColorUpdateScope _courseColorUpdateScope =
      CourseColorUpdateScope.singleItem;

  @override
  ItemEditorPageState build() {
    return ItemEditorPageState(itemId: null, draft: _buildDraft());
  }

  void initialize([ItemEditorArgs? args]) {
    if (_args == args && args != null) {
      return;
    }
    _args = args;
    _courseColorUpdateScope = CourseColorUpdateScope.singleItem;
    state = ItemEditorPageState(
      itemId: args?.itemId,
      draft: _normalizeDraft(_buildDraft(args?.prefill)),
    );
    _courseSelectionChanged = false;
    _courseQuickTouched = false;
    _seriesId = null;
    _courseItems = [];
    if (state.draft.type == ItemType.course) {
      final store = ref.read(courseTimetableRepositoryProvider);
      if (state.draft.courseDetails.timetableId.isEmpty &&
          store.timetables.isNotEmpty) {
        final target = store.timetables.firstWhere(
          (t) => store.selectedTimetableIds.contains(t.id),
          orElse: () => store.timetables.first,
        );
        state = state.copyWith(
          draft: state.draft.copyWith(
            courseDetails: state.draft.courseDetails.copyWith(
              timetableId: target.id,
            ),
          ),
        );
      }
      final draft = state.draft;
      final details = draft.courseDetails;
      if (args?.itemId != null) {
        final items = ref.read(agendaItemRepositoryProvider);
        _courseItems = [
          for (final item in items)
            if (item.id == args!.itemId ||
                (details.sourceKind == CourseItemSourceKind.manual &&
                    draft.sourceKind == AgendaItemSourceKind.manual &&
                    details.sourceCourseId.startsWith('editor-series-') &&
                    item.type == ItemType.course &&
                    item.sourceKind == AgendaItemSourceKind.manual &&
                    item.courseDetails.sourceKind ==
                        CourseItemSourceKind.manual &&
                    item.courseDetails.timetableId == details.timetableId &&
                    item.courseDetails.sourceCourseId ==
                        details.sourceCourseId))
              item,
        ];
      }
      _seriesId =
          details.sourceKind == CourseItemSourceKind.manual &&
              draft.sourceKind == AgendaItemSourceKind.manual &&
              details.sourceCourseId.startsWith('editor-series-')
          ? details.sourceCourseId
          : null;
      final monday = ref.read(timetableWeekOneProvider)[details.timetableId];
      state = state.copyWith(
        courseSelection: CourseQuickSelection.fromDrafts(
          _courseItems.isEmpty
              ? [draft]
              : _courseItems.map((i) => i.toDraft()).toList(),
          monday,
        ),
      );
    }
  }

  void selectType(ItemType type) {
    if (type != ItemType.course) {
      _courseColorUpdateScope = CourseColorUpdateScope.singleItem;
    }
    _updateDraft(ItemEditorDefaults.applyType(state.draft, type));
    if (type == ItemType.course && state.courseSelection == null) {
      state = state.copyWith(
        courseSelection: CourseQuickSelection.fromDrafts([state.draft], null),
      );
    }
  }

  void updateTitle(String value) =>
      _updateDraft(state.draft.copyWith(title: value));

  void updateDetails(String value) =>
      _updateDraft(state.draft.copyWith(notes: value));

  void updateLocation(String value) =>
      _updateDraft(state.draft.copyWith(location: value));

  void updateCourseNature(String value) {
    _updateDraft(
      state.draft.copyWith(
        courseDetails: state.draft.courseDetails.copyWith(courseNature: value),
      ),
    );
  }

  void updateCourseInstructor(String value) {
    _updateDraft(
      state.draft.copyWith(
        courseDetails: state.draft.courseDetails.copyWith(instructor: value),
      ),
    );
  }

  void selectCourseTimetable(String id) {
    _updateDraft(
      state.draft.copyWith(
        courseDetails: state.draft.courseDetails.copyWith(timetableId: id),
      ),
    );
    final monday = ref.read(timetableWeekOneProvider)[id];
    state = state.copyWith(
      courseSelection: !_courseSelectionChanged
          ? CourseQuickSelection.fromDrafts(
              _courseItems.isEmpty
                  ? [state.draft]
                  : _courseItems.map((i) => i.toDraft()).toList(),
              monday,
            )
          : CourseQuickSelection(
              monday: monday,
              weeks: state.courseSelection?.weeks ?? {1},
              weekdays: state.courseSelection?.weekdays ?? {1},
              periods: state.courseSelection?.periods ?? {1, 2},
            ),
    );
  }

  Future<void> setCourseMonday(DateTime date) async {
    final monday = DateTime(date.year, date.month, date.day - date.weekday + 1);
    final selection = state.courseSelection!;
    if (selection.monday == null && !_courseSelectionChanged) {
      state = state.copyWith(
        courseSelection: CourseQuickSelection.fromDrafts(
          _courseItems.isEmpty
              ? [state.draft]
              : _courseItems.map((i) => i.toDraft()).toList(),
          monday,
        ),
      );
    } else {
      _courseSelectionChanged = true;
      state = state.copyWith(
        courseSelection: selection.copyWith(monday: monday),
      );
    }
    _previewCourseSelection();
  }

  void toggleCourseNumber(String dimension, int number) {
    final selection = state.courseSelection!;
    final values = {
      ...switch (dimension) {
        'week' => selection.weeks,
        'day' => selection.weekdays,
        _ => selection.periods,
      },
    };
    if (!values.remove(number)) values.add(number);
    _courseSelectionChanged = true;
    _courseQuickTouched = true;
    state = state.copyWith(
      courseSelection: selection.copyWith(
        weeks: dimension == 'week' ? values : null,
        weekdays: dimension == 'day' ? values : null,
        periods: dimension == 'period' ? values : null,
      ),
    );
    _previewCourseSelection();
  }

  void _previewCourseSelection() {
    final selection = state.courseSelection;
    if (selection == null || selection.periods.isEmpty) return;
    final date = state.draft.timelineStartAt!;
    final preview = selection
        .copyWith(
          monday:
              selection.monday ??
              DateTime(date.year, date.month, date.day - date.weekday + 1),
        )
        .expand(state.draft);
    if (preview.isNotEmpty) {
      state = state.copyWith(
        draft: state.draft.copyWith(
          scheduleStartAt: preview.first.timelineStartAt,
          scheduleEndAt: preview.first.timelineEndAt,
        ),
      );
    }
  }

  void selectColor(
    ItemColorOption color, {
    CourseColorUpdateScope courseScope = CourseColorUpdateScope.singleItem,
  }) {
    _courseColorUpdateScope = courseScope;
    _updateDraft(state.draft.copyWith(color: color));
  }

  void toggleAllDay(bool value) {
    if (state.draft.type == ItemType.task ||
        state.draft.type == ItemType.memo) {
      return;
    }
    final currentStart = _rangeStart();
    final currentEnd = _rangeEnd(currentStart);
    if (value) {
      final start = DateTime(
        currentStart.year,
        currentStart.month,
        currentStart.day,
      );
      final end = DateTime(
        currentEnd.year,
        currentEnd.month,
        currentEnd.day,
        23,
        59,
      );
      _updateDraft(
        state.draft.copyWith(
          scheduleIsAllDay: true,
          scheduleStartAt: start,
          scheduleEndAt: end.isBefore(start)
              ? DateTime(start.year, start.month, start.day, 23, 59)
              : end,
        ),
      );
      return;
    }
    final start = DateTime(
      currentStart.year,
      currentStart.month,
      currentStart.day,
      9,
    );
    final end = DateUtils.isSameDay(currentStart, currentEnd)
        ? start.add(const Duration(hours: 1))
        : DateTime(currentEnd.year, currentEnd.month, currentEnd.day, 10);
    _updateDraft(
      state.draft.copyWith(
        scheduleIsAllDay: false,
        scheduleStartAt: start,
        scheduleEndAt: end.isBefore(start)
            ? start.add(const Duration(hours: 1))
            : end,
      ),
    );
  }

  void toggleScheduleCountdown(bool value) {
    if (state.draft.type != ItemType.schedule) {
      return;
    }
    _updateDraft(state.draft.copyWith(scheduleCountdownEnabled: value));
  }

  void selectReminder(ReminderOption option) {
    _updateDraft(state.draft.copyWith(reminder: option));
  }

  void selectRepeatRule(RepeatRule rule) {
    _updateDraft(state.draft.copyWith(repeatRule: rule));
  }

  void updateStartDate(DateTime date) {
    final currentStart = _rangeStart();
    final currentEnd = _rangeEnd(currentStart);
    final start = DateTime(
      date.year,
      date.month,
      date.day,
      currentStart.hour,
      currentStart.minute,
    );
    final end = DateTime(
      date.year,
      date.month,
      date.day,
      currentEnd.hour,
      currentEnd.minute,
    );
    _updateDraft(
      state.draft.copyWith(
        scheduleStartAt: start,
        scheduleEndAt: end.isBefore(start) ? start : end,
      ),
    );
    if (state.draft.type == ItemType.course) {
      final monday = state.courseSelection?.monday;
      _courseSelectionChanged = true;
      _courseQuickTouched = false;
      state = state.copyWith(
        courseSelection: CourseQuickSelection.fromDrafts([state.draft], monday),
      );
    }
  }

  void updateStartDateTime(DateTime dateTime) {
    final end = _rangeEnd(dateTime);
    _updateDraft(
      state.draft.copyWith(
        scheduleStartAt: dateTime,
        scheduleEndAt: end.isBefore(dateTime) ? dateTime : end,
      ),
    );
  }

  void updateStartTime(int hour, int minute) {
    _useCustomCourseTime();
    final currentStart = _rangeStart();
    final start = DateTime(
      currentStart.year,
      currentStart.month,
      currentStart.day,
      hour,
      minute,
    );
    final end = _rangeEnd(start);
    _updateDraft(
      state.draft.copyWith(
        scheduleStartAt: start,
        scheduleEndAt: end.isBefore(start) ? start : end,
      ),
    );
  }

  void updateEndDate(DateTime date) {
    final currentEnd = _rangeEnd(_rangeStart());
    _updateDraft(
      state.draft.copyWith(
        scheduleEndAt: DateTime(
          date.year,
          date.month,
          date.day,
          currentEnd.hour,
          currentEnd.minute,
        ),
      ),
    );
  }

  void updateEndTime(int hour, int minute) {
    _useCustomCourseTime();
    final currentEnd = _rangeEnd(_rangeStart());
    _updateDraft(
      state.draft.copyWith(
        scheduleEndAt: DateTime(
          currentEnd.year,
          currentEnd.month,
          currentEnd.day,
          hour,
          minute,
        ),
      ),
    );
  }

  void updateEndDateTime(DateTime dateTime) {
    _updateDraft(state.draft.copyWith(scheduleEndAt: dateTime));
  }

  void updateDeadlineDate(DateTime date) {
    final current = state.draft.deadlineAt ?? DateTime.now();
    _updateDraft(
      state.draft.copyWith(
        taskDeadlineAt: DateTime(
          date.year,
          date.month,
          date.day,
          current.hour,
          current.minute,
        ),
      ),
    );
  }

  void updateDeadlineTime(int hour, int minute) {
    final current = state.draft.deadlineAt ?? DateTime.now();
    _updateDraft(
      state.draft.copyWith(
        taskDeadlineAt: DateTime(
          current.year,
          current.month,
          current.day,
          hour,
          minute,
        ),
      ),
    );
  }

  void updateDeadlineDateTime(DateTime dateTime) {
    _updateDraft(state.draft.copyWith(taskDeadlineAt: dateTime));
  }

  Future<bool> submit(ItemEditorValidationErrors errors) async {
    if (state.isSubmitting) return false;
    state = state.copyWith(errors: errors, submitSucceeded: false);
    if (errors.hasErrors) {
      return false;
    }

    state = state.copyWith(isSubmitting: true);
    final repository = ref.read(itemEditorRepositoryProvider);
    final saveDraft = SaveItemDraftUseCase(repository);
    var draft = _normalizeDraftForSave(state.draft);
    if (draft.type == ItemType.course) {
      draft = draft.copyWith(
        reminder: ReminderOption.none,
        repeatRule: RepeatRule.none,
      );
    }
    try {
      if (draft.type == ItemType.course) {
        final selection = state.courseSelection;
        if (selection == null ||
            (_courseQuickTouched &&
                (selection.monday == null ||
                    selection.weeks.isEmpty ||
                    selection.weekdays.isEmpty))) {
          state = state.copyWith(
            isSubmitting: false,
            submitError: '请设置开学第一周，并选择周数和星期',
          );
          return false;
        }
        final timetables = ref.read(courseTimetableRepositoryProvider.notifier);
        var timetableId = draft.courseDetails.timetableId;
        if (timetableId.isEmpty) {
          final timetable = await timetables.createTimetable(
            name: '我的课表',
            source: CourseTimetableSource.manual,
          );
          timetableId = timetable.id;
          state = state.copyWith(
            draft: state.draft.copyWith(
              courseDetails: state.draft.courseDetails.copyWith(
                timetableId: timetableId,
              ),
            ),
          );
        }
        if (draft.courseDetails.sourceKind == CourseItemSourceKind.manual &&
            draft.sourceKind == AgendaItemSourceKind.manual) {
          _seriesId ??= 'editor-series-${const Uuid().v4()}';
        }
        draft = draft.copyWith(
          courseDetails: draft.courseDetails.copyWith(
            timetableId: timetableId,
            sourceCourseId: _seriesId ?? draft.courseDetails.sourceCourseId,
          ),
        );
        final List<ItemDraft> drafts;
        if (_courseSelectionChanged || !state.isEditing) {
          drafts =
              selection.monday != null &&
                  selection.weeks.isNotEmpty &&
                  selection.weekdays.isNotEmpty
              ? selection.expand(draft)
              : [draft];
        } else {
          drafts = [
            for (final item
                in _courseItems.isEmpty ? <AgendaItem>[] : _courseItems)
              draft.copyWith(
                scheduleStartAt: item.timelineStartAt,
                scheduleEndAt: item.timelineEndAt,
              ),
          ];
        }
        final saved = await repository.saveCourseSeries(
          existingIds: _courseItems.isEmpty
              ? [if (state.itemId != null) state.itemId!]
              : _courseItems.map((i) => i.id).toList(),
          drafts: drafts.isEmpty ? [draft] : drafts,
        );
        _courseItems = saved;
        _courseSelectionChanged = false;
        final store = timetables.store;
        await timetables.setSelectedTimetables({
          ...store.selectedTimetableIds,
          timetableId,
        });
        if (selection.monday != null) {
          await ref
              .read(timetableWeekOneProvider.notifier)
              .setMonday(timetableId, selection.monday!);
        }
        state = state.copyWith(
          itemId: saved.first.id,
          draft: saved.first.toDraft(),
        );
      } else {
        await saveDraft(itemId: state.itemId, draft: draft);
      }
    } catch (_) {
      state = state.copyWith(isSubmitting: false, submitError: '保存失败，请重试');
      return false;
    }
    if (draft.type == ItemType.course &&
        state.itemId != null &&
        _courseColorUpdateScope == CourseColorUpdateScope.sameTitleCourses) {
      await repository.updateCourseColorByTitle(
        title: draft.title,
        color: draft.color,
      );
    }
    _courseColorUpdateScope = CourseColorUpdateScope.singleItem;
    state = state.copyWith(isSubmitting: false, submitSucceeded: true);
    return true;
  }

  void clearSubmitSucceeded() {
    if (state.submitSucceeded) {
      state = state.copyWith(submitSucceeded: false);
    }
  }

  void _updateDraft(ItemDraft draft) {
    state = state.copyWith(
      draft: _normalizeDraft(draft),
      errors: const ItemEditorValidationErrors(),
      submitSucceeded: false,
    );
  }

  void _useCustomCourseTime() {
    if (state.draft.type == ItemType.course && state.courseSelection != null) {
      _courseSelectionChanged = true;
      state = state.copyWith(
        courseSelection: state.courseSelection!.copyWith(periods: {}),
      );
    }
  }

  ItemDraft _normalizeDraft(ItemDraft draft) {
    if (draft.type == ItemType.task && draft.details is! TaskItemDetails) {
      return draft.copyWith(
        details: TaskItemDetails(
          deadlineAt:
              draft.timelineEndAt ??
              DateTime.now().add(const Duration(hours: 1)),
        ),
      );
    }
    return draft;
  }

  ItemDraft _normalizeDraftForSave(ItemDraft draft) {
    if (draft.type == ItemType.task && draft.deadlineAt == null) {
      return draft.copyWith(
        details: TaskItemDetails(
          deadlineAt: DateTime.now().add(const Duration(hours: 1)),
        ),
      );
    }
    return draft;
  }

  DateTime _rangeStart() {
    return state.draft.timelineStartAt ?? DateTime.now();
  }

  DateTime _rangeEnd(DateTime fallbackStart) {
    return state.draft.timelineEndAt ??
        fallbackStart.add(const Duration(hours: 1));
  }
}

final itemEditorPageControllerProvider =
    NotifierProvider.autoDispose<ItemEditorPageController, ItemEditorPageState>(
      ItemEditorPageController.new,
    );
