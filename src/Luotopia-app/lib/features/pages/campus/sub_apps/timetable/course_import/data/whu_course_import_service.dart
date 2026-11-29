import 'dart:convert';
import 'dart:math';

import 'package:luotopia/features/pages/campus/sub_apps/all_school_timetable/domain/models/all_school_timetable_models.dart';
import 'package:luotopia/features/whu_auth/domain/repositories/whu_auth_gateway.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/item_course_details.dart';
import 'package:luotopia/shared/domain/value_objects/course_period_schedule.dart';
import 'package:luotopia/shared/domain/value_objects/agenda_item_details.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';

class WhuCourseImportPayload {
  const WhuCourseImportPayload({
    required this.entries,
    required this.termLabel,
  });

  final List<WhuCourseImportEntry> entries;
  final String termLabel;

  List<ItemDraft> get items =>
      entries.map((entry) => entry.draft).toList(growable: false);
}

class WhuCourseImportEntry {
  const WhuCourseImportEntry({required this.draft, required this.matchQuery});

  final ItemDraft draft;
  final PersonalCourseMatchQuery matchQuery;
}

class WhuCourseImportService {
  final WhuServiceSession client;

  WhuCourseImportService({required this.client});

  static const _courseApiUrl =
      'https://jwgl.whu.edu.cn/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151';

  Future<WhuCourseImportPayload> loadCourses({
    required int year,
    required int semester,
    required DateTime weekOneMonday,
  }) async {
    final response = await client.post(
      Uri.parse(_courseApiUrl),
      body: {
        'validate': _generateValidate(),
        'xnm': '$year',
        'xqm': '${_mapSemester(semester)}',
        'xzlx': 'ck',
      },
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('教务接口请求失败（HTTP ${response.statusCode}）。');
    }

    final normalizedBody = response.body.replaceAll('\u00A0', '');
    final decoded = jsonDecode(normalizedBody);
    return WhuCourseFile.decode(
      decoded,
      weekOneMonday: weekOneMonday,
      termKey: '$year-${year + 1}-$semester',
      termLabel: '$year-${year + 1} 学期$semester',
      strict: false,
    );
  }

  int _mapSemester(int semester) {
    if (semester == 1) {
      return 3;
    }
    if (semester == 2) {
      return 12;
    }
    if (semester == 3) {
      return 16;
    }
    return 3;
  }

  String _generateValidate() {
    const chars = '0123456789abcdefghijklmnopqrstuvwxyz';
    final random = Random();
    final randomPart = List.generate(
      7,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
    return 'sl$randomPart${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
  }
}

class WhuCourseFile {
  static WhuCourseImportPayload decode(
    Object? decoded, {
    required DateTime weekOneMonday,
    String termKey = '',
    String termLabel = '',
    bool strict = true,
  }) {
    if (decoded is! Map) {
      throw FormatException('教务接口返回格式异常。');
    }
    final rawList = decoded['kbList'];
    if (rawList is! List) {
      throw FormatException('教务接口返回格式异常：未找到 kbList。');
    }
    if (rawList.isEmpty) {
      throw FormatException(strict ? '课表文件没有课程' : '当前学年学期未查询到课程，请确认学期设置与会话状态。');
    }

    final normalizedWeekOne = DateTime(
      weekOneMonday.year,
      weekOneMonday.month,
      weekOneMonday.day - (weekOneMonday.weekday - 1),
    );
    final courses = <_ParsedWhuCourse>[];
    var count = 0;
    for (final (index, rawItem) in rawList.indexed) {
      if (rawItem is! Map<String, dynamic>) {
        if (strict) throw FormatException('第${index + 1}行课程格式无效');
        continue;
      }
      final item = rawItem;
      final title = _pickFirstText(item, const ['kcmc']);
      final weekday = _parseWeekday(item['xqj'], item['xqjmc']) ?? -1;
      final sectionText = _pickFirstText(item, const ['jcs', 'jc', 'jcsm']);
      final periods = _parseClassPeriods(sectionText);
      final startText = _pickFirstText(item, const [
        'kssj',
        'sksj_kssj',
        'kssj_hhmm',
      ]);
      final endText = _pickFirstText(item, const [
        'jssj',
        'sksj_jssj',
        'jssj_hhmm',
      ]);
      final start = _parseClockMinute(startText);
      final end = _parseClockMinute(endText);
      final hasClock = start != null && end != null && end > start;
      final weeks = _parseWeekNumbers(
        _pickFirstText(item, const ['zcd', 'zcmc', 'zc']),
      );
      if (title.isEmpty ||
          weekday < 1 ||
          weekday > 7 ||
          weeks.isEmpty ||
          (periods.isEmpty && !hasClock) ||
          (strict &&
              ((sectionText.isNotEmpty && periods.isEmpty) ||
                  ((startText.isNotEmpty || endText.isNotEmpty) &&
                      !hasClock)))) {
        if (strict) throw FormatException('第${index + 1}行缺少有效的课程名称、周次、星期或节次');
        continue;
      }
      count += weeks.length * max(1, periods.length);
      if (count > 20000) throw const FormatException('文件展开后超过 20000 次课程');
      final courseNo = _pickFirstText(item, const ['kch', 'kch_id']);
      final teachingClassName = _pickFirstText(item, const ['jxbmc']);
      final sourceCourseId = _pickFirstText(item, const [
        'jxb_id',
        'jxbmc',
        'kch',
      ]);
      final courseNature = _pickFirstText(item, const [
        'kcxz',
        'kcxzmc',
        'kclbmc',
        'kclb',
      ]);
      final instructor = _pickFirstText(item, const ['xm']);
      final location = _pickFirstText(item, const ['cdmc']);
      final weekMeta = _pickFirstText(item, const ['zcd', 'zcmc', 'zc']);
      for (final period in periods.isEmpty ? <_ClassPeriod?>[null] : periods) {
        courses.add(
          _ParsedWhuCourse(
            title: title,
            weekday: weekday,
            classPeriod: period,
            weeks: weeks,
            courseNo: courseNo,
            teachingClassName: teachingClassName,
            sourceCourseId: sourceCourseId,
            courseNature: courseNature,
            instructor: instructor,
            location: location,
            weekMeta: weekMeta,
            notes: _pickFirstText(item, const ['bz']),
            startText: periods.length > 1 ? '' : startText,
            endText: periods.length > 1 ? '' : endText,
          ),
        );
      }
    }

    final colorByTitle = _assignCourseColors(
      courses.map((course) => course.title),
    );
    final entries = <WhuCourseImportEntry>[];
    for (final course in courses) {
      final color = colorByTitle[course.title] ?? _pickColor(course.title);
      for (final week in course.weeks) {
        final date = DateTime(
          normalizedWeekOne.year,
          normalizedWeekOne.month,
          normalizedWeekOne.day + (week - 1) * 7 + course.weekday - 1,
        );
        final periodTime = _parsePeriodTime(
          startText: course.startText,
          endText: course.endText,
          classFrom: course.classPeriod?.classFrom ?? 1,
          classTo: course.classPeriod?.classTo ?? 1,
        );
        final startMinute = periodTime.startMinute;
        final endMinute = periodTime.endMinute;
        final startAt = DateTime(
          date.year,
          date.month,
          date.day,
          startMinute ~/ 60,
          startMinute % 60,
        );
        final endAt = DateTime(
          date.year,
          date.month,
          date.day,
          endMinute ~/ 60,
          endMinute % 60,
        );
        final sectionText = course.classPeriod == null
            ? ''
            : '${course.classPeriod?.classFrom ?? 1}-${course.classPeriod?.classTo ?? 1}';
        final draft = ItemDraft(
          type: ItemType.course,
          title: course.title,
          notes: course.notes,
          location: course.location,
          color: color,
          reminder: ReminderOption.none,
          repeatRule: RepeatRule.none,
          details: CourseAgendaItemDetails(
            startAt: startAt,
            endAt: endAt,
            isAllDay: false,
            course: ItemCourseDetails(
              sourceKind: CourseItemSourceKind.whuJw,
              sourceCourseId: course.sourceCourseId,
              courseNature: course.courseNature,
              instructor: course.instructor,
              weekMeta: course.weekMeta,
            ),
          ),
          sourceKind: AgendaItemSourceKind.whuCourse,
          sourceRef: course.sourceCourseId,
        );
        entries.add(
          WhuCourseImportEntry(
            draft: draft,
            matchQuery: PersonalCourseMatchQuery(
              termKey: termKey,
              courseNo: course.courseNo,
              courseName: course.title,
              teachingClassName: course.teachingClassName,
              instructor: course.instructor,
              weekday: course.weekday,
              sectionText: sectionText,
              locationText: course.location,
              date: date,
            ),
          ),
        );
      }
    }

    return WhuCourseImportPayload(entries: entries, termLabel: termLabel);
  }

  static Map<String, dynamic> encode(
    Iterable<ItemDraft> items, {
    required DateTime weekOneMonday,
    required String name,
    String termLabel = '',
  }) {
    final monday = DateTime.utc(
      weekOneMonday.year,
      weekOneMonday.month,
      weekOneMonday.day - weekOneMonday.weekday + 1,
    );
    final rows = <Map<String, dynamic>>[];
    String clock(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    for (final item in items) {
      final start = item.timelineStartAt;
      final end = item.timelineEndAt;
      if (start == null ||
          end == null ||
          !end.isAfter(start) ||
          start.year != end.year ||
          start.month != end.month ||
          start.day != end.day ||
          item.timelineIsAllDay ||
          item.repeatRule != RepeatRule.none) {
        throw FormatException('“${item.title}”的日期、全天或重复设置无法用教务字段表示');
      }
      final days = DateTime.utc(
        start.year,
        start.month,
        start.day,
      ).difference(monday).inDays;
      if (days < 0 || days >= 60 * 7) {
        throw FormatException('“${item.title}”超出开学日期起的 60 周，请检查第一周');
      }
      final periods = CoursePeriodSchedule.periods
          .where(
            (p) =>
                p.endMinute > start.hour * 60 + start.minute &&
                p.startMinute < end.hour * 60 + end.minute,
          )
          .toList();
      rows.add({
        'kcmc': item.title,
        'xm': item.courseDetails.instructor,
        'cdmc': item.location,
        'bz': item.notes,
        'xqj': '${start.weekday}',
        'zcd': '${days ~/ 7 + 1}周',
        if (periods.isNotEmpty)
          'jcs': '${periods.first.period}-${periods.last.period}',
        'kssj': clock(start),
        'jssj': clock(end),
        if (item.courseDetails.sourceKind == CourseItemSourceKind.whuJw &&
            item.courseDetails.sourceCourseId.isNotEmpty)
          'jxb_id': item.courseDetails.sourceCourseId,
        if (item.courseDetails.courseNature.isNotEmpty)
          'kcxz': item.courseDetails.courseNature,
      });
    }
    if (rows.isEmpty) throw const FormatException('当前课程表为空');
    return {
      'name': name,
      'termLabel': termLabel,
      'weekOneMonday': monday.toIso8601String().split('T').first,
      'kbList': rows,
    };
  }

  static List<_ClassPeriod> _parseClassPeriods(String value) {
    final numbers = <int>{};
    for (final group in value.split(RegExp(r'[,，;；、]'))) {
      final match = RegExp(
        r'^\s*第?\s*(\d+)(?:\s*[-~～—－]\s*(\d+))?\s*节?\s*$',
      ).firstMatch(group);
      if (match == null) return [];
      final from = int.tryParse(match[1]!);
      final to = int.tryParse(match[2] ?? match[1]!);
      if (from == null || to == null || from < 1 || to < from || to > 13) {
        return [];
      }
      numbers.addAll([for (var i = from; i <= to; i++) i]);
    }
    final sections = numbers.toList()..sort();
    final runs = <_ClassPeriod>[];
    for (var i = 0; i < sections.length; i++) {
      final from = sections[i];
      while (i + 1 < sections.length && sections[i + 1] == sections[i] + 1) {
        i++;
      }
      runs.add(_ClassPeriod(classFrom: from, classTo: sections[i]));
    }
    return runs;
  }

  static int? _parsePositiveInt(Object? raw) {
    if (raw == null) {
      return null;
    }
    final text = '$raw';
    final match = RegExp(r'\d+').firstMatch(text);
    final value = int.tryParse(match?.group(0) ?? '');
    if (value == null || value <= 0) {
      return null;
    }
    return value;
  }

  static int? _parseWeekday(Object? rawWeekday, Object? rawWeekdayLabel) {
    final numeric = _parsePositiveInt(rawWeekday);
    if (numeric != null && numeric >= 1 && numeric <= 7) {
      return numeric;
    }
    final text = '${rawWeekdayLabel ?? rawWeekday ?? ''}';
    if (text.isEmpty) {
      return null;
    }
    if (text.contains('一')) return 1;
    if (text.contains('二')) return 2;
    if (text.contains('三')) return 3;
    if (text.contains('四')) return 4;
    if (text.contains('五')) return 5;
    if (text.contains('六')) return 6;
    if (text.contains('日') || text.contains('天') || text.contains('七')) {
      return 7;
    }
    return null;
  }

  static String _pickFirstText(Map<String, dynamic> item, List<String> keys) {
    for (final key in keys) {
      final value = item[key];
      final text = (value == null ? '' : '$value').trim();
      if (text.isNotEmpty) {
        return text;
      }
    }
    return '';
  }

  static List<int> _parseWeekNumbers(String weekText) {
    final result = <int>{};
    for (final segment in weekText.split(RegExp(r'[,，;；、]'))) {
      final parsed = _parseWeekSegment(segment);
      if (parsed.isEmpty) {
        return const [];
      }
      result.addAll(parsed);
    }
    final sorted = result.toList()..sort();
    return sorted;
  }

  static List<int> _parseWeekSegment(String segment) {
    final raw = segment.trim();
    if (raw.isEmpty) {
      return const [];
    }
    final match = RegExp(
      r'^第?\s*(\d+)(?:\s*[-~～—－至]\s*(\d+))?\s*周?\s*(?:[（(]?\s*([单双])\s*周?\s*[）)]?)?\s*周?$',
    ).firstMatch(raw);
    if (match == null) return const [];
    final start = int.tryParse(match[1]!);
    final end = int.tryParse(match[2] ?? match[1]!);
    if (start == null || end == null || start < 1 || end < start || end > 60) {
      return const [];
    }
    final oddOnly = match[3] == '单';
    final evenOnly = match[3] == '双';

    final weeks = <int>[];
    for (var week = start; week <= end; week++) {
      if (oddOnly && week % 2 == 0) {
        continue;
      }
      if (evenOnly && week % 2 == 1) {
        continue;
      }
      weeks.add(week);
    }
    return weeks;
  }

  static _PeriodTime _parsePeriodTime({
    required String startText,
    required String endText,
    required int classFrom,
    required int classTo,
  }) {
    final startFromText = _parseClockMinute(startText);
    final endFromText = _parseClockMinute(endText);
    if (startFromText != null &&
        endFromText != null &&
        endFromText > startFromText) {
      return _PeriodTime(startMinute: startFromText, endMinute: endFromText);
    }
    return _periodTimeFromClassRange(classFrom: classFrom, classTo: classTo);
  }

  static int? _parseClockMinute(String text) {
    final raw = text.trim();
    if (raw.isEmpty) {
      return null;
    }
    final match = RegExp(
      r'^(\d{1,2})[:：](\d{1,2})(?:[:：][0-5]\d)?$',
    ).firstMatch(raw);
    if (match == null) {
      return null;
    }
    final hour = int.tryParse(match.group(1) ?? '');
    final minute = int.tryParse(match.group(2) ?? '');
    if (hour == null || minute == null) {
      return null;
    }
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }
    return hour * 60 + minute;
  }

  static _PeriodTime _periodTimeFromClassRange({
    required int classFrom,
    required int classTo,
  }) {
    final fallbackStart = _periodStartMinute(classFrom);
    final fallbackEnd = _periodEndMinute(classTo);
    if (fallbackEnd > fallbackStart) {
      return _PeriodTime(startMinute: fallbackStart, endMinute: fallbackEnd);
    }
    return _PeriodTime(
      startMinute: fallbackStart,
      endMinute: fallbackStart + 45,
    );
  }

  static int _periodStartMinute(int period) =>
      CoursePeriodSchedule.period(period)?.startMinute ??
      480 + (period - 1) * 50;
  static int _periodEndMinute(int period) =>
      CoursePeriodSchedule.period(period)?.endMinute ??
      _periodStartMinute(period) + 45;

  static ItemColorOption _pickColor(String title) {
    final seed = _stableHash(title);
    return ItemColorOption.values[seed % ItemColorOption.values.length];
  }

  static Map<String, ItemColorOption> _assignCourseColors(
    Iterable<String> titles,
  ) {
    final colors = ItemColorOption.values;
    final result = <String, ItemColorOption>{};
    final useCounts = {for (final color in colors) color: 0};

    for (final title in titles) {
      if (result.containsKey(title)) {
        continue;
      }
      final seed = _stableHash(title);
      final color = result.length < colors.length
          ? _pickUnusedColor(colors: colors, useCounts: useCounts, seed: seed)
          : _pickLeastUsedColor(
              colors: colors,
              useCounts: useCounts,
              seed: seed,
            );
      result[title] = color;
      useCounts[color] = (useCounts[color] ?? 0) + 1;
    }

    return result;
  }

  static ItemColorOption _pickUnusedColor({
    required List<ItemColorOption> colors,
    required Map<ItemColorOption, int> useCounts,
    required int seed,
  }) {
    for (var offset = 0; offset < colors.length; offset++) {
      final candidate = colors[(seed + offset) % colors.length];
      if ((useCounts[candidate] ?? 0) == 0) {
        return candidate;
      }
    }
    return colors[seed % colors.length];
  }

  static ItemColorOption _pickLeastUsedColor({
    required List<ItemColorOption> colors,
    required Map<ItemColorOption, int> useCounts,
    required int seed,
  }) {
    var best = colors[seed % colors.length];
    var bestCount = useCounts[best] ?? 0;
    for (var offset = 1; offset < colors.length; offset++) {
      final candidate = colors[(seed + offset) % colors.length];
      final count = useCounts[candidate] ?? 0;
      if (count < bestCount) {
        best = candidate;
        bestCount = count;
      }
    }
    return best;
  }

  static int _stableHash(String value) {
    var hash = 0x811C9DC5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }
}

class _ParsedWhuCourse {
  const _ParsedWhuCourse({
    required this.title,
    required this.weekday,
    required this.classPeriod,
    required this.weeks,
    required this.courseNo,
    required this.teachingClassName,
    required this.sourceCourseId,
    required this.courseNature,
    required this.instructor,
    required this.location,
    required this.weekMeta,
    required this.notes,
    required this.startText,
    required this.endText,
  });

  final String title;
  final int weekday;
  final _ClassPeriod? classPeriod;
  final List<int> weeks;
  final String courseNo;
  final String teachingClassName;
  final String sourceCourseId;
  final String courseNature;
  final String instructor;
  final String location;
  final String weekMeta;
  final String notes;
  final String startText;
  final String endText;
}

class _ClassPeriod {
  const _ClassPeriod({required this.classFrom, required this.classTo});

  final int classFrom;
  final int classTo;
}

class _PeriodTime {
  const _PeriodTime({required this.startMinute, required this.endMinute});

  final int startMinute;
  final int endMinute;
}
