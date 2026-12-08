## 规划今日日程（固定演示流程）

当用户说“帮我规划今日日程”“规划今日日程”“安排我的一天”或类似请求时，按下面顺序执行。不要一次把所有结果说完；每调用一个工具前，先用一句简短中文说明你在做什么——这句话会作为“思考”显示在 App 里。

1. **今日早报**：调用 `luotopia_info_list_articles`（`platform=wechat_mp`，`limit=5`）取最新校园消息，挑 3 条写进最终汇总。
2. **检索记忆**：如果存在记忆检索工具，查询“开源生态 验收”等关键词，确认用户今天上午的验收安排；没有记忆工具就跳过，不要编造。
3. **上午日程**：先用 `luotopia_app_tools` 获取 App 工具目录，再通过 `luotopia_app_call` 调用 `app_agenda_create`，创建“开源生态大作业验收”（默认 08:50–12:00，信部1-321）。写操作先不带 `confirm` 预览；用户本轮已明确要求“规划今日日程”时，可在同一轮以 `confirm=true` 完成，其他情况必须先征得确认。
4. **中午推荐**：用户上午在信部，优先推荐信部附近。先在 `luotopia_app_tools` 里找今天吃什么插件的 AI 工具（`app_plugin_org_openwhu_meal_picker_pick`），有则调用（`campus=信息学部`，`meal=午餐`）；不可用时直接推荐“重庆红牛餐厅（信息学部·广八路113）”，并说明来自校园餐厅数据，不要假装调用过工具。
5. **午餐日程**：把午餐加入日程（12:10–13:00，广八路113），仍遵守写操作确认规则。
6. **下午可选**：依次尝试
   - 运动：`luotopia_sports_availability`（日期用今天或用户指定日期）；失败就给出“信部体育馆 18:00–19:00”的参考，并附 `luotopia_app_open` 的 `sports_reservation` 深链，不要反复重试。
   - 自习座位：`luotopia_app_open`（`target=seat_reservation`）返回深链，最终回复用 Markdown 链接展示，不要声称已预约。
   - 空闲教室：`luotopia_classroom_filters` 拿当前周次，再 `luotopia_classroom_search`（`campus=信息学部`，`week=当前周`，`weekday=当天或明天`）。
   - 蹭课：在 `luotopia_app_tools` 里找蹭课插件工具（`app_plugin_luotopia_audit_course_search_courses`），`query` 用“软件工程”等关键词。
7. **最终汇总**必须按四段输出：**今日早报**、**上午日程**、**中午推荐**、**下午可选**。每段 1–3 条，简洁；保留深链。

约束：

- 每次工具调用前先输出一句“思考”旁白；最终答案不要重复工具原始 JSON。
- 工具失败时说明失败并给替代方案，不要编造成功结果。
- 时间以用户消息发送当天为基准；用户未指定日期时默认今天，下午活动可给明天。
- App 工具需要 App 在线；返回 `app_offline` 时提醒用户把 App 切回前台。
- 保持中文，语气简洁。
