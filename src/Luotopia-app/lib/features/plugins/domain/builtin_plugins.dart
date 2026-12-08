import 'plugin_manifest.dart';

class BuiltinPlugin {
  const BuiltinPlugin(
    this.id,
    this.name,
    this.source,
    this.contributions, {
    this.description = '',
    this.version = '内置',
    this.icon = 'code',
    this.color = 'sky',
  });
  final String id, name;
  final PluginSource source;
  final List<PluginContribution> contributions;
  final String description, version, icon, color;
}

final builtinPlugins = <BuiltinPlugin>[
  BuiltinPlugin(
    'luotopia.campus-info',
    '校园天气与通知',
    PluginSource.system,
    [
      const PluginContribution(
        pluginId: 'luotopia.campus-info',
        id: 'card',
        slot: ContributionSlot.campusCard,
        title: '校园天气与通知',
        icon: 'cloud',
        size: 'wide',
      ),
    ],
    description: '校园天气、通知与常用快捷入口',
    icon: 'cloud',
    color: 'sky',
  ),
  for (final card in [
    ('timetable', '课程表', '/campus/timetable', '周课表、午休行、批量排课与教务导入导出', 'calendar', 'sky'),
    ('seat-reservation', '自习预约', '/campus/seat-reservation', '图书馆自习座位预约', 'timer', 'blue'),
    ('library', '图书借阅', '', '借阅台账与到期提醒', 'book', 'amber'),
    ('sports-reservation', '运动场馆', '/campus/sports-reservation', '场馆预约、订单与规则', 'star', 'green'),
    ('luojia-ecard', '珞珈E卡', '/campus/luojia-ecard', '校园卡余额、流水与付款码', 'star', 'pink'),
    ('ecard-payment-code', 'E卡付款码', '/campus/ecard-payment-code', '出示校园卡付款码', 'code', 'slate'),
    ('score', '成绩', '/campus/score', '成绩查询与统计', 'chart', 'green'),
    ('empty-classroom', '空闲教室', '/campus/empty-classroom', '按时间查找空闲教室', 'timer', 'blue'),
    ('audit-course', '蹭课', '', '按时间查找可蹭课程', 'book', 'purple'),
    ('all-school-timetable', '全校课表', '/campus/all-school-timetable', '全校课程检索与详情', 'list', 'sky'),
    ('grading', '课程给分', '', '课程成绩分布与给分统计', 'chart', 'amber'),
    ('course-review', '课程评价', '/campus/course-review', '课程评价与点评', 'forum', 'pink'),
    ('study-materials', '学习资料共享', '/campus/study-materials', '课程资料浏览与下载', 'cloud', 'purple'),
    ('info-source', '信息', '/info', '聚合信息时间线与来源管理', 'info', 'slate'),
  ])
    BuiltinPlugin(
      'luotopia.${card.$1}',
      card.$2,
      PluginSource.system,
      [
        PluginContribution(
          pluginId: 'luotopia.${card.$1}',
          id: 'card',
          slot: ContributionSlot.campusCard,
          title: card.$2,
          icon: card.$5,
          color: card.$6,
          nativeRoute: card.$3.isEmpty ? null : card.$3,
        ),
      ],
      description: card.$4,
      icon: card.$5,
      color: card.$6,
    ),
];
