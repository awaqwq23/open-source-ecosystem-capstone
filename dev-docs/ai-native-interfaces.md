# 模块与插件的 AI 原生接口

> 日期：2026-12-08
> 分支：`feat/ai-native-interface`（基于 `dev/chy`）
> 关联：`openclaw-b-line-implementation.md`、`dual-execution-implementation.md`

本文记录“应用里的每个模块或插件都注册一个 AI 原生接口给小珞使用”的落地方案、协议与部署步骤。

## 0. 结论与边界

- **原生模块**：数据已在服务端的（成绩、空闲教室、全校课表、课程评价、场馆、天气、通知、信息源、学习资料）直接注册为服务端工具；清单与课表读取 agenda-sync 物化表。
- **App 本地模块与第三方插件**：通过 App ↔ Server 工具桥执行。插件在 manifest 中声明 `aiTools`，由 App 无头 QuickJS 执行；服务端只做目录与调用转发。
- **写操作**：工具描述带 `readOnly`。插件写工具默认不注册到目录，必须在插件详情页打开“允许小珞.bot 调用写工具”；原生写工具使用 `confirm=true` 二次确认。
- 不改变线 A 的插件 UI、校园页面与本地存储；不把 CAS 凭据下发给模型。

## 1. 分层

```text
模型
  ├─ 服务端模块工具（Gateway 插件固定注册）
  │    weather / notifications / agenda / timetable / info / study_materials
  │    scores / classroom / school_timetable / course_review / sports / app_open
  └─ App 工具（Gateway 插件通用入口）
       luotopia_app_tools  -> 目录
       luotopia_app_call   -> Server 内部面 -> App SSE -> 本地执行 -> 结果回传
```

### 1.1 服务端工具

沿用 `src/Luotopia-server/internal/modules/openclaw/app/tools.go` 的注册表；新增：

| 工具 | 数据来源 | 说明 |
| --- | --- | --- |
| `agenda_list_items` | `sync_agenda_items` 等 | 清单/日程/任务/备忘/课程，按时间、类型、完成状态筛选 |
| `timetable_list` | `sync_course_timetables` | 课表列表与选中状态 |
| `timetable_courses` | `sync_agenda_items` + `sync_course_item_details` | 课表课程；支持时间范围与课表 ID |
| `info_list_feeds` | info 模块 | 信息源列表 |
| `info_list_articles` | info 模块 | 按信息源/平台列出文章，支持搜索与游标 |
| `info_get_article` | info 模块 | 文章正文 |
| `study_materials_overview` | study-materials 模块 | 资料库概览 |
| `study_materials_courses` | 同上 | 课程检索/分页 |
| `study_materials_entries` | 同上 | 课程目录 |
| `study_materials_entry` | 同上 | 条目元数据（不下载文件） |
| `study_materials_search` | 同上 | 全局搜索 |

清单/课表工具优先读服务端同步数据；账号未开通同步时自动委托给 App 本地工具（`app_agenda_list`、`app_timetable_list`、`app_timetable_courses`），此时需要 App 在线。App 本地还提供 `app_agenda_create` 新建日程/任务/备忘（写工具，`confirm=true` 二次确认）。

### 1.2 App 工具桥

用户面（JWT）：

- `PUT /api/v1/openclaw/app-tools/catalog`：整份覆盖当前用户的 App 工具目录。
- `GET /api/v1/openclaw/app-tools/catalog`：调试/核对。
- `GET /api/v1/openclaw/app-tools/stream`（SSE）：服务端下发 `tool_call` / `tool_cancel` / `ping` / `ready`。
- `POST /api/v1/openclaw/app-tools/results`：App 回传 `{request_id,is_error,content,message}`。

内部面（service token）：

- `GET /internal/openclaw/app-tools/catalog?user_id=`：Gateway 读取目录。
- `POST /internal/openclaw/app-tools/call`：`{user_id,tool,arguments}`，等待 App 结果。

工具描述：

```json
{
  "name": "app_plugin_org_example_study_time_summarize",
  "title": "汇总学习时长",
  "description": "把逗号分隔的分钟数汇总为总分钟、目标与差值。只读。",
  "module": "plugin:org.example.study-time",
  "source": "plugin",
  "plugin_id": "org.example.study-time",
  "read_only": true,
  "input_schema": {"type": "object", "properties": {}, "additionalProperties": false},
  "timeout_ms": 15000
}
```

约束：

- 目录最多 64 个工具，名称 `^[a-z][a-z0-9_]{0,63}$`，`input_schema` ≤ 16 KiB。
- 参数 ≤ 64 KiB，结果 ≤ 256 KiB，超时 1–60 s（默认 30 s）。
- 服务端每次调用写 `openclaw_tool_calls` 审计（工具名 `app:<name>`、状态、错误码、耗时、来源）。
- **只读工具广播给该用户所有在线端**，任一结果先到即返回；**写工具只投递给最近连接的一个端**，避免多设备重复执行副作用。
- App 未连接返回 `app_offline`；超时返回 `app_timeout`；App 执行失败返回 `app_error`。

## 2. 插件 SDK v3

manifest 新增可选 `aiTools`，`apiVersion` 必须为 3：

```json
{
  "apiVersion": 3,
  "aiTools": [
    {
      "id": "summarize",
      "title": "汇总学习时长",
      "description": "把逗号分隔的分钟数汇总为总分钟、目标与差值。只读。",
      "input": {
        "type": "object",
        "properties": {"minutes": {"type": "string", "maxLength": 500}},
        "required": ["minutes"],
        "additionalProperties": false
      },
      "readOnly": true,
      "timeoutMs": 10000
    }
  ]
}
```

`main.js` 增加 `aiTool`：

```js
globalThis.luotopiaPlugin = {
  apiVersion: 3,
  render(request, context) { /* 原有界面 */ },
  onAction(request, context) { /* 原有交互 */ },
  aiTool(request, context) {
    if (request.name !== "summarize") throw new Error("INVALID_INPUT");
    // request.arguments 已按 schema 校验；返回 JSON 值作为工具结果
    return { ok: true };
  }
};
```

规则：

- `aiTools` 最多 16 个；`id` 匹配 `^[a-z][a-z0-9_-]{0,47}$`；`title` ≤64，`description` ≤500，`input` ≤16 KiB 且为对象 schema。
- 每个 `aiTool` 调用使用无头 QuickJS 引擎（每插件一个，串行执行）；不调用 `render/onAction`。
- 权限沿用 manifest：`storage.self`、`network.https`、`schoolTimetable.read`、`location.read`。
- 只读工具：`host.storage` 只能读，`http.request` 只允许 GET；写工具需要用户在插件详情页打开“允许小珞.bot 调用写工具”后才会出现在目录中。
- 插件停用/更新时运行时会自动销毁；`aiTool` 抛错映射为 `plugin_error`。

已接入 AI 工具的内置插件：`luotopia.audit-course`（蹭课检索）、`luotopia.grading`（个人成绩样本统计）、`luotopia.library`（借阅台账）；示例 `org.example.study-time` 演示 AI 工具写法。

## 3. App 执行链路

1. App 登录 Luotopia 且已授权小珞.bot 后，`OpenClawAppToolBridge` 建立 `/app-tools/stream` SSE，并 PUT 当前目录。
2. 插件安装/启停/更新、`aiWrites` 开关变化会触发 registry 重建（`aiToolRegistryProvider`）并重新上报目录。
3. 收到 `tool_call` 后：查找 registry → 校验 schema → 执行原生处理器或插件无头引擎 → 回传结果。
4. `tool_cancel` 或超时后到达的结果会被忽略。

原生 App 工具（当前）：

| 工具 | 说明 |
| --- | --- |
| `app_agenda_list` | 本地清单/日程/任务/备忘/课程，按时间、类型、完成状态筛选 |
| `app_agenda_create` | 本地新建日程/任务/备忘；写工具，需先不带 `confirm` 预览、再 `confirm=true` |
| `app_timetable_list` | 本地课表列表与选中状态 |
| `app_timetable_courses` | 本地课表课程，支持课表 ID 与时间范围 |
| `app_plugins_list` | 列出已安装插件、启停状态、入口与 AI 工具 |
| `app_plugins_set_enabled` | 启停插件；写工具，需先不带 `confirm` 预览、再 `confirm=true` |

## 4. 安全与审计

- App ↔ Server：Luotopia JWT；SSE 连接额外要求当前 WHU 托管会话仍有效。
- Gateway ↔ Server：`X-Service-Token`。
- 目录与调用均按 `user_id` 隔离；调用前校验工具确实在该用户目录中。
- 插件写工具默认关闭，需逐插件用户授权；服务端不信任 App 返回的内容，大小/JSON 均校验。
- 结果进入模型上下文前不超过 256 KiB；审计不记录参数正文与凭据。

## 5. 部署步骤

1. 执行迁移 `internal/database/migrations/openclaw/0002_app_tools.sql`（新增 `openclaw_app_tools`）。
2. 交叉编译并替换 `luotopia-server` / `luotopia-migrate`；重启服务端。
3. 重新编译 `src/openclaw-plugin` 并同步到网关安装目录，重启 OpenClaw Gateway。
4. 网关配置 `tools.alsoAllow` 追加：

   ```text
   luotopia_app_tools
   luotopia_app_call
   luotopia_agenda_list_items
   luotopia_timetable_list
   luotopia_timetable_courses
   luotopia_info_list_feeds
   luotopia_info_list_articles
   luotopia_info_get_article
   luotopia_study_materials_overview
   luotopia_study_materials_courses
   luotopia_study_materials_entries
   luotopia_study_materials_entry
   luotopia_study_materials_search
   ```

   App 工具（`luotopia_app_tools` / `luotopia_app_call`）还要求 `channels.luotopia.serviceToken` 已配置。
5. 构建并安装 App；登录 Luotopia + 武大并授权后，App 会建立工具通道并上报目录。
6. 验证：`luotopia_app_tools` 返回目录；调用一个只读插件工具；在插件详情页打开写工具后再调用一个写工具。

## 6. 已知限制

- 插件 AI 工具需要 App 在线（SSE 心跳 15 s）；App 被系统杀死时返回 `app_offline`。
- 清单/课表工具依赖跨端同步；未开通同步的账号只能使用其他模块工具。
- 当前没有独立的审批卡片；写操作依赖工具描述与 `confirm` 约定，以及插件写开关。
- 第三方插件需要作者升级到 `apiVersion: 3` 并声明 `aiTools`，才会出现在目录中。
