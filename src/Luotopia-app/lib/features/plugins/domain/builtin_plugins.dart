import 'plugin_manifest.dart';

class BuiltinPlugin {
  const BuiltinPlugin(this.id, this.name, this.source, this.contributions);
  final String id, name;
  final PluginSource source;
  final List<PluginContribution> contributions;
}

final builtinPlugins = <BuiltinPlugin>[
  BuiltinPlugin('luotopia.campus-info', '校园天气与通知', PluginSource.system, [
    const PluginContribution(
      pluginId: 'luotopia.campus-info',
      id: 'card',
      slot: ContributionSlot.campusCard,
      title: '校园天气与通知',
      icon: 'cloud',
      size: 'wide',
    ),
  ]),
  for (final card in [
    ('timetable', '课程表', '/campus/timetable'),
    ('seat-reservation', '自习预约', '/campus/seat-reservation'),
    ('library', '图书借阅', ''),
    ('sports-reservation', '运动场馆', '/campus/sports-reservation'),
    ('luojia-ecard', '珞珈E卡', '/campus/luojia-ecard'),
    ('ecard-payment-code', 'E卡付款码', '/campus/ecard-payment-code'),
    ('score', '成绩', '/campus/score'),
    ('empty-classroom', '空闲教室', '/campus/empty-classroom'),
    ('audit-course', '蹭课', ''),
    ('all-school-timetable', '全校课表', '/campus/all-school-timetable'),
    ('grading', '课程给分', ''),
    ('course-review', '课程评价', '/campus/course-review'),
    ('study-materials', '学习资料共享', '/campus/study-materials'),
    ('info-source', '信息源', '/info'),
  ])
    BuiltinPlugin('luotopia.${card.$1}', card.$2, PluginSource.system, [
      PluginContribution(
        pluginId: 'luotopia.${card.$1}',
        id: 'card',
        slot: ContributionSlot.campusCard,
        title: card.$2,
        icon: 'school',
        nativeRoute: card.$3.isEmpty ? null : card.$3,
      ),
    ]),
];
