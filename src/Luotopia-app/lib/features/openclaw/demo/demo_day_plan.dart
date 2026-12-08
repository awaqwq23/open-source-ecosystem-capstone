/// “帮我规划今日日程”的本地演示剧本。
///
/// 命中触发词后由聊天控制器按顺序播放，不经过模型与网关；
/// 仅用于演示“思考 + 工具调用 + 流式文字”在前端的呈现。
library;

sealed class DemoDayPlanStep {
  const DemoDayPlanStep();
}

class DemoThinkingStep extends DemoDayPlanStep {
  const DemoThinkingStep(this.text);

  final String text;
}

class DemoToolStep extends DemoDayPlanStep {
  const DemoToolStep({required this.name, required this.args, required this.result});

  final String name;
  final String args;
  final String result;
}

class DemoAssistantStep extends DemoDayPlanStep {
  const DemoAssistantStep(this.text);

  final String text;
}

bool matchesDayPlanDemo(String text) {
  final value = text.trim();
  return value == '帮我规划今日日程' ||
      value == '规划今日日程' ||
      value == '安排我的一天' ||
      value.contains('规划今日日程');
}

const demoDayPlanSteps = <DemoDayPlanStep>[
  DemoThinkingStep('先整理一份早报：看看昨天校园里有哪些消息。'),
  DemoToolStep(
    name: 'luotopia_info_list_articles',
    args: '{"platform":"wechat_mp","q":"讲座 活动","limit":5}',
    result: '武汉大学公众号 3 条：\n1. 杰出校友刘金成返校，与师生共话新能源产业前沿\n2. 讲座预热｜宇宙中的灯塔\n3. 活动通知｜2027 年广东定向选调政策',
  ),
  DemoAssistantStep('**每日早报**\n昨天校园里有 3 条值得关注的消息：校友返校交流、一场天文讲座预热，以及 2027 年广东定向选调政策通知。'),
  DemoThinkingStep('检索记忆：用户昨天提到过，今天上午要去验收开源生态大作业。'),
  DemoToolStep(
    name: 'memory_search',
    args: '{"query":"开源生态 验收"}',
    result: '2026-12-07 · 用户提到：明天上午去信部 1-321 参加开源生态大作业验收。',
  ),
  DemoToolStep(
    name: 'app_agenda_create',
    args: '{"type":"schedule","title":"开源生态大作业验收","start":"2026-12-09T08:50:00+08:00","end":"2026-12-09T12:00:00+08:00","location":"信部1-321"}',
    result: '已加入日程：开源生态大作业验收\n08:50–12:00 · 信部1-321',
  ),
  DemoThinkingStep('上午在信部，中午就在信部附近吃；先看看有哪些餐厅。'),
  DemoToolStep(
    name: 'app_plugin_org_openwhu_meal_picker_pick',
    args: '{"campus":"信息学部","meal":"午餐"}',
    result: '重庆红牛餐厅\n信息学部 · 广八路113 · 10:00–23:00',
  ),
  DemoToolStep(
    name: 'app_agenda_create',
    args: '{"type":"schedule","title":"午餐：重庆红牛餐厅","start":"2026-12-09T12:10:00+08:00","end":"2026-12-09T13:00:00+08:00","location":"信息学部 广八路113"}',
    result: '已加入日程：午餐\n12:10–13:00 · 广八路113',
  ),
  DemoThinkingStep('下午用户没有明确安排，给他几个可选活动：运动、自习、旁听。'),
  DemoToolStep(
    name: 'luotopia_sports_availability',
    args: '{"date":"2026-12-09"}',
    result: '羽毛球｜信部体育馆｜18:00–19:00 有空场',
  ),
  DemoToolStep(
    name: 'luotopia_app_open',
    args: '{"target":"seat_reservation"}',
    result: '[打开自习座位预约](luotopia://campus/seat-reservation)',
  ),
  DemoToolStep(
    name: 'luotopia_classroom_search',
    args: '{"campus":"信息学部","week":14,"weekday":3}',
    result: '空闲教室：1-321、1-305、1-208（下午 14:00 后）',
  ),
  DemoToolStep(
    name: 'app_plugin_luotopia_audit_course_search_courses',
    args: '{"query":"软件工程","day":"3"}',
    result: '软件工程｜周三 3–5 节｜计算机学院｜可旁听',
  ),
  DemoAssistantStep(
    '**今天这样安排**\n\n'
    '**上午**\n'
    '- 08:50–12:00 开源生态大作业验收（信部1-321）\n\n'
    '**中午**\n'
    '- 重庆红牛餐厅（信息学部·广八路113），已加入 12:10–13:00 午餐日程\n\n'
    '**下午可选**\n'
    '- 自习：信息学部 1-321、1-305、1-208\n'
    '- 旁听：软件工程，周三 3–5 节\n'
    '- 运动：羽毛球 18:00–19:00 有空场\n'
    '- [打开自习座位预约](luotopia://campus/seat-reservation)',
  ),
];
