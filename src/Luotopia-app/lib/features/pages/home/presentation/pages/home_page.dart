import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luotopia/app/router/app_navigator.dart';
import 'package:luotopia/app/router/app_route_paths.dart';
import 'package:luotopia/core/theme/app_icons.dart';
import 'package:luotopia/features/pages/home/domain/models/home_view_data.dart';
import 'package:luotopia/features/pages/home/presentation/layout/home_grid_metrics.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_header_view_model.dart';
import 'package:luotopia/features/pages/home/presentation/viewmodels/home_item_clipboard.dart';
import 'package:luotopia/features/pages/item_detail/domain/models/item_detail_args.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_args.dart';
import 'package:luotopia/features/pages/item_editor/domain/models/item_editor_prefill.dart';
import 'package:luotopia/features/pages/settings/domain/models/home_settings.dart';
import 'package:luotopia/features/pages/settings/domain/providers/settings_state_providers.dart';
import 'package:luotopia/features/pages/settings/presentation/viewmodels/settings_view_model.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/presentation/widgets/app_date_time_pickers.dart';
import 'package:responsive_framework/responsive_framework.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final viewModel = ref.read(homeHeaderViewModelProvider.notifier);
    final width = MediaQuery.sizeOf(context).width;
    final allowMonthLayout =
        _HomeGridLayoutSpec.canFitMonthLayout(width) &&
        ResponsiveBreakpoints.of(context).largerThan(TABLET);
    final homeSettings = ref.watch(appHomeSettingsProvider);
    final query = HomeViewQuery(
      localeTag: localeTag,
      allowMonthLayout: allowMonthLayout,
    );
    final viewData = ref.watch(homeViewDataProvider(query));
    final theme = Theme.of(context);

    return ui.Scaffold(
      headers: [
        ui.AppBar(
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          surfaceBlur: 0,
          surfaceOpacity: 0,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
          child: SizedBox(
            height: 72,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ui.IconButton.ghost(
                        icon: const Icon(AppIcons.previousPeriod),
                        onPressed: () => viewModel.showPrevious(viewData.scope),
                      ),
                      ui.Tooltip(
                        tooltip: (context) => Text(
                          homeSettings.gridMode == HomeGridMode.courseGrid
                              ? '切换为时间方格'
                              : '切换为课程方格',
                        ),
                        child: ui.IconButton.ghost(
                          icon: Icon(
                            homeSettings.gridMode == HomeGridMode.courseGrid
                                ? Icons.view_module
                                : Icons.view_agenda,
                          ),
                          onPressed: () {
                            ref
                                .read(settingsViewModelProvider.notifier)
                                .saveHomeSettings(
                                  homeSettings.copyWith(
                                    gridMode:
                                        homeSettings.gridMode ==
                                            HomeGridMode.courseGrid
                                        ? HomeGridMode.timeGrid
                                        : HomeGridMode.courseGrid,
                                  ),
                                );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                Center(
                  child: TextButton(
                    onPressed: () => _openTimePicker(context, ref, viewData),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            viewData.periodLabel,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                viewData.periodSubtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(AppIcons.expandSelection, size: 16),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ui.Tooltip(
                        tooltip: (context) => Text(
                          _isChinese(context) ? '返回本周' : 'Back to this week',
                        ),
                        child: ui.IconButton.ghost(
                          icon: const Icon(AppIcons.backToCurrentPeriod),
                          onPressed: () =>
                              viewModel.showCurrentPeriod(viewData.scope),
                        ),
                      ),
                      ui.IconButton.ghost(
                        icon: const Icon(AppIcons.nextPeriod),
                        onPressed: () => viewModel.showNext(viewData.scope),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              theme.colorScheme.surface,
              theme.colorScheme.surfaceContainerLowest,
            ],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
            child: Column(
              children: [
                Expanded(
                  child: _HomeGrid(
                    viewData: viewData,
                    itemOpacityFactor:
                        homeSettings.itemOpacityPercent.clamp(0, 100) / 100,
                    onPrevious: () => viewModel.showPrevious(viewData.scope),
                    onNext: () => viewModel.showNext(viewData.scope),
                    onSelectCell: (date, slotIndex) =>
                        viewModel.selectCell(date, slotIndex),
                    onOpenItem: (itemId) {
                      context.openSecondary(
                        AppRoutePaths.itemDetail,
                        extra: ItemDetailArgs(itemId: itemId),
                      );
                    },
                    onEditItem: (item) {
                      context.openItemEditorFlow(
                        extra: ItemEditorArgs(
                          itemId: item.item.id,
                          prefill: ItemEditorPrefill(
                            type: item.item.type,
                            title: item.item.title,
                            notes: item.item.notes,
                            location: item.item.location,
                            color: item.item.color,
                            isAllDay: item.item.timelineIsAllDay,
                            countdownEnabled:
                                item.item.scheduleCountdownEnabled,
                            reminder: item.item.reminder,
                            repeatRule: item.item.repeatRule,
                            startAt: item.item.timelineStartAt,
                            endAt: item.item.timelineEndAt,
                            deadlineAt: item.item.deadlineAt,
                            courseDetails: item.item.courseDetails,
                            sourceKind: item.item.sourceKind,
                            sourceRef: item.item.sourceRef,
                          ),
                        ),
                      );
                    },
                    onCreateFromCell: (date, slot) {
                      context.openItemEditorFlow(
                        extra: ItemEditorPrefill(
                          type: viewData.isCourseGrid
                              ? ItemType.course
                              : ItemType.schedule,
                          startAt: DateTime(
                            date.year,
                            date.month,
                            date.day,
                            slot.startMinute ~/ 60,
                            slot.startMinute % 60,
                          ),
                          endAt: DateTime(
                            date.year,
                            date.month,
                            date.day,
                            slot.endMinute ~/ 60,
                            slot.endMinute % 60,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _isChinese(BuildContext context) {
    return Localizations.localeOf(
      context,
    ).languageCode.toLowerCase().startsWith('zh');
  }

  Future<void> _openTimePicker(
    BuildContext context,
    WidgetRef ref,
    HomeViewData viewData,
  ) async {
    final picked = await AppDateTimePickers.pickDate(
      context,
      initialDate: viewData.periodSelection.anchor,
    );
    if (picked == null || !context.mounted) {
      return;
    }
    ref
        .read(homeHeaderViewModelProvider.notifier)
        .jumpToSelection(
          HomePeriodSelection(anchor: picked, scope: viewData.scope),
        );
  }
}

class _HomeGrid extends ConsumerStatefulWidget {
  const _HomeGrid({
    required this.viewData,
    required this.itemOpacityFactor,
    required this.onPrevious,
    required this.onNext,
    required this.onSelectCell,
    required this.onOpenItem,
    required this.onEditItem,
    required this.onCreateFromCell,
  });

  final HomeViewData viewData;
  final double itemOpacityFactor;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final void Function(DateTime date, int slotIndex) onSelectCell;
  final ValueChanged<String> onOpenItem;
  final ValueChanged<HomeLaidOutItem> onEditItem;
  final void Function(DateTime date, HomeTimeSlot slot) onCreateFromCell;

  @override
  ConsumerState<_HomeGrid> createState() => _HomeGridState();
}

class _HomeGridState extends ConsumerState<_HomeGrid> {
  final ScrollController _scrollController = ScrollController();
  bool _showPeriodNumber = true;
  AgendaItem? _copiedItem;

  @override
  void didUpdateWidget(covariant _HomeGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.viewData.isCourseGrid != oldWidget.viewData.isCourseGrid) {
      _showPeriodNumber = true;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(_HomeGridLayoutSpec.gridOuterRadius),
      child: Container(
        color: theme.colorScheme.surfaceContainerLowest,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _HomeGridLayout.fromConstraints(
              constraints: constraints,
              columnCount: widget.viewData.columns.length,
              timeSlots: widget.viewData.timeSlots,
            );

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity <= -260) {
                  widget.onNext();
                } else if (velocity >= 260) {
                  widget.onPrevious();
                }
              },
              onTapUp: (details) => _handleTap(details.localPosition, layout),
              onLongPressStart: (details) => _handleLongPress(
                details.localPosition,
                details.globalPosition,
                layout,
              ),
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(
                  layout.horizontalPadding,
                  layout.topPadding,
                  layout.horizontalPadding,
                  layout.bottomPadding,
                ),
                child: SizedBox(
                  width: layout.contentWidth,
                  height: layout.contentHeight,
                  child: Stack(
                    children: [
                      _TimelineHeaderCell(
                        width: layout.timelineLabelWidth,
                        height: layout.headerCellHeight,
                      ),
                      for (
                        var columnIndex = 0;
                        columnIndex < widget.viewData.columns.length;
                        columnIndex++
                      )
                        _HeaderCell(
                          column: widget.viewData.columns[columnIndex],
                          left: layout.columnLeft(columnIndex),
                          width: layout.columnWidth,
                          height: layout.headerCellHeight,
                        ),
                      for (final slot in widget.viewData.timeSlots)
                        _TimelineLabel(
                          slot: slot,
                          top: layout.rowTop(slot.index),
                          width: layout.timelineLabelWidth,
                          height: layout.cellSize,
                          showPeriodNumber: _showPeriodNumber,
                        ),
                      for (
                        var columnIndex = 0;
                        columnIndex < widget.viewData.columns.length;
                        columnIndex++
                      )
                        for (final slot in widget.viewData.timeSlots)
                          _GridSlot(
                            left: layout.columnLeft(columnIndex),
                            top: layout.rowTop(slot.index),
                            size: layout.columnWidth,
                            height: layout.cellSize,
                            highlight:
                                DateUtils.isSameDay(
                                  widget.viewData.selectedCell?.date,
                                  widget.viewData.columns[columnIndex].date,
                                ) &&
                                widget.viewData.selectedCell?.slot.index ==
                                    slot.index,
                          ),
                      for (final item in widget.viewData.items)
                        _AgendaBlock(
                          item: item,
                          opacityFactor: widget.itemOpacityFactor,
                          left: layout.itemLeft(item),
                          top: layout.itemTop(item),
                          width: layout.itemWidth(item),
                          height: layout.itemHeight(item),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _handleTap(Offset position, _HomeGridLayout layout) {
    final contentPosition = layout.contentOffsetFromViewport(
      position,
      scrollOffset: _scrollController.hasClients ? _scrollController.offset : 0,
    );

    if (contentPosition.dx >= 0 &&
        contentPosition.dx < layout.timelineWidth &&
        contentPosition.dy >= layout.headerHeight) {
      setState(() => _showPeriodNumber = !_showPeriodNumber);
      return;
    }

    final hit = _resolveHit(position, layout, contentPosition: contentPosition);
    if (hit == null) {
      return;
    }
    switch (hit) {
      case _ItemHit(:final item):
        widget.onOpenItem(item.item.id);
      case _CellHit(:final date, :final slotIndex):
        widget.onSelectCell(date, slotIndex);
    }
  }

  Future<void> _handleLongPress(
    Offset position,
    Offset globalPosition,
    _HomeGridLayout layout,
  ) async {
    final point = layout.contentOffsetFromViewport(
      position,
      scrollOffset: _scrollController.hasClients ? _scrollController.offset : 0,
    );
    if (point.dx >= 0 &&
        point.dx < layout.timelineWidth &&
        point.dy >= layout.headerHeight) {
      final index =
          ((point.dy - layout.headerHeight) / (layout.cellSize + layout.rowGap))
              .floor();
      if (index >= 0 && index < widget.viewData.timeSlots.length) {
        _editTimelineRow(widget.viewData.timeSlots[index]);
      }
      return;
    }
    final hit = _resolveHit(position, layout);
    if (hit == null) {
      return;
    }
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    final targetSlot = hit is _CellHit
        ? widget.viewData.timeSlots[hit.slotIndex]
        : null;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final anchor = overlay.globalToLocal(globalPosition);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        anchor & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        if (hit is _ItemHit) ...[
          PopupMenuItem(value: 'edit', child: Text(isZh ? '编辑' : 'Edit')),
          PopupMenuItem(value: 'delete', child: Text(isZh ? '删除' : 'Delete')),
          PopupMenuItem(value: 'copy', child: Text(isZh ? '复制' : 'Copy')),
        ] else ...[
          PopupMenuItem(value: 'create', child: Text(isZh ? '新建' : 'Create')),
          PopupMenuItem(
            value: 'paste',
            enabled: _copiedItem != null,
            child: Text(isZh ? '粘贴' : 'Paste'),
          ),
        ],
      ],
    );
    if (!mounted || action == null) return;
    switch (hit) {
      case _ItemHit(:final item):
        switch (action) {
          case 'edit':
            widget.onEditItem(item);
          case 'copy':
            _copiedItem = item.item;
          case 'delete':
            try {
              await ref
                  .read(agendaItemRepositoryProvider.notifier)
                  .deleteItem(item.item.id);
            } catch (error) {
              if (mounted) {
                await showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(isZh ? '删除失败' : 'Delete failed'),
                    content: Text(error.toString()),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(isZh ? '关闭' : 'Close'),
                      ),
                    ],
                  ),
                );
              }
            }
        }
      case _CellHit(:final date):
        final slot = targetSlot!;
        if (action == 'create') {
          widget.onCreateFromCell(date, slot);
        } else if (action == 'paste' && _copiedItem != null) {
          context.openItemEditorFlow(
            extra: homeItemPastePrefill(
              _copiedItem!,
              DateTime(
                date.year,
                date.month,
                date.day,
                slot.startMinute ~/ 60,
                slot.startMinute % 60,
              ),
            ),
          );
        }
    }
  }

  Future<void> _editTimelineRow(HomeTimeSlot slot) async {
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    var label = slot.shortLabel;
    var alternate = slot.label;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isZh ? '自定义左侧行' : 'Customize row'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: label,
              onChanged: (value) => label = value,
              decoration: InputDecoration(
                labelText: isZh ? '默认文字' : 'Default label',
              ),
            ),
            TextFormField(
              initialValue: alternate,
              onChanged: (value) => alternate = value,
              decoration: InputDecoration(
                labelText: isZh ? '点击后文字' : 'Label after tapping',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(isZh ? '取消' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(isZh ? '移除此行' : 'Remove row'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(isZh ? '保存' : 'Save'),
          ),
        ],
      ),
    );
    if (result != null && mounted) {
      final settings = ref.read(appHomeSettingsProvider);
      await ref
          .read(settingsViewModelProvider.notifier)
          .saveHomeSettings(
            settings.copyWith(
              timelineRows: {
                ...settings.timelineRows,
                '${settings.gridMode.name}:${slot.startMinute}':
                    HomeTimelineRow(
                      label: label.trim(),
                      alternateLabel: alternate.trim(),
                      hidden: result,
                    ),
              },
            ),
          );
    }
  }

  _GridHit? _resolveHit(
    Offset position,
    _HomeGridLayout layout, {
    Offset? contentPosition,
  }) {
    contentPosition ??= layout.contentOffsetFromViewport(
      position,
      scrollOffset: _scrollController.hasClients ? _scrollController.offset : 0,
    );
    final x = contentPosition.dx;
    final y = contentPosition.dy;
    if (x < 0 || y < 0 || y < layout.headerHeight || x < layout.timelineWidth) {
      return null;
    }

    for (var index = widget.viewData.items.length - 1; index >= 0; index--) {
      final item = widget.viewData.items[index];
      final itemShape = RRect.fromRectAndRadius(
        layout.itemRect(item),
        const Radius.circular(_HomeGridLayoutSpec.itemRadius),
      );
      if (itemShape.contains(contentPosition)) {
        return _ItemHit(item);
      }
    }

    final columnExtent = layout.columnWidth + layout.columnGap;
    final rowExtent = layout.cellSize + layout.rowGap;
    final columnIndex = ((x - layout.timelineWidth) / columnExtent).floor();
    final rowIndex = ((y - layout.headerHeight) / rowExtent).floor();
    if (columnIndex < 0 ||
        columnIndex >= widget.viewData.columns.length ||
        rowIndex < 0 ||
        rowIndex >= widget.viewData.timeSlots.length) {
      return null;
    }
    final columnLeft = layout.columnLeft(columnIndex);
    final rowTop = layout.rowTop(rowIndex);
    if (x < columnLeft ||
        x > columnLeft + layout.cellSize ||
        y < rowTop ||
        y > rowTop + layout.cellSize) {
      return null;
    }
    return _CellHit(widget.viewData.columns[columnIndex].date, rowIndex);
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({
    required this.column,
    required this.left,
    required this.width,
    required this.height,
  });

  final HomeDayColumn column;
  final double left;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      left: left,
      top: 0,
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < _HomeGridLayoutSpec.headerCompactWidth;
          final textColor = column.isToday
              ? theme.colorScheme.onSecondaryContainer
              : column.emphasize
              ? theme.colorScheme.onSurface
              : theme.colorScheme.onSurfaceVariant;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: column.isToday
                  ? theme.colorScheme.secondaryContainer
                  : theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(
                _HomeGridLayoutSpec.headerCellRadius,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact
                    ? _HomeGridLayoutSpec.headerCompactHorizontalPadding
                    : _HomeGridLayoutSpec.headerHorizontalPadding,
                vertical: compact
                    ? _HomeGridLayoutSpec.headerCompactVerticalPadding
                    : _HomeGridLayoutSpec.headerVerticalPadding,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      compact ? column.dateLabel : column.weekdayLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 1),
                      Text(
                        column.dateLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TimelineHeaderCell extends StatelessWidget {
  const _TimelineHeaderCell({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      left: 0,
      top: 0,
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(
            _HomeGridLayoutSpec.headerCellRadius,
          ),
        ),
      ),
    );
  }
}

class _TimelineLabel extends StatelessWidget {
  const _TimelineLabel({
    required this.slot,
    required this.top,
    required this.width,
    required this.height,
    this.showPeriodNumber = false,
  });

  final HomeTimeSlot slot;
  final double top;
  final double width;
  final double height;
  final bool showPeriodNumber;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final displayText = showPeriodNumber ? slot.shortLabel : slot.label;
    final clockRange =
        !showPeriodNumber &&
        RegExp(r'^\d{2}:\d{2}~\d{2}:\d{2}$').hasMatch(displayText);
    final backgroundColor = theme.colorScheme.surfaceContainerLow;

    return Positioned(
      left: 0,
      top: top,
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(
            _HomeGridLayoutSpec.gridCellRadius,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                clockRange ? displayText.replaceFirst('~', '\n') : displayText,
                maxLines: clockRange ? 2 : 1,
                softWrap: false,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  fontSize: HomeGridMetrics.timelineFontSize,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeGridLayout {
  const _HomeGridLayout({
    required this.timelineWidth,
    required this.columnGap,
    required this.rowGap,
    required this.headerHeight,
    required this.headerCellHeight,
    required this.columnWidth,
    required this.cellSize,
    required this.gridHeight,
    required this.contentHeight,
    required this.contentWidth,
    required this.horizontalPadding,
    required this.topPadding,
    required this.bottomPadding,
    required this.itemInset,
    required this.timeSlots,
  });

  factory _HomeGridLayout.fromConstraints({
    required BoxConstraints constraints,
    required int columnCount,
    required List<HomeTimeSlot> timeSlots,
  }) {
    const horizontalPadding = _HomeGridLayoutSpec.contentHorizontalPadding;
    const topPadding = _HomeGridLayoutSpec.contentTopPadding;
    const bottomPadding = _HomeGridLayoutSpec.contentBottomPadding;
    const columnGap = _HomeGridLayoutSpec.columnGap;
    const rowGap = _HomeGridLayoutSpec.rowGap;
    const headerHeight = _HomeGridLayoutSpec.headerHeight;
    const headerCellHeight = _HomeGridLayoutSpec.headerCellHeight;
    const itemInset = _HomeGridLayoutSpec.itemInset;
    final availableWidth = math.max(
      0.0,
      constraints.maxWidth - horizontalPadding * 2,
    );
    final safeColumnCount = math.max(1, columnCount);
    final columnWidth = HomeGridMetrics.computeColumnWidth(
      availableWidth: availableWidth,
      columnCount: safeColumnCount,
      columnGap: columnGap,
      minimumColumnWidth: _HomeGridLayoutSpec.minimumColumnWidth,
    );
    final timelineWidth = HomeGridMetrics.computeTimelineWidth(
      cellWidth: columnWidth,
    );
    final cellSize = HomeGridMetrics.computeRowHeight(
      availableHeight:
          constraints.maxHeight - topPadding - bottomPadding - headerHeight,
      rowCount: timeSlots.length,
      rowGap: rowGap,
    );
    final rowCount = timeSlots.length;
    final safeRowCount = math.max(0, rowCount);
    final gridHeight = safeRowCount == 0
        ? 0.0
        : safeRowCount * cellSize + (safeRowCount - 1) * rowGap;
    final contentWidth =
        timelineWidth +
        safeColumnCount * columnWidth +
        safeColumnCount * columnGap;

    return _HomeGridLayout(
      timelineWidth: timelineWidth,
      columnGap: columnGap,
      rowGap: rowGap,
      headerHeight: headerHeight,
      headerCellHeight: headerCellHeight,
      columnWidth: columnWidth,
      cellSize: cellSize,
      gridHeight: gridHeight,
      contentHeight: headerHeight + gridHeight,
      contentWidth: contentWidth,
      horizontalPadding: horizontalPadding,
      topPadding: topPadding,
      bottomPadding: bottomPadding,
      itemInset: itemInset,
      timeSlots: timeSlots,
    );
  }

  final double timelineWidth;
  final double columnGap;
  final double rowGap;
  final double headerHeight;
  final double headerCellHeight;
  final double columnWidth;
  final double cellSize;
  final double gridHeight;
  final double contentHeight;
  final double contentWidth;
  final double horizontalPadding;
  final double topPadding;
  final double bottomPadding;
  final double itemInset;
  final List<HomeTimeSlot> timeSlots;

  double get timelineLabelWidth => timelineWidth;

  Offset contentOffsetFromViewport(
    Offset viewportPosition, {
    required double scrollOffset,
  }) {
    return Offset(
      viewportPosition.dx - horizontalPadding,
      viewportPosition.dy + scrollOffset - topPadding,
    );
  }

  double columnLeft(int columnIndex) {
    return timelineWidth + columnGap + columnIndex * (columnWidth + columnGap);
  }

  double rowTop(int rowIndex) {
    return headerHeight + rowIndex * (cellSize + rowGap);
  }

  double minuteToPixel(int minute) {
    final slots = timeSlots;
    if (slots.isEmpty) return headerHeight;

    minute = minute.clamp(slots.first.startMinute, slots.last.endMinute);

    for (int i = 0; i < slots.length; i++) {
      final slot = slots[i];
      if (minute < slot.startMinute && i > 0) {
        // Between previous slot end and this slot start (gap)
        final prevSlotBottom = rowTop(i - 1) + cellSize;
        final gapDuration = slot.startMinute - slots[i - 1].endMinute;
        if (gapDuration <= 0) return rowTop(i);
        final gapRatio = (minute - slots[i - 1].endMinute) / gapDuration;
        return prevSlotBottom + gapRatio * rowGap;
      }
      if (minute >= slot.startMinute && minute <= slot.endMinute) {
        // Inside slot
        final slotDuration = slot.endMinute - slot.startMinute;
        if (slotDuration <= 0) return rowTop(i);
        final offset = (minute - slot.startMinute) / slotDuration;
        return rowTop(i) + offset * cellSize;
      }
    }

    return rowTop(slots.length - 1) + cellSize;
  }

  double itemLeft(HomeLaidOutItem item) {
    return columnLeft(item.columnIndex) + itemInset;
  }

  double itemTop(HomeLaidOutItem item) {
    return minuteToPixel(item.startMinute) + itemInset;
  }

  double itemWidth(HomeLaidOutItem item) {
    return math.max(
      _HomeGridLayoutSpec.minimumItemWidth,
      columnWidth - itemInset * 2,
    );
  }

  double itemHeight(HomeLaidOutItem item) {
    final top = minuteToPixel(item.startMinute);
    final bottom = minuteToPixel(item.endMinute);
    return math.max(
      0.0,
      math.min(
        math.max(
          _HomeGridLayoutSpec.minimumItemHeight,
          bottom - top - itemInset * 2,
        ),
        headerHeight + gridHeight - top - itemInset,
      ),
    );
  }

  Rect itemRect(HomeLaidOutItem item) {
    return Rect.fromLTWH(
      itemLeft(item),
      itemTop(item),
      itemWidth(item),
      itemHeight(item),
    );
  }
}

class _GridSlot extends StatelessWidget {
  const _GridSlot({
    required this.left,
    required this.top,
    required this.size,
    required this.height,
    required this.highlight,
  });

  final double left;
  final double top;
  final double size;
  final double height;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      left: left,
      top: top,
      width: size,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: highlight
              ? theme.colorScheme.primary.withValues(alpha: 0.18)
              : theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(
            _HomeGridLayoutSpec.gridCellRadius,
          ),
          border: Border.all(
            color: highlight
                ? theme.colorScheme.primary.withValues(alpha: 0.5)
                : Colors.transparent,
            width: 1,
          ),
        ),
      ),
    );
  }
}

class _AgendaBlock extends StatelessWidget {
  const _AgendaBlock({
    required this.item,
    required this.opacityFactor,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final HomeLaidOutItem item;
  final double opacityFactor;
  final double left;
  final double top;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = item.item.color.resolve(theme.brightness);
    final effectiveOpacity = opacityFactor.clamp(0.0, 1.0);
    final textBaseColor = theme.brightness == Brightness.dark
        ? Colors.white
        : Colors.black;

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: effectiveOpacity),
            borderRadius: BorderRadius.circular(_HomeGridLayoutSpec.itemRadius),
            border: Border.all(color: accent),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compactHeight =
                  constraints.maxHeight < _HomeGridLayoutSpec.itemCompactHeight;
              final ultraCompactHeight =
                  constraints.maxHeight <
                  _HomeGridLayoutSpec.itemUltraCompactHeight;
              final horizontalPadding =
                  constraints.maxWidth < _HomeGridLayoutSpec.itemCompactWidth
                  ? _HomeGridLayoutSpec.itemCompactHorizontalPadding
                  : _HomeGridLayoutSpec.itemHorizontalPadding;
              final verticalPadding = compactHeight
                  ? _HomeGridLayoutSpec.itemCompactVerticalPadding
                  : _HomeGridLayoutSpec.itemVerticalPadding;
              final contentHeight = math.max(
                0.0,
                constraints.maxHeight - verticalPadding * 2,
              );
              final isCourseItem = item.item.type == ItemType.course;
              final detailsText = _buildDetailsText(isCourseItem);
              final ultraCompactText = isCourseItem
                  ? _buildUltraCompactCourseText()
                  : item.item.title;
              final courseInstructor = item.item.courseDetails.instructor
                  .trim();
              final courseLocation = _resolveCourseLocation();
              final showDetails = isCourseItem
                  ? contentHeight >=
                        _HomeGridLayoutSpec.itemCourseDetailsMinContentHeight
                  : detailsText.isNotEmpty &&
                        contentHeight >=
                            _HomeGridLayoutSpec.itemDetailsMinContentHeight;
              final detailsMaxLines =
                  contentHeight >=
                      _HomeGridLayoutSpec.itemDetailsTwoLineContentHeight
                  ? 2
                  : 1;
              final effectiveDetailsMaxLines = isCourseItem
                  ? 2
                  : detailsMaxLines;
              final detailsSpacing = isCourseItem
                  ? 1.0
                  : _HomeGridLayoutSpec.itemDetailsSpacing;
              final titleMaxLines = switch (contentHeight) {
                < _HomeGridLayoutSpec.itemTitleSingleLineContentHeight => 1,
                _
                    when isCourseItem &&
                        contentHeight <
                            _HomeGridLayoutSpec
                                .itemCourseTitleTwoLineMinContentHeight =>
                  1,
                < _HomeGridLayoutSpec.itemTitleTwoLineContentHeight => 2,
                _ when showDetails => 2,
                _ => 3,
              };

              return Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  verticalPadding,
                  horizontalPadding,
                  verticalPadding,
                ),
                child: DefaultTextStyle(
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: textBaseColor,
                    fontWeight: FontWeight.normal,
                    height: ultraCompactHeight
                        ? 0.94
                        : compactHeight
                        ? 1
                        : 1.12,
                  ),
                  child: ultraCompactHeight
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            ultraCompactText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.max,
                          mainAxisAlignment: compactHeight
                              ? MainAxisAlignment.center
                              : MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(
                              fit: FlexFit.loose,
                              child: Text(
                                item.item.title,
                                maxLines: titleMaxLines,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (showDetails) ...[
                              SizedBox(height: detailsSpacing),
                              Flexible(
                                fit: FlexFit.loose,
                                child: isCourseItem
                                    ? Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            courseInstructor.isEmpty
                                                ? '-'
                                                : courseInstructor,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: textBaseColor
                                                      .withValues(alpha: 0.9),
                                                  height: 1.0,
                                                  fontWeight: FontWeight.normal,
                                                ),
                                          ),
                                          Text(
                                            courseLocation.isEmpty
                                                ? '-'
                                                : courseLocation,
                                            maxLines: 2,
                                            softWrap: true,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: textBaseColor
                                                      .withValues(alpha: 0.9),
                                                  height: 1.0,
                                                  fontWeight: FontWeight.normal,
                                                ),
                                          ),
                                        ],
                                      )
                                    : Text(
                                        detailsText,
                                        maxLines: effectiveDetailsMaxLines,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: textBaseColor.withValues(
                                                alpha: 0.9,
                                              ),
                                              height: isCourseItem ? 1.0 : null,
                                              fontWeight: FontWeight.normal,
                                            ),
                                      ),
                              ),
                            ],
                          ],
                        ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  String _buildDetailsText(bool isCourseItem) {
    if (!isCourseItem) {
      return item.item.notes;
    }
    final instructor = item.item.courseDetails.instructor.trim();
    final location = _resolveCourseLocation();
    final displayInstructor = instructor.isEmpty ? '-' : instructor;
    final displayLocation = location.isEmpty ? '-' : location;
    return '$displayInstructor\n$displayLocation';
  }

  String _buildUltraCompactCourseText() {
    final instructor = item.item.courseDetails.instructor.trim();
    final location = _resolveCourseLocation();
    final displayInstructor = instructor.isEmpty ? '-' : instructor;
    final displayLocation = location.isEmpty ? '-' : location;
    return '${item.item.title}｜$displayInstructor｜$displayLocation';
  }

  String _resolveCourseLocation() {
    final location = item.item.location.trim();
    if (location.isNotEmpty) {
      return location;
    }
    return item.item.location.trim();
  }
}

sealed class _GridHit {
  const _GridHit();
}

class _ItemHit extends _GridHit {
  const _ItemHit(this.item);

  final HomeLaidOutItem item;
}

class _CellHit extends _GridHit {
  const _CellHit(this.date, this.slotIndex);

  final DateTime date;
  final int slotIndex;
}

abstract final class _HomeGridLayoutSpec {
  static const gridOuterRadius = 12.0;
  static const gridCellRadius = 7.0;
  static const headerCellRadius = 8.0;
  static const itemRadius = 8.0;

  static const contentHorizontalPadding = 0.0;
  static const contentTopPadding = 4.0;
  static const contentBottomPadding = 6.0;
  static const columnGap = 2.0;
  static const rowGap = 2.0;
  static const headerHeight = 40.0;
  static const headerCellHeight = 38.0;
  static const minimumColumnWidth = 18.0;
  static const minimumItemWidth = 16.0;
  static const minimumItemHeight = 24.0;
  static const itemInset = 1.0;

  static const headerCompactWidth = 44.0;
  static const headerHorizontalPadding = 4.0;
  static const headerVerticalPadding = 4.0;
  static const headerCompactHorizontalPadding = 2.0;
  static const headerCompactVerticalPadding = 3.0;

  static const itemUltraCompactHeight = 28.0;
  static const itemCompactHeight = 36.0;
  static const itemCompactWidth = 56.0;
  static const itemCompactHorizontalPadding = 3.0;
  static const itemHorizontalPadding = 5.0;
  static const itemCompactVerticalPadding = 2.0;
  static const itemVerticalPadding = 4.0;
  static const itemDetailsSpacing = 4.0;
  static const itemTitleSingleLineContentHeight = 24.0;
  static const itemTitleTwoLineContentHeight = 42.0;
  static const itemCourseTitleTwoLineMinContentHeight = 34.0;
  static const itemDetailsMinContentHeight = 58.0;
  static const itemCourseDetailsMinContentHeight = 42.0;
  static const itemDetailsTwoLineContentHeight = 72.0;

  static const minMonthColumnWidth = 40.0;
  static const maxMonthColumnCount = 31;

  static bool canFitMonthLayout(double viewportWidth) {
    final requiredWidth =
        maxMonthColumnCount * minMonthColumnWidth +
        (maxMonthColumnCount - 1) * columnGap +
        HomeGridMetrics.computeTimelineWidth(cellWidth: minMonthColumnWidth) +
        contentHorizontalPadding * 2;
    return viewportWidth >= requiredWidth;
  }
}
