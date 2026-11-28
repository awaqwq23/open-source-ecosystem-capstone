import 'package:flutter/material.dart';

enum HomeWideLayoutScope { week, month }

enum HomeGridMode { timeGrid, courseGrid }

enum FirstDayOfWeek {
  monday,
  tuesday,
  wednesday,
  thursday,
  friday,
  saturday,
  sunday,
  today,
}

extension FirstDayOfWeekX on FirstDayOfWeek {
  int? get weekdayValue => switch (this) {
    FirstDayOfWeek.monday => DateTime.monday,
    FirstDayOfWeek.tuesday => DateTime.tuesday,
    FirstDayOfWeek.wednesday => DateTime.wednesday,
    FirstDayOfWeek.thursday => DateTime.thursday,
    FirstDayOfWeek.friday => DateTime.friday,
    FirstDayOfWeek.saturday => DateTime.saturday,
    FirstDayOfWeek.sunday => DateTime.sunday,
    FirstDayOfWeek.today => null,
  };
}

@immutable
class HomeSettings {
  const HomeSettings({
    this.timelineRows = const {},
    required this.dayStartTime,
    required this.blockDurationMinutes,
    required this.blockGapMinutes,
    required this.blockCount,
    required this.wideLayoutScope,
    required this.gridMode,
    required this.itemOpacityPercent,
    required this.firstDayOfWeek,
  });

  const HomeSettings.defaults()
    : timelineRows = const {},
      dayStartTime = const TimeOfDay(hour: 8, minute: 0),
      blockDurationMinutes = 60,
      blockGapMinutes = 0,
      blockCount = 12,
      wideLayoutScope = HomeWideLayoutScope.month,
      gridMode = HomeGridMode.courseGrid,
      itemOpacityPercent = 25,
      firstDayOfWeek = FirstDayOfWeek.monday;

  final Map<String, HomeTimelineRow> timelineRows;
  final TimeOfDay dayStartTime;
  final int blockDurationMinutes;
  final int blockGapMinutes;
  final int blockCount;
  final HomeWideLayoutScope wideLayoutScope;
  final HomeGridMode gridMode;
  final int itemOpacityPercent;
  final FirstDayOfWeek firstDayOfWeek;

  HomeSettings copyWith({
    Map<String, HomeTimelineRow>? timelineRows,
    TimeOfDay? dayStartTime,
    int? blockDurationMinutes,
    int? blockGapMinutes,
    int? blockCount,
    HomeWideLayoutScope? wideLayoutScope,
    HomeGridMode? gridMode,
    int? itemOpacityPercent,
    FirstDayOfWeek? firstDayOfWeek,
  }) {
    return HomeSettings(
      timelineRows: timelineRows ?? this.timelineRows,
      dayStartTime: dayStartTime ?? this.dayStartTime,
      blockDurationMinutes: blockDurationMinutes ?? this.blockDurationMinutes,
      blockGapMinutes: blockGapMinutes ?? this.blockGapMinutes,
      blockCount: blockCount ?? this.blockCount,
      wideLayoutScope: wideLayoutScope ?? this.wideLayoutScope,
      gridMode: gridMode ?? this.gridMode,
      itemOpacityPercent: itemOpacityPercent ?? this.itemOpacityPercent,
      firstDayOfWeek: firstDayOfWeek ?? this.firstDayOfWeek,
    );
  }
}

@immutable
class HomeTimelineRow {
  const HomeTimelineRow({
    required this.label,
    required this.alternateLabel,
    this.hidden = false,
  });
  final String label;
  final String alternateLabel;
  final bool hidden;

  Map<String, Object> toJson() => {
    'label': label,
    'alternateLabel': alternateLabel,
    'hidden': hidden,
  };
  factory HomeTimelineRow.fromJson(Map<String, dynamic> json) =>
      HomeTimelineRow(
        label: json['label'] as String? ?? '',
        alternateLabel: json['alternateLabel'] as String? ?? '',
        hidden: json['hidden'] as bool? ?? false,
      );
}
