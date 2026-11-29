import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/localization/locale_extensions.dart';
import 'package:luotopia/core/motion/app_motion.dart';
import 'package:luotopia/core/motion/app_motion_widgets.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_args.dart';
import 'package:luotopia/features/pages/item_editor/domain/use_cases/validate_item_draft.dart';
import 'package:luotopia/features/pages/item_editor/presentation/viewmodels/item_editor_header_view_model.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/domain/value_objects/course_period_schedule.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/data/repositories/timetable_week_one.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';
import 'package:luotopia/shared/presentation/widgets/app_date_time_pickers.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

const double _kEditorBaseRowHeight = 56;
const double _kEditorMultiLineMinHeight = 112;
const double _kEditorHorizontalPadding = 16;
const double _kEditorTrailingPadding = 12;
const double _kEditorErrorGap = 6;
const double _kEditorErrorBottomPadding = 4;
const _kValidateItemDraft = ValidateItemDraftUseCase();

class ItemEditorPage extends ConsumerStatefulWidget {
  const ItemEditorPage({this.args, this.autoPopOnSubmit = false, super.key});

  final ItemEditorArgs? args;
  final bool autoPopOnSubmit;

  @override
  ConsumerState<ItemEditorPage> createState() => _ItemEditorPageState();
}

class _ItemEditorPageState extends ConsumerState<ItemEditorPage> {
  late final TextEditingController _titleController;
  late final TextEditingController _detailsController;
  late final TextEditingController _locationController;
  late final TextEditingController _courseNatureController;
  late final TextEditingController _courseInstructorController;
  bool _typePickerShown = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController();
    _detailsController = TextEditingController();
    _locationController = TextEditingController();
    _courseNatureController = TextEditingController();
    _courseInstructorController = TextEditingController();
    Future<void>.microtask(
      () => ref
          .read(itemEditorPageControllerProvider.notifier)
          .initialize(widget.args),
    );
  }

  @override
  void didUpdateWidget(covariant ItemEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.args != widget.args) {
      _typePickerShown = false;
      Future<void>.microtask(
        () => ref
            .read(itemEditorPageControllerProvider.notifier)
            .initialize(widget.args),
      );
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _detailsController.dispose();
    _locationController.dispose();
    _courseNatureController.dispose();
    _courseInstructorController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(itemEditorPageControllerProvider.notifier);

    ref.listen<ItemEditorPageState>(itemEditorPageControllerProvider, (
      previous,
      next,
    ) {
      _syncControllers(next);
      if (next.submitSucceeded && mounted) {
        notifier.clearSubmitSucceeded();
        _showSnackBarIfPossible(context, context.l10n.editorSubmitSuccess);
        if (widget.autoPopOnSubmit) {
          Navigator.of(context).pop(true);
        }
      }
    });

    final state = ref.watch(itemEditorPageControllerProvider);
    _syncControllers(state);
    _tryShowTypePickerIfNeeded(context, state);
    final l10n = context.l10n;
    final isCourse = state.draft.type == ItemType.course;
    final isCompact = !ResponsiveBreakpoints.of(context).largerThan(MOBILE);
    final horizontalPadding = isCompact ? 20.0 : 32.0;

    return ui.Scaffold(
      headers: [
        ui.AppBar(
          title: Text(_createTitle(l10n, state)),
          trailing: [
            _SubmitActionButton(
              onPressed: state.canSubmit
                  ? () => _submit(context, ref, state)
                  : null,
              isSubmitting: state.isSubmitting,
            ),
          ],
        ),
      ],
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          12,
          horizontalPadding,
          32,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: AppEntrance(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TypeSelectorRow(
                    selectedType: state.draft.type,
                    onSelected: notifier.selectType,
                    taskLabel: l10n.editorTypeTask,
                    scheduleLabel: l10n.editorTypeSchedule,
                    memoLabel: l10n.editorTypeMemo,
                  ),
                  const Gap(20),
                  AppSchemaTransition(
                    schemaKey: state.draft.type,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _RoundedInputField(
                          containerKey: const ValueKey(
                            'item-editor-field-title',
                          ),
                          controller: _titleController,
                          hintText: _titleHint(l10n, state.draft.type),
                          errorText: state.errors.title,
                          onChanged: notifier.updateTitle,
                          trailing: _ColorTrigger(
                            color: state.draft.color.resolve(
                              Theme.of(context).brightness,
                            ),
                            onPressed: () => _showColorPicker(context, ref),
                          ),
                        ),
                        if (isCourse) ...[
                          const Gap(12),
                          _RoundedInputField(
                            containerKey: const ValueKey(
                              'item-editor-field-location',
                            ),
                            controller: _locationController,
                            hintText: _courseLocationHint(context),
                            onChanged: notifier.updateLocation,
                          ),
                          const Gap(12),
                          _RoundedInputField(
                            containerKey: const ValueKey(
                              'item-editor-field-course-nature',
                            ),
                            controller: _courseNatureController,
                            hintText: _courseNatureHint(context),
                            onChanged: notifier.updateCourseNature,
                          ),
                          const Gap(12),
                          _RoundedInputField(
                            containerKey: const ValueKey(
                              'item-editor-field-course-instructor',
                            ),
                            controller: _courseInstructorController,
                            hintText: _courseInstructorHint(context),
                            onChanged: notifier.updateCourseInstructor,
                          ),
                          const Gap(12),
                          _RoundedInputField(
                            containerKey: const ValueKey(
                              'item-editor-field-details',
                            ),
                            controller: _detailsController,
                            hintText: l10n.editorHintDetails,
                            onChanged: notifier.updateDetails,
                            maxLines: 4,
                          ),
                          const Gap(20),
                          _courseTimeFields(context, state),
                        ],
                        if (state.draft.type == ItemType.memo) ...[
                          const Gap(12),
                          _PlainActionRow(
                            rowKey: const ValueKey('item-editor-row-repeat'),
                            label: l10n.editorSectionRepeat,
                            value: _repeatLabel(l10n, state.draft.repeatRule),
                            onTap: () => _openRepeatSettings(
                              context,
                              ref,
                              state.draft.repeatRule,
                            ),
                          ),
                          const Gap(12),
                          _PlainActionRow(
                            rowKey: const ValueKey('item-editor-row-reminder'),
                            label: l10n.editorSectionReminder,
                            value: _reminderLabel(l10n, state.draft.reminder),
                            onTap: () => _openReminderSettings(
                              context,
                              ref,
                              state.draft.reminder,
                            ),
                          ),
                        ] else if (state.draft.type == ItemType.task) ...[
                          const Gap(12),
                          _PlainActionRow(
                            rowKey: const ValueKey('item-editor-row-deadline'),
                            label: l10n.editorFieldDeadline,
                            value: _formatDateTimeSummary(
                              context,
                              state.draft.deadlineAt!,
                              allDay: false,
                            ),
                            errorText: state.errors.deadline,
                            onTap: () =>
                                _pickDeadlineDateTime(context, ref, state),
                          ),
                          _PlainActionRow(
                            rowKey: const ValueKey('item-editor-row-repeat'),
                            label: l10n.editorSectionRepeat,
                            value: _repeatLabel(l10n, state.draft.repeatRule),
                            onTap: () => _openRepeatSettings(
                              context,
                              ref,
                              state.draft.repeatRule,
                            ),
                          ),
                          _PlainActionRow(
                            rowKey: const ValueKey('item-editor-row-reminder'),
                            label: l10n.editorSectionReminder,
                            value: _reminderLabel(l10n, state.draft.reminder),
                            onTap: () => _openReminderSettings(
                              context,
                              ref,
                              state.draft.reminder,
                            ),
                          ),
                        ] else if (!isCourse) ...[
                          const Gap(12),
                          _PlainActionRow(
                            rowKey: const ValueKey('item-editor-row-date'),
                            label: l10n.editorFieldDate,
                            value: _formatDate(
                              context,
                              state.draft.timelineStartAt!,
                            ),
                            onTap: () => _pickStartDate(context, ref, state),
                          ),
                          if (!isCourse)
                            _SwitchRow(
                              rowKey: const ValueKey('item-editor-row-all-day'),
                              label: _allDayLabel(context, state.draft.type),
                              value: state.draft.timelineIsAllDay,
                              onChanged: notifier.toggleAllDay,
                            ),
                          AppCollapsibleFieldGroup(
                            visible: !state.draft.timelineIsAllDay,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _PlainActionRow(
                                  rowKey: const ValueKey(
                                    'item-editor-row-start',
                                  ),
                                  labelKey: const ValueKey(
                                    'item-editor-row-start-label',
                                  ),
                                  trailingGroupKey: const ValueKey(
                                    'item-editor-row-start-trailing-group',
                                  ),
                                  valueKey: const ValueKey(
                                    'item-editor-row-start-value',
                                  ),
                                  trailingKey: const ValueKey(
                                    'item-editor-row-start-chevron',
                                  ),
                                  label: l10n.editorFieldStartTime,
                                  value: _formatTime(
                                    context,
                                    state.draft.timelineStartAt!,
                                  ),
                                  onTap: () =>
                                      _pickStartTime(context, ref, state),
                                ),
                                if (state.draft.type == ItemType.schedule)
                                  _PlainActionRow(
                                    rowKey: const ValueKey(
                                      'item-editor-row-end-time',
                                    ),
                                    label: l10n.editorFieldEndTime,
                                    value: _formatTime(
                                      context,
                                      state.draft.timelineEndAt!,
                                    ),
                                    errorText: state.errors.timeRange,
                                    onTap: () =>
                                        _pickEndTime(context, ref, state),
                                  ),
                              ],
                            ),
                          ),
                          if (state.draft.type != ItemType.course) ...[
                            if (state.draft.type == ItemType.schedule)
                              _SwitchRow(
                                rowKey: const ValueKey(
                                  'item-editor-row-countdown',
                                ),
                                label: _isChinese(context)
                                    ? '倒计时'
                                    : 'Countdown',
                                value: state.draft.scheduleCountdownEnabled,
                                onChanged: notifier.toggleScheduleCountdown,
                              ),
                            _PlainActionRow(
                              rowKey: const ValueKey('item-editor-row-repeat'),
                              label: l10n.editorSectionRepeat,
                              value: _repeatLabel(l10n, state.draft.repeatRule),
                              onTap: () => _openRepeatSettings(
                                context,
                                ref,
                                state.draft.repeatRule,
                              ),
                            ),
                            _PlainActionRow(
                              rowKey: const ValueKey(
                                'item-editor-row-reminder',
                              ),
                              label: l10n.editorSectionReminder,
                              value: _reminderLabel(l10n, state.draft.reminder),
                              onTap: () => _openReminderSettings(
                                context,
                                ref,
                                state.draft.reminder,
                              ),
                            ),
                          ],
                        ],
                        if (!isCourse) ...[
                          const Gap(12),
                          _RoundedInputField(
                            containerKey: const ValueKey(
                              'item-editor-field-location',
                            ),
                            controller: _locationController,
                            hintText: isCourse
                                ? _courseLocationHint(context)
                                : l10n.editorHintLocation,
                            onChanged: notifier.updateLocation,
                          ),
                          if (!isCourse) ...[
                            const Gap(12),
                            _RoundedInputField(
                              containerKey: const ValueKey(
                                'item-editor-field-details',
                              ),
                              controller: _detailsController,
                              hintText: l10n.editorHintDetails,
                              onChanged: notifier.updateDetails,
                              maxLines: 4,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _tryShowTypePickerIfNeeded(
    BuildContext context,
    ItemEditorPageState state,
  ) {
    final shouldShow =
        (widget.args?.showTypePickerOnLaunch ?? false) &&
        !state.isEditing &&
        !_typePickerShown;
    if (!shouldShow) {
      return;
    }
    _typePickerShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _showTypePicker(context, ref);
    });
  }

  Widget _courseTimeFields(BuildContext context, ItemEditorPageState state) {
    final notifier = ref.read(itemEditorPageControllerProvider.notifier);
    final selection = state.courseSelection;
    final store = ref.watch(courseTimetableRepositoryProvider);
    final chinese = _isChinese(context);
    final timetableId = state.draft.courseDetails.timetableId;
    final monday =
        selection?.monday ?? ref.watch(timetableWeekOneProvider)[timetableId];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          chinese ? '上课时间' : 'Class times',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const Gap(12),
        if (store.timetables.isNotEmpty)
          DropdownButtonFormField<String>(
            key: ValueKey('course-timetable-$timetableId'),
            initialValue: store.timetables.any((t) => t.id == timetableId)
                ? timetableId
                : null,
            decoration: InputDecoration(
              labelText: chinese ? '保存到课表' : 'Timetable',
            ),
            items: [
              for (final timetable in store.timetables)
                DropdownMenuItem(
                  value: timetable.id,
                  child: Text(timetable.name),
                ),
            ],
            onChanged: (id) {
              if (id != null) notifier.selectCourseTimetable(id);
            },
          ),
        _PlainActionRow(
          rowKey: const ValueKey('course-week-one'),
          label: chinese ? '开学第一周' : 'First week of term',
          value: monday == null
              ? (chinese ? '请选择日期' : 'Choose date')
              : _formatDate(context, monday),
          onTap: () async {
            final date = await AppDateTimePickers.pickDate(
              context,
              initialDate:
                  monday ?? state.draft.timelineStartAt ?? DateTime.now(),
            );
            if (date != null && mounted) await notifier.setCourseMonday(date);
          },
        ),
        _PlainActionRow(
          rowKey: const ValueKey('item-editor-row-date'),
          label: context.l10n.editorFieldDate,
          value: _formatDate(context, state.draft.timelineStartAt!),
          onTap: () => _pickStartDate(context, ref, state),
        ),
        _PlainActionRow(
          rowKey: const ValueKey('item-editor-row-start'),
          label: context.l10n.editorFieldStartTime,
          value: _formatTime(context, state.draft.timelineStartAt!),
          onTap: () => _pickStartTime(context, ref, state),
        ),
        _PlainActionRow(
          rowKey: const ValueKey('item-editor-row-end-time'),
          label: context.l10n.editorFieldEndTime,
          value: _formatTime(context, state.draft.timelineEndAt!),
          errorText: state.errors.timeRange,
          onTap: () => _pickEndTime(context, ref, state),
        ),
        if (selection != null) ...[
          const Gap(12),
          _CourseNumberGrid(
            title: chinese ? '周数（可多选）' : 'Weeks (multiple)',
            dimension: 'week',
            count: selection.weeks.fold(
              25,
              (count, week) => week > count ? week : count,
            ),
            selected: selection.weeks,
            onPressed: (number) => notifier.toggleCourseNumber('week', number),
          ),
          const Gap(16),
          _CourseNumberGrid(
            title: chinese ? '节次（可多选）' : 'Periods (multiple)',
            dimension: 'period',
            count: CoursePeriodSchedule.periods.length,
            selected: selection.periods,
            onPressed: (number) =>
                notifier.toggleCourseNumber('period', number),
          ),
          const Gap(16),
          _CourseNumberGrid(
            title: chinese ? '星期（可多选）' : 'Weekdays (multiple)',
            dimension: 'day',
            count: 7,
            selected: selection.weekdays,
            labels: chinese
                ? const ['一', '二', '三', '四', '五', '六', '日']
                : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'],
            onPressed: (number) => notifier.toggleCourseNumber('day', number),
          ),
        ],
        if (state.submitError != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              state.submitError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }

  void _syncControllers(ItemEditorPageState state) {
    _syncTextController(_titleController, state.draft.title);
    _syncTextController(_detailsController, state.draft.notes);
    _syncTextController(_locationController, state.draft.location);
    _syncTextController(
      _courseNatureController,
      state.draft.courseDetails.courseNature,
    );
    _syncTextController(
      _courseInstructorController,
      state.draft.courseDetails.instructor,
    );
  }

  void _syncTextController(TextEditingController controller, String text) {
    if (controller.text == text) {
      return;
    }

    controller.value = controller.value.copyWith(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: TextRange.empty,
    );
  }

  Future<void> _submit(
    BuildContext context,
    WidgetRef ref,
    ItemEditorPageState state,
  ) async {
    final l10n = context.l10n;
    final errors = _kValidateItemDraft(state.draft, l10n);
    final success = await ref
        .read(itemEditorPageControllerProvider.notifier)
        .submit(errors);

    if (!success && context.mounted) {
      _showSnackBarIfPossible(
        context,
        ref.read(itemEditorPageControllerProvider).submitError ??
            l10n.editorSubmitInvalid,
      );
    }
  }

  void _showSnackBarIfPossible(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) {
      return;
    }
    try {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      // 当前层级没有可展示 SnackBar 的 Material Scaffold 时静默跳过，避免阻断提交流程。
    }
  }

  Future<void> _showColorPicker(BuildContext context, WidgetRef ref) {
    final state = ref.read(itemEditorPageControllerProvider);
    final l10n = context.l10n;

    return ui.openSheet<void>(
      context: context,
      position: ui.OverlayPosition.bottom,
      builder: (sheetContext) {
        return AppSheetEntrance(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.editorColorPickerTitle,
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final color in ItemColorOption.values)
                      _ColorChoiceChip(
                        color: color.resolve(Theme.of(context).brightness),
                        label: _colorLabel(l10n, color),
                        selected: state.draft.color == color,
                        onPressed: () async {
                          ui.closeDrawer(sheetContext);
                          final scope = await _resolveColorUpdateScope(
                            context,
                            ref,
                            color,
                          );
                          if (scope == null || !mounted) {
                            return;
                          }
                          ref
                              .read(itemEditorPageControllerProvider.notifier)
                              .selectColor(color, courseScope: scope);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<CourseColorUpdateScope?> _resolveColorUpdateScope(
    BuildContext context,
    WidgetRef ref,
    ItemColorOption color,
  ) async {
    final state = ref.read(itemEditorPageControllerProvider);
    if (!state.isEditing ||
        state.draft.type != ItemType.course ||
        state.draft.color == color ||
        state.draft.title.trim().isEmpty) {
      return CourseColorUpdateScope.singleItem;
    }
    return _showCourseColorScopeDialog(context, state.draft.title.trim());
  }

  Future<CourseColorUpdateScope?> _showCourseColorScopeDialog(
    BuildContext context,
    String title,
  ) {
    final isZh = _isChinese(context);
    return showDialog<CourseColorUpdateScope>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(isZh ? '应用颜色到哪里？' : 'Apply color to'),
          content: Text(
            isZh
                ? '要只修改当前这一项，还是修改所有名称为「$title」的课程？'
                : 'Change only this item, or every course named "$title"?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(isZh ? '取消' : 'Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(CourseColorUpdateScope.singleItem),
              child: Text(isZh ? '只改这一项' : 'This item'),
            ),
            TextButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(CourseColorUpdateScope.sameTitleCourses),
              child: Text(isZh ? '改这门课程' : 'All same-name courses'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showTypePicker(BuildContext context, WidgetRef ref) {
    final state = ref.read(itemEditorPageControllerProvider);
    final l10n = context.l10n;

    return ui.openSheet<void>(
      context: context,
      position: ui.OverlayPosition.bottom,
      builder: (sheetContext) {
        return AppSheetEntrance(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: RadioGroup<ItemType>(
              groupValue: state.draft.type,
              onChanged: (value) {
                if (value == null) {
                  return;
                }
                ref
                    .read(itemEditorPageControllerProvider.notifier)
                    .selectType(value);
                ui.closeDrawer(sheetContext);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isChinese(context) ? '选择事项类型' : 'Choose item type',
                    style: Theme.of(sheetContext).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 16),
                  RadioListTile<ItemType>(
                    value: ItemType.task,
                    title: Text(l10n.editorTypeTask),
                  ),
                  RadioListTile<ItemType>(
                    value: ItemType.schedule,
                    title: Text(l10n.editorTypeSchedule),
                  ),
                  RadioListTile<ItemType>(
                    value: ItemType.memo,
                    title: Text(l10n.editorTypeMemo),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickStartDate(
    BuildContext context,
    WidgetRef ref,
    ItemEditorPageState state,
  ) async {
    final picked = await AppDateTimePickers.pickDate(
      context,
      initialDate: state.draft.timelineStartAt ?? DateTime.now(),
    );
    if (picked != null && mounted) {
      ref
          .read(itemEditorPageControllerProvider.notifier)
          .updateStartDate(picked);
    }
  }

  Future<void> _pickStartTime(
    BuildContext context,
    WidgetRef ref,
    ItemEditorPageState state,
  ) async {
    final picked = await AppDateTimePickers.pickTime(
      context,
      initialTime: TimeOfDay.fromDateTime(
        state.draft.timelineStartAt ?? DateTime.now(),
      ),
    );
    if (picked != null && mounted) {
      ref
          .read(itemEditorPageControllerProvider.notifier)
          .updateStartTime(picked.hour, picked.minute);
    }
  }

  Future<void> _pickEndTime(
    BuildContext context,
    WidgetRef ref,
    ItemEditorPageState state,
  ) async {
    final picked = await AppDateTimePickers.pickTime(
      context,
      initialTime: TimeOfDay.fromDateTime(
        state.draft.timelineEndAt ?? DateTime.now(),
      ),
    );
    if (picked != null && mounted) {
      ref
          .read(itemEditorPageControllerProvider.notifier)
          .updateEndTime(picked.hour, picked.minute);
    }
  }

  Future<void> _pickDeadlineDateTime(
    BuildContext context,
    WidgetRef ref,
    ItemEditorPageState state,
  ) async {
    final initialDateTime = state.draft.deadlineAt ?? DateTime.now();
    final picked = await AppDateTimePickers.pickDateTime(
      context,
      initialDateTime: initialDateTime,
    );

    if (picked != null && mounted) {
      ref
          .read(itemEditorPageControllerProvider.notifier)
          .updateDeadlineDateTime(picked);
    }
  }

  Future<void> _openRepeatSettings(
    BuildContext context,
    WidgetRef ref,
    RepeatRule current,
  ) async {
    final result = await context.openModal<RepeatRule>(
      AppRoutePaths.repeatSettings,
      extra: current,
    );
    if (result != null && mounted) {
      ref
          .read(itemEditorPageControllerProvider.notifier)
          .selectRepeatRule(result);
    }
  }

  Future<void> _openReminderSettings(
    BuildContext context,
    WidgetRef ref,
    ReminderOption current,
  ) async {
    final result = await context.openModal<ReminderOption>(
      AppRoutePaths.reminderSettings,
      extra: current,
    );
    if (result != null && mounted) {
      ref
          .read(itemEditorPageControllerProvider.notifier)
          .selectReminder(result);
    }
  }

  String _createTitle(AppLocalizations l10n, ItemEditorPageState state) {
    if (state.isEditing) {
      return switch (state.draft.type) {
        ItemType.task => l10n.editorEditTask,
        ItemType.schedule => l10n.editorEditSchedule,
        ItemType.memo => l10n.editorEditMemo,
        ItemType.course => _isChinese(context) ? '编辑课程' : 'Edit course',
      };
    }

    return switch (state.draft.type) {
      ItemType.task => l10n.editorCreateTask,
      ItemType.schedule => l10n.editorCreateSchedule,
      ItemType.memo => l10n.editorCreateMemo,
      ItemType.course => _isChinese(context) ? '创建课程' : 'Create course',
    };
  }

  String _titleHint(AppLocalizations l10n, ItemType type) {
    return switch (type) {
      ItemType.task => l10n.editorHintTaskTitle,
      ItemType.schedule => l10n.editorHintScheduleTitle,
      ItemType.memo => l10n.editorHintMemoTitle,
      ItemType.course => l10n.editorHintCourseTitle,
    };
  }

  String _colorLabel(AppLocalizations l10n, ItemColorOption color) {
    return switch (color) {
      ItemColorOption.sky => l10n.editorColorSky,
      ItemColorOption.jade => l10n.editorColorJade,
      ItemColorOption.amber => l10n.editorColorAmber,
      ItemColorOption.coral => l10n.editorColorCoral,
      ItemColorOption.orchid => l10n.editorColorOrchid,
      ItemColorOption.slate => l10n.editorColorSlate,
      ItemColorOption.rose => l10n.editorColorRose,
      ItemColorOption.lime => l10n.editorColorLime,
      ItemColorOption.indigo => l10n.editorColorIndigo,
      ItemColorOption.teal => l10n.editorColorTeal,
      ItemColorOption.crimson => l10n.editorColorCrimson,
      ItemColorOption.violet => l10n.editorColorViolet,
    };
  }

  String _reminderLabel(AppLocalizations l10n, ReminderOption option) {
    return switch (option) {
      ReminderOption.none => l10n.editorReminderNone,
      ReminderOption.atTime => l10n.editorReminderAtTime,
      ReminderOption.fiveMinutesBefore => l10n.editorReminderFiveMinutes,
      ReminderOption.fifteenMinutesBefore => l10n.editorReminderFifteenMinutes,
      ReminderOption.oneHourBefore => l10n.editorReminderOneHour,
      ReminderOption.oneDayBefore => l10n.editorReminderOneDay,
    };
  }

  String _repeatLabel(AppLocalizations l10n, RepeatRule rule) {
    return switch (rule) {
      RepeatRule.none => l10n.editorRepeatNone,
      RepeatRule.everyDay => l10n.editorRepeatDaily,
      RepeatRule.weekdays => l10n.editorRepeatWeekdays,
      RepeatRule.everyWeek => l10n.editorRepeatWeekly,
      RepeatRule.everyMonth => l10n.editorRepeatMonthly,
      RepeatRule.everyYear => l10n.editorRepeatYearly,
    };
  }

  String _formatDate(BuildContext context, DateTime value) {
    return MaterialLocalizations.of(context).formatMediumDate(value);
  }

  String _formatTime(BuildContext context, DateTime value) {
    return MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(value),
      alwaysUse24HourFormat: true,
    );
  }

  String _formatDateTimeSummary(
    BuildContext context,
    DateTime value, {
    required bool allDay,
  }) {
    if (allDay) {
      return _formatDate(context, value);
    }
    return '${_formatDate(context, value)}  ${_formatTime(context, value)}';
  }

  String _allDayLabel(BuildContext context, ItemType type) {
    if (type == ItemType.schedule && _isChinese(context)) {
      return '全天日程';
    }
    if (type == ItemType.schedule) {
      return 'All-day schedule';
    }
    return context.l10n.editorAllDayTitle;
  }

  String _courseNatureHint(BuildContext context) {
    return _isChinese(context) ? '课程性质（如：必修/选修）' : 'Course nature';
  }

  String _courseInstructorHint(BuildContext context) {
    return _isChinese(context) ? '教师' : 'Instructor';
  }

  String _courseLocationHint(BuildContext context) {
    return _isChinese(context) ? '地点' : 'Location';
  }

  bool _isChinese(BuildContext context) {
    return Localizations.localeOf(
      context,
    ).languageCode.toLowerCase().startsWith('zh');
  }
}

class _CourseNumberGrid extends StatelessWidget {
  const _CourseNumberGrid({
    required this.title,
    required this.dimension,
    required this.count,
    required this.selected,
    required this.onPressed,
    this.labels,
  });

  final String title;
  final String dimension;
  final int count;
  final Set<int> selected;
  final ValueChanged<int> onPressed;
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Gap(10),
        LayoutBuilder(
          builder: (context, constraints) {
            final size = ((constraints.maxWidth - 48) / 7).clamp(28.0, 48.0);
            return SizedBox(
              width: size * 7 + 48,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var number = 1; number <= count; number++)
                    Semantics(
                      selected: selected.contains(number),
                      button: true,
                      label: '$title $number',
                      child: Material(
                        color: selected.contains(number)
                            ? colors.primary
                            : colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: ValueKey('course-$dimension-$number'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onPressed(number),
                          child: SizedBox(
                            width: size,
                            height: size,
                            child: Center(
                              child: Text(
                                labels?[number - 1] ?? '$number',
                                style: TextStyle(
                                  color: selected.contains(number)
                                      ? colors.onPrimary
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _TypeSelectorRow extends StatelessWidget {
  const _TypeSelectorRow({
    required this.selectedType,
    required this.onSelected,
    required this.taskLabel,
    required this.scheduleLabel,
    required this.memoLabel,
  });

  final ItemType selectedType;
  final ValueChanged<ItemType> onSelected;
  final String taskLabel;
  final String scheduleLabel;
  final String memoLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _TypeButton(
            selected: selectedType == ItemType.schedule,
            icon: AppIcons.itemTypeSchedule,
            label: scheduleLabel,
            onPressed: () => onSelected(ItemType.schedule),
          ),
        ),
        const Gap(12),
        Expanded(
          child: _TypeButton(
            selected: selectedType == ItemType.task,
            icon: AppIcons.itemTypeTask,
            label: taskLabel,
            onPressed: () => onSelected(ItemType.task),
          ),
        ),
        const Gap(12),
        Expanded(
          child: _TypeButton(
            selected: selectedType == ItemType.memo,
            icon: AppIcons.itemTypeMemo,
            label: memoLabel,
            onPressed: () => onSelected(ItemType.memo),
          ),
        ),
      ],
    );
  }
}

class _TypeButton extends StatelessWidget {
  const _TypeButton({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onPressed,
        child: AnimatedContainer(
          duration: AppMotion.brisk,
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: selected
                ? theme.colorScheme.primaryContainer.withValues(alpha: 0.28)
                : theme.colorScheme.surfaceContainerHigh.withValues(
                    alpha: 0.18,
                  ),
          ),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const Gap(8),
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorTrigger extends StatelessWidget {
  const _ColorTrigger({required this.color, required this.onPressed});

  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.l10n.editorColorPickerTitle,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.14),
        minimumSize: const Size(32, 32),
        maximumSize: const Size(32, 32),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const CircleBorder(),
      ),
      icon: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

class _ColorChoiceChip extends StatelessWidget {
  const _ColorChoiceChip({
    required this.color,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? color
                  : Theme.of(context).colorScheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
            color: color.withValues(alpha: selected ? 0.16 : 0.08),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const Gap(8),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubmitActionButton extends StatelessWidget {
  const _SubmitActionButton({
    required this.onPressed,
    required this.isSubmitting,
  });

  final VoidCallback? onPressed;
  final bool isSubmitting;

  @override
  Widget build(BuildContext context) {
    if (isSubmitting) {
      return SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      );
    }

    return ui.IconButton.ghost(
      onPressed: onPressed,
      icon: const Icon(AppIcons.submitCreate),
    );
  }
}

class _RoundedInputField extends StatelessWidget {
  const _RoundedInputField({
    this.containerKey,
    required this.controller,
    required this.hintText,
    this.errorText,
    this.trailing,
    this.maxLines = 1,
    this.onChanged,
  });

  final Key? containerKey;
  final TextEditingController controller;
  final String hintText;
  final String? errorText;
  final Widget? trailing;
  final int maxLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isSingleLine = maxLines == 1;
    final minHeight = isSingleLine
        ? _kEditorBaseRowHeight
        : _kEditorMultiLineMinHeight;
    final maxHeight = isSingleLine
        ? _kEditorBaseRowHeight
        : _kEditorBaseRowHeight * maxLines;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: containerKey,
          constraints: BoxConstraints(
            minHeight: minHeight,
            maxHeight: maxHeight,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.6,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  onChanged: onChanged,
                  textAlignVertical: isSingleLine
                      ? TextAlignVertical.center
                      : null,
                  minLines: isSingleLine ? 1 : 4,
                  maxLines: maxLines,
                  decoration: InputDecoration(
                    hintText: hintText,
                    border: InputBorder.none,
                    isCollapsed: false,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: _kEditorHorizontalPadding,
                      vertical: 16,
                    ),
                  ),
                ),
              ),
              if (trailing != null) ...[
                Padding(
                  padding: const EdgeInsets.only(
                    right: _kEditorTrailingPadding,
                  ),
                  child: trailing!,
                ),
              ],
            ],
          ),
        ),
        if (errorText != null) ...[
          const Gap(_kEditorErrorGap),
          Text(
            errorText!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    this.rowKey,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final Key? rowKey;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: rowKey,
      height: _kEditorBaseRowHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.titleMedium),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ),
    );
  }
}

class _PlainActionRow extends StatelessWidget {
  const _PlainActionRow({
    this.rowKey,
    this.labelKey,
    this.trailingGroupKey,
    this.valueKey,
    this.trailingKey,
    required this.label,
    required this.value,
    required this.onTap,
    this.errorText,
  });

  final Key? rowKey;
  final Key? labelKey;
  final Key? trailingGroupKey;
  final Key? valueKey;
  final Key? trailingKey;
  final String label;
  final String value;
  final VoidCallback onTap;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onTap,
          child: SizedBox(
            key: rowKey,
            height: _kEditorBaseRowHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    key: labelKey,
                    label,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Expanded(
                  child: Row(
                    key: trailingGroupKey,
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          key: valueKey,
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        key: trailingKey,
                        AppIcons.drillIn,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(bottom: _kEditorErrorBottomPadding),
            child: Text(
              errorText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
