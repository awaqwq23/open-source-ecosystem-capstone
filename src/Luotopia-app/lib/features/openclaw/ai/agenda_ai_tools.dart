import 'package:luotopia/features/openclaw/ai/ai_tool_registry.dart';
import 'package:luotopia/features/openclaw/domain/ai_tool_models.dart';
import 'package:luotopia/shared/data/repositories/in_memory_agenda_item_repository.dart';
import 'package:luotopia/shared/data/repositories/in_memory_course_timetable_repository.dart';
import 'package:luotopia/shared/domain/entities/agenda_item.dart';
import 'package:luotopia/shared/domain/entities/item_draft.dart';
import 'package:luotopia/shared/domain/value_objects/agenda_item_details.dart';
import 'package:luotopia/shared/enums/item_type.dart';
import 'package:luotopia/shared/value_objects/item_color_option.dart';
import 'package:luotopia/shared/value_objects/reminder_option.dart';
import 'package:luotopia/shared/value_objects/repeat_rule.dart';

List<AiToolDefinition> buildAgendaAiTools() => [
  AiToolDefinition(
    descriptor: const AiToolDescriptor(
      name: 'app_agenda_list',
      title: '我的清单',
      description: '查询 App 本地的清单事项（日程、任务、备忘、课程），可按时间范围、类型与完成状态筛选。只读。',
      module: 'list',
      inputSchema: {
        'type': 'object',
        'properties': {
          'from': {'type': 'string'},
          'to': {'type': 'string'},
          'type': {
            'type': 'string',
            'enum': ['task', 'schedule', 'memo', 'course'],
          },
          'completed': {'type': 'boolean'},
          'limit': {'type': 'integer', 'minimum': 1, 'maximum': 100},
        },
        'additionalProperties': false,
      },
    ),
    handler: (ref, arguments) async {
      final items = _filterAgendaItems(
        ref.read(agendaItemRepositoryProvider),
        arguments,
        defaultLimit: 50,
      );
      return {
        'items': [for (final item in items) _agendaJson(item)],
        'count': items.length,
      };
    },
  ),
  AiToolDefinition(
    descriptor: const AiToolDescriptor(
      name: 'app_agenda_create',
      title: '新建清单事项',
      description:
          '在 App 本地新建日程、任务或备忘。写操作：先不带 confirm 调用取得预览，向用户复述标题与时间并取得明确同意后，再以 confirm=true 调用。',
      module: 'list',
      readOnly: false,
      inputSchema: {
        'type': 'object',
        'properties': {
          'type': {
            'type': 'string',
            'enum': ['schedule', 'task', 'memo'],
          },
          'title': {'type': 'string', 'minLength': 1, 'maxLength': 200},
          'notes': {'type': 'string', 'maxLength': 2000},
          'location': {'type': 'string', 'maxLength': 200},
          'start': {'type': 'string'},
          'end': {'type': 'string'},
          'deadline': {'type': 'string'},
          'confirm': {'type': 'boolean'},
        },
        'required': ['type', 'title'],
        'additionalProperties': false,
      },
    ),
    handler: (ref, arguments) async {
      final typeName = '${arguments['type'] ?? ''}'.trim();
      final type = switch (typeName) {
        'schedule' => ItemType.schedule,
        'task' => ItemType.task,
        'memo' => ItemType.memo,
        _ => throw const AiToolException(
          'invalid_argument',
          'type 必须是 schedule、task 或 memo。',
        ),
      };
      final title = '${arguments['title'] ?? ''}'.trim();
      if (title.isEmpty || title.length > 200) {
        throw const AiToolException('invalid_argument', '标题需为 1–200 字。');
      }
      final notes = _optionalText(arguments['notes'], 2000);
      final location = _optionalText(arguments['location'], 200);
      final start = _parseTime(arguments['start'], 'start');
      final end = _parseTime(arguments['end'], 'end');
      final deadline = _parseTime(arguments['deadline'], 'deadline');
      final AgendaItemDetails details;
      switch (type) {
        case ItemType.schedule:
          if (start == null || end == null || !end.isAfter(start)) {
            throw const AiToolException(
              'invalid_argument',
              '日程需要 start、end，且结束时间必须晚于开始时间。',
            );
          }
          details = ScheduleItemDetails(
            startAt: start,
            endAt: end,
            isAllDay: false,
          );
        case ItemType.task:
          if (deadline == null) {
            throw const AiToolException('invalid_argument', '任务需要 deadline。');
          }
          details = TaskItemDetails(deadlineAt: deadline);
        case ItemType.memo:
          details = const MemoItemDetails();
        case ItemType.course:
          throw const AiToolException('invalid_argument', '不支持通过此工具创建课程。');
      }
      final preview = {
        'type': type.name,
        'title': title,
        'notes': notes,
        'location': location,
        if (start != null) 'start': start.toIso8601String(),
        if (end != null) 'end': end.toIso8601String(),
        if (deadline != null) 'deadline': deadline.toIso8601String(),
      };
      if (arguments['confirm'] != true) {
        return {
          'requires_confirmation': true,
          'draft': preview,
          'message': '请向用户复述事项并取得明确同意后，再以 confirm=true 调用。',
        };
      }
      final item = await ref
          .read(agendaItemRepositoryProvider.notifier)
          .createItem(
            ItemDraft(
              type: type,
              title: title,
              notes: notes,
              location: location,
              color: ItemColorOption.sky,
              reminder: ReminderOption.none,
              repeatRule: RepeatRule.none,
              details: details,
              sourceKind: AgendaItemSourceKind.aiGenerated,
              sourceRef: 'xiaoluo',
            ),
          );
      return {'ok': true, 'item': _agendaJson(item)};
    },
  ),
  AiToolDefinition(
    descriptor: const AiToolDescriptor(
      name: 'app_timetable_list',
      title: '我的课表列表',
      description: '列出 App 本地保存的课表（名称、来源、学期、是否选中）。只读。',
      module: 'timetable',
      inputSchema: {
        'type': 'object',
        'properties': <String, dynamic>{},
        'additionalProperties': false,
      },
    ),
    handler: (ref, _) async {
      final store = ref.read(courseTimetableRepositoryProvider);
      return {
        'items': [
          for (final timetable in store.timetables)
            {
              'id': timetable.id,
              'name': timetable.name,
              'source': timetable.source.name,
              'term_label': timetable.termLabel,
              'selected': store.isSelected(timetable.id),
              'created_at': timetable.createdAt.toIso8601String(),
            },
        ],
        'count': store.timetables.length,
      };
    },
  ),
  AiToolDefinition(
    descriptor: const AiToolDescriptor(
      name: 'app_timetable_courses',
      title: '我的课表课程',
      description: '查询 App 本地某个课表或时间范围内的课程安排（时间、地点、教师、周次）。只读。',
      module: 'timetable',
      inputSchema: {
        'type': 'object',
        'properties': {
          'timetable_id': {'type': 'string'},
          'from': {'type': 'string'},
          'to': {'type': 'string'},
          'limit': {'type': 'integer', 'minimum': 1, 'maximum': 300},
        },
        'additionalProperties': false,
      },
    ),
    handler: (ref, arguments) async {
      final timetableId = '${arguments['timetable_id'] ?? ''}'.trim();
      final from = _parseTime(arguments['from'], 'from');
      final to = _parseTime(arguments['to'], 'to');
      final limit = _limit(arguments['limit'], 100, 300);
      var items = ref
          .read(agendaItemRepositoryProvider)
          .where((item) => item.type == ItemType.course);
      if (timetableId.isNotEmpty) {
        items = items.where(
          (item) => item.courseDetails.timetableId == timetableId,
        );
      }
      final filtered = <AgendaItem>[];
      for (final item in items) {
        if (_inRange(item, from, to)) {
          filtered.add(item);
          if (filtered.length >= limit) {
            break;
          }
        }
      }
      return {
        'timetable_id': timetableId,
        'items': [for (final item in filtered) _agendaJson(item)],
        'count': filtered.length,
      };
    },
  ),
];

List<AgendaItem> _filterAgendaItems(
  List<AgendaItem> items,
  Map<String, dynamic> arguments, {
  required int defaultLimit,
}) {
  final from = _parseTime(arguments['from'], 'from');
  final to = _parseTime(arguments['to'], 'to');
  final typeName = '${arguments['type'] ?? ''}'.trim();
  ItemType? type;
  if (typeName.isNotEmpty) {
    final matches = ItemType.values.where((value) => value.name == typeName);
    if (matches.isEmpty) {
      throw const AiToolException(
        'invalid_argument',
        'type 必须是 task、schedule、memo 或 course。',
      );
    }
    type = matches.first;
  }
  final completed = arguments['completed'];
  final limit = _limit(arguments['limit'], defaultLimit, 100);
  final result = <AgendaItem>[];
  for (final item in items) {
    if (type != null && item.type != type) {
      continue;
    }
    if (completed is bool && item.isCompleted != completed) {
      continue;
    }
    if (!_inRange(item, from, to)) {
      continue;
    }
    result.add(item);
    if (result.length >= limit) {
      break;
    }
  }
  return result;
}

bool _inRange(AgendaItem item, DateTime? from, DateTime? to) {
  if (from == null && to == null) {
    return true;
  }
  final start = item.timelineStartAt;
  final end = item.timelineEndAt;
  if (start != null && end != null) {
    return (from == null || end.isAfter(from)) &&
        (to == null || start.isBefore(to));
  }
  final deadline = item.deadlineAt;
  if (deadline != null) {
    return (from == null || !deadline.isBefore(from)) &&
        (to == null || !deadline.isAfter(to));
  }
  final updated = item.updatedAt;
  return (from == null || !updated.isBefore(from)) &&
      (to == null || !updated.isAfter(to));
}

Map<String, dynamic> _agendaJson(AgendaItem item) => {
  'id': item.id,
  'type': item.type.name,
  'title': item.title,
  'notes': item.notes,
  'location': item.location,
  'is_completed': item.isCompleted,
  'start_at': item.timelineStartAt?.toIso8601String(),
  'end_at': item.timelineEndAt?.toIso8601String(),
  'deadline_at': item.deadlineAt?.toIso8601String(),
  'timetable_id': item.courseDetails.timetableId,
  'instructor': item.courseDetails.instructor,
  'course_nature': item.courseDetails.courseNature,
  'week_meta': item.courseDetails.weekMeta,
  'source_kind': item.sourceKind.name,
  'updated_at': item.updatedAt.toIso8601String(),
};

DateTime? _parseTime(Object? value, String field) {
  if (value == null) {
    return null;
  }
  if (value is! String || value.trim().isEmpty) {
    throw AiToolException('invalid_argument', '$field 必须是时间字符串。');
  }
  final parsed = DateTime.tryParse(value.trim());
  if (parsed == null) {
    throw AiToolException('invalid_argument', '$field 时间格式不正确。');
  }
  return parsed;
}

String _optionalText(Object? value, int maxLength) {
  if (value == null) {
    return '';
  }
  if (value is! String) {
    throw const AiToolException('invalid_argument', '文本参数类型不正确。');
  }
  final text = value.trim();
  if (text.length > maxLength) {
    throw AiToolException('invalid_argument', '文本超过 $maxLength 字。');
  }
  return text;
}

int _limit(Object? value, int fallback, int max) {
  if (value == null) {
    return fallback;
  }
  if (value is! int || value < 1 || value > max) {
    throw AiToolException('invalid_argument', 'limit 必须是 1–$max 的整数。');
  }
  return value;
}
