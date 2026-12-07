# 线 B 实施契约与落地记录

> 状态：随代码实施
> 日期：2026-12-08
> 基线：`feat/openclaw`（自 `dev/chy` 拉出）
> 关联：`dual-execution-implementation.md`（总体方案）、`openclaw-delegation-implementation.md`（协议参考）
> 模块/插件 AI 原生接口扩展见 `ai-native-interfaces.md`（2026-12-08）。

本文是线 B 的编码契约：接口、协议帧、鉴权、工具清单，以及实施过程中相对设计文档的偏差与理由。代码是最终依据。

> 2026-12-08 调整（推翻原授权设计）：取消「设置 → 小珞.bot」授权页与独立开关；
> 小珞默认与 App 共用同一份 WHU 会话——App 启动/武大登录时自动上报，武大或 Luotopia 登出时自动撤销，
> 服务端不再按 30 分钟过期（`LUOTOPIA_OPENCLAW_SESSION_TTL=0` 表示不设上限，随 App 的会话一起失效）。

---

## 0. 实施范围与关键决策

已实施：

- 服务端 token vault（AES-GCM 加密、单值覆盖；默认不设有效期，随 App 的 WHU 会话撤销）、会话上报/撤销/查询接口；
- 服务端会话与消息存储（`openclaw_conversations/messages`）、SSE 推流；
- 服务端 channel 面（channel token 鉴权）：Gateway 插件订阅用户消息、回传回复与工具事件；
- 服务端内部面（service token 鉴权）：薄转发工具调用、兜底工具取会话；
- 服务端校园工具（20 个只读）：天气、通知、全校课表（学期/检索/班级详情）、课程评价（概览/正文）、教务课表（摘要/导入预览）、成绩（列表/GPA 汇总）、空闲教室（查询/筛选器）、运动场馆（项目/场馆/可约时段/订单/规则/公告/预约限制）；
- 受控写工具（`allowWrites` 双开关 + `confirm=true` 二次确认）：场馆取消订单、申请退款、删除订单记录；
- `app_open` 深链工具：返回珞珈E卡、E卡付款码、自习座位预约、运动场馆预约的 `luotopia://` 深链，由 App 聊天页拦截并在应用内打开页面；付款码、选座、下单支付仍由用户在 App WebView 内完成；
- App：`features/openclaw/`（API 客户端、会话上报、授权控制器）、设置页授权分组、OpenClaw 聊天页与会话页、路由；
- Gateway 插件：`src/openclaw-plugin/`，真实 SDK 契约（`defineChannelPluginEntry` + `createChatChannelPlugin` + `api.registerTool`），channel 收发 + 工具薄转发 + `whu_http` 兜底（默认不注册）。

未实施（设计文档中标注为可延后/可选，留待后续）：

- N6 写操作与审批、N7 账户统一 UI；
- MCP `/mcp` 暴露面（采用文档中的等价选项：内部 API + Gateway 薄转发）；
- `whu_browser`、`luotopia_api` 兜底工具；
- 场馆在线下单与支付、珞珈 E 卡付款码、自习选座：均为 App WebView 会话（gym 结算 SPA / 智慧珞珈 showApp / libseat SSO+bridge），
  不提供自动化执行，仅通过 `app_open` 深链由用户手动完成；
- per-requester OAuth / 多租户。

对设计文档的修正（依据本机 OpenClaw `2026.11.10` 实测）：

- channel 插件入口使用真实的 `defineChannelPluginEntry`（`openclaw/plugin-sdk/channel-core`）+ `api.registerChannel`；
  `api.dispatchInbound` / `api.onOutbound` 不存在，文档骨架已废弃；
- `workspaceAccess` 合法值只有 `boolean | "execute"`，不再使用 `"read"`；
- 插件 manifest 采用真实结构：顶层 `channels` + `channelConfigs`（对照内置 `a2a` 插件），
  而不是 `contracts.channels`；
- toolFilter 示例与工具名对齐（`weather_*`、`notifications_*`、`course_review_*`、`school_timetable_*`、`timetable_*`、`scores_*`、`classroom_*`）。

安全偏差（有意为之，已评估）：

- App 上报 WHU 会话走 HTTPS 明文 body + 服务端 AES-GCM 落盘；未实现 App 端公钥加密
  （设计文档 N0 待定项）。理由：避免在 App 引入密钥分发与 `cryptography` 依赖，
  TLS 已保护传输，落盘加密保护服务端数据库；
- 文档称 WHU 会话"本地加密存储"，实际为 SharedPreferences 明文 JSON（`WhuAuthStorage`）。
  本实施不改变线 A 存储方式，但授权文案必须按"CASTGC（TGT）级凭据"披露风险：
  TGT 可在武大 CAS 信任域内换取任意服务票据，scopes 白名单只限制工具发出的请求，不限制
  TGT 本身的权力。
- 保留旧 AI（OpenAI 兼容 + `<data>` 协议）与 `/ai` 入口不动；OpenClaw 聊天页作为独立入口
  `/openclaw`。理由：Gateway 未部署时线 A 必须保持可运行、可回退。

## 1. 鉴权与路由

| 面 | 前缀 | 鉴权 |
| --- | --- | --- |
| 用户面 | `/api/v1/openclaw/*` | Luotopia JWT（现有 `AuthMiddleware`，`user_id` 来自 `sub`） |
| Channel 面 | `/api/v1/openclaw/channel/*` | `Authorization: Bearer <LUOTOPIA_OPENCLAW_CHANNEL_TOKEN>` |
| 内部面 | `/internal/openclaw/*` | `X-Service-Token: <LUOTOPIA_OPENCLAW_SERVICE_TOKEN>` |

服务端环境变量：

| 变量 | 含义 | 缺省行为 |
| --- | --- | --- |
| `LUOTOPIA_OPENCLAW_VAULT_KEY` | AES-256-GCM 密钥（base64 标准编码，32 字节） | 未设置则整个 openclaw 模块不启用 |
| `LUOTOPIA_OPENCLAW_CHANNEL_TOKEN` | Gateway 插件长期凭证 | 未设置则不注册 channel 面 |
| `LUOTOPIA_OPENCLAW_SERVICE_TOKEN` | 内部接口凭证 | 未设置则不注册内部面 |
| `LUOTOPIA_OPENCLAW_SESSION_TTL` | 会话托管有效期（秒；0 或缺省表示不设上限） | 0 |
| `LUOTOPIA_OPENCLAW_ALLOW_WRITES` | 是否启用写工具（场馆取消/退款/删除订单） | 默认 false |

密钥生成示例：`node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"`。

## 2. 用户面 API

### 2.1 会话托管

- `POST /api/v1/openclaw/whu-session`

```json
{
  "device_id": "android-6d68fbe1",
  "cas_cookie": "CASTGC=...; JSESSIONID=...",
  "education_cookie": "JSESSIONID=...",
  "scopes": ["timetable.read", "score.read", "classroom.read"]
}
```

行为：覆盖式写入（每用户唯一一行）、写 `grant`/`refresh` 事件、确保 sender 映射为 `linked`。
默认不设托管有效期；若显式配置了服务端 TTL，则 `expires_in` 超过 TTL 时按服务端 TTL 截断。

- `DELETE /api/v1/openclaw/whu-session`：删除 vault、写 `revoke` 事件、sender 映射置 `revoked`。
- `GET /api/v1/openclaw/authorization`：返回

```json
{
  "authorized": true,
  "device_id": "...",
  "scopes": ["..."],
  "updated_at": "...",
  "expires_at": "..."
}
```

过期由读取时判定（`expires_at <= now` 视为未授权并删除）。

### 2.2 会话与消息

- `POST /api/v1/openclaw/conversations` `{ "title": "" }` → `{ "conversation": {...} }`
- `GET /api/v1/openclaw/conversations` → `{ "items": [...] }`（按更新时间倒序）
- `DELETE /api/v1/openclaw/conversations/{id}`（级联删除消息）
- `GET /api/v1/openclaw/conversations/{id}/messages?after_seq=0&limit=200` → `{ "items": [...] }`
- `POST /api/v1/openclaw/conversations/{id}/messages` `{ "text": "..." }`：
  写入 `role=user` 消息（`dispatched_at` 为空），由 channel 面推送。

消息结构：

```json
{
  "id": "msg_...",
  "seq": 123,
  "role": "user | assistant | tool",
  "content": { "text": "...", "name": "...", "phase": "start|result", "isError": false },
  "run_id": "...",
  "tool_call_id": "...",
  "created_at": "..."
}
```

工具事件同时提供 `message_key = tool_call_id`：`phase=start` 插入占位行，`phase=result` 更新该行状态，App 只展示一行工具卡片。

### 2.3 推流

`GET /api/v1/openclaw/conversations/{id}/stream?after_seq=0`（SSE）：

- `event: message` — 新消息（含工具卡片），`data` 为消息 JSON；
- `event: delta` — 当前累积文本（客户端整体替换），`data` 为 `{"text": "..."}`（来自内存缓冲，不落库）；
- `event: ping` — 心跳。

消息仍按 800ms 轮询 DB；`event: delta` 由内存 DeltaHub 订阅后即时推送，不再等待轮询。单实例部署语义足够，重启后缓冲丢失不回放。

## 3. Channel 面 API（Server ↔ Gateway 插件）

### 3.1 订阅用户消息

`GET /api/v1/openclaw/channel/stream`（SSE，channel token）：

```json
{
  "type": "message",
  "conversationId": "conv_...",
  "messageId": "msg_...",
  "userId": "u_...",
  "sender": "luotopia:u_...",
  "text": "...",
  "createdAt": "..."
}
```

服务端按 `dispatched_at IS NULL` 轮询（800ms），推送后标记；断线重连自动补发未推送消息。

### 3.2 回传回复与工具事件

`POST /api/v1/openclaw/channel/messages`（channel token）：

```json
{ "type": "reply", "conversationId": "conv_...", "runId": "run-1", "delta": "正在查询……", "final": false }
{ "type": "reply", "conversationId": "conv_...", "runId": "run-1", "text": "完整回复", "final": true }
{ "type": "tool", "conversationId": "conv_...", "runId": "run-1", "toolCallId": "call-1", "name": "luotopia_timetable_current", "phase": "start" }
{ "type": "tool", "conversationId": "conv_...", "runId": "run-1", "toolCallId": "call-1", "name": "luotopia_timetable_current", "phase": "result", "isError": false }
```

服务端校验 `conversation.user_id` 与 sender 映射（`luotopia:<user_id>`）一致且状态为 `linked`，否则 403。
`final=true` 时落库 assistant 消息并清空增量缓冲；`reset=true` 清空流式缓冲（对应 Gateway assistant 事件的 `replace` 语义）。
插件同时订阅 agent 的 `assistant` 事件：增量 `delta` 追加转发；`replace` 事件携带 `text` 全量快照时以 `reset + 全文` 重置缓冲；同一客户端内的回传按调用顺序串行，避免增量乱序。assistant/tool 事件本身不带 `sessionKey`，插件用 `lifecycle` 事件的 `runId → sessionKey` 映射定位会话。最终回复落库后，服务端丢弃该会话的迟到增量。

## 4. 内部面 API

- `GET /internal/openclaw/whu-session?user_id=` → `{"user_id","cas_cookie","education_cookie","scopes","expires_at"}`；未授权/过期 404。
- `POST /internal/openclaw/tools/{name}`：

```json
{ "user_id": "u_...", "params": { } }
```

响应：

```json
{ "isError": false, "content": { } }
{ "isError": true, "error": { "code": "login_required", "message": "..." } }
```

错误码：`login_required`、`invalid_argument`、`upstream_unavailable`、`timeout`、`internal_error`、`not_found`。
每次调用写 `openclaw_tool_calls` 审计（工具名、状态、错误码、耗时；不含请求正文与凭据）。

## 5. 工具清单

| 工具 | 参数 | 依赖 | 说明 |
| --- | --- | --- | --- |
| `weather_current` | 无 | weather 模块 | 缓存天气 |
| `notifications_list` | `offset`,`limit` | notification 模块 | 已发布通知 |
| `school_timetable_terms` | 无 | school_timetable 模块 | 学期列表 |
| `school_timetable_search_courses` | `term_key?`,`keyword?` + 高级筛选（课程名/教师/教学班/开课院系/面向院系/年级/专业/类别/性质/类型/院系或学院）、`limit`、`offset` | school_timetable 实体表（JSONB SQL） | 课程头聚合检索，语义对齐客户端 SQLite 查询，含分页与 `has_more` |
| `school_timetable_class_detail` | `offering_id`,`term_key?` | school_timetable 实体表 | 教学班 + 课程 + 教师 + 排课 + 面向对象 |
| `course_review_subject` | `course_id`,`teacher_id` | course_review 模块 | 评价概览 |
| `course_review_list_reviews` | `course_id`,`teacher_id`,`cursor?`,`limit?` | course_review 模块（含积分权限） | 评价正文 |
| `timetable_current` | `year?`,`semester?` | WHU CAS → 教务 | 本学期课表（kbList 摘要） |
| `timetable_import_preview` | `year?`,`semester?`,`include_dates?` | WHU CAS → 教务 | 按 App 导入规则展开：星期/节次/周次/起止时间（可选每周日期，单次上限 500 条） |
| `scores_list` | `year?`,`semester?` | WHU CAS → 教务 | 成绩列表 |
| `scores_summary` | `year?`,`semester?` | WHU CAS → 教务 | 按 App 4.0 公式汇总 GPA/学分/加权均分与分学期汇总 |
| `classroom_search` | `campus`,`week`,`weekday`,`building?` | WHU CAS → 智慧珞珈 | 空闲教室 |
| `classroom_filters` | 无 | WHU CAS → 智慧珞珈 | 学期信息 + 校区/楼栋筛选数据 |
| `sports_projects` | 无 | WHU CAS → 场馆（JWT 兑换） | 运动项目列表 |
| `sports_venues` | `keyword?`,`venue_id?` | 同上 | 场馆检索/详情 |
| `sports_availability` | `date`,`sports_type_id?`,`venue_id?`,`area_id?` | 同上 | 某日可约场地与时段；`area_id` 查询具体场地区域 |
| `sports_orders` | `order_no?`,`sports_type_title?`,`status?`,`page?`,`page_size?` | 同上 | 订单列表/详情（只读） |
| `sports_rules` | 无 | 同上 | 预约规则文本 |
| `sports_bulletins` | `page?`,`page_size?` | 同上 | 场馆公告 |
| `sports_blacklist` | 无 | 同上 | 预约限制状态 |
| `sports_cancel_order` | `order_no`,`remark?`,`confirm` | WHU CAS → 场馆 | **写**：取消订单；需 `LUOTOPIA_OPENCLAW_ALLOW_WRITES=true` 且 `confirm=true` |
| `sports_apply_refund` | `order_no`,`remark?`,`confirm` | 同上 | **写**：申请退款；同上 |
| `sports_delete_order` | `order_no`,`confirm` | 同上 | **写**：删除订单记录；同上 |
| `app_open` | `target`（`luojia_ecard`/`ecard_payment_code`/`seat_reservation`/`sports_reservation`） | 无上游调用 | 返回 `luotopia://` 深链与展示指引；不执行任何 WebView 自动化 |

`year/semester` 缺省按当前日期推算：9 月–次年 2 月为 `(Y,1)`，3–8 月为 `(Y-1,2)`。
`timetable_import_preview` 在全校课表中存在对应学期时附带每周日期（`first_week_monday` 推算）。
场馆工具复用 App 的 CAS→`/api/Login/Cookies_Wd` JWT 兑换链路。只读查询默认可用；
写工具（取消/退款/删除订单）需要服务端 `LUOTOPIA_OPENCLAW_ALLOW_WRITES=true`、插件 `channels.luotopia.allowWrites=true`，
且每次调用必须带 `confirm=true`；首次不带 `confirm` 时返回确认预览，模型须先向用户复述订单号并取得明确同意。

WHU 请求全部由服务端发起：以 vault 中的 CASTGC 建立 cookiejar，
GET `https://cas.whu.edu.cn/authserver/login?service=<service>` 换取服务票据，
再访问教务/智慧珞珈接口。上游返回登录页或"未登录"时映射 `login_required`。

## 6. App 侧

- 无独立授权设置页：小珞默认使用 App 的 WHU 会话。App 启动、Luotopia 登录、武大登录时自动上报当前 WHU 快照
  （`casCookieHeader` + `educationCookieHeader`）；武大或 Luotopia 登出时自动 `DELETE`；服务端不单独过期。
- 聊天页 `/openclaw`：会话创建/列表、消息流（SSE）、工具卡片、输入与发送；
- 线 A 不变量：不改 `plugin_engine.dart`、`plugin_manager.dart`、`state.json`、校园页面、`whu_auth` 登录与存储逻辑。

## 7. Gateway 插件

工程：`src/openclaw-plugin/`（独立 npm 包，`type: module`）。

- 入口：`defineChannelPluginEntry`（`openclaw/plugin-sdk/channel-core`），`plugin` 为
  `createChatChannelPlugin` 构建的 ChannelPlugin（`createChannelPluginBase` + `gateway.startAccount`）；
- `startAccount`：以 `channels.luotopia.baseUrl/channelToken` 连接 Server SSE，
  通过 `ctx.channelRuntime.inbound.{ingress.resolveStable,buildContext,dispatch}` 投递消息给 agent，
  `delivery.deliver` 中 `kind==='final'` 的文本经 `POST /channel/messages` 回传；
  `channelRuntime` 缺失时记录错误并退出（外部插件的官方约束）；
- 工具：`registerFull` 中 `api.registerTool` 注册 8 个薄转发工具（`luotopia_*`），调用内部面；
  `whu_http` 兜底仅在 `channels.luotopia.allowWhuHttp=true` 时注册，域名白名单 `*.whu.edu.cn`；
- 配置（`~/.openclaw/openclaw.json`）：

```json5
{
  channels: {
    luotopia: {
      enabled: true,
      baseUrl: "https://api.luotopia.cn",
      channelToken: "${LUOTOPIA_CHANNEL_TOKEN}",
      serviceToken: "${LUOTOPIA_SERVICE_TOKEN}",
      allowWhuHttp: false,
      allowWrites: false
    }
  },
  tools: {
    profile: "messaging",
    // 按需放行 luotopia_* 工具；完整清单（21 个，含 whu_http）见插件 openclaw.plugin.json
    alsoAllow: [
      "luotopia_timetable_current", "luotopia_timetable_import_preview",
      "luotopia_scores_list", "luotopia_scores_summary",
      "luotopia_classroom_search", "luotopia_classroom_filters",
      "luotopia_weather_current", "luotopia_notifications_list",
      "luotopia_school_timetable_terms", "luotopia_school_timetable_search_courses",
      "luotopia_school_timetable_class_detail",
      "luotopia_course_review_subject", "luotopia_course_review_list_reviews",
      "luotopia_sports_projects", "luotopia_sports_venues", "luotopia_sports_availability",
      "luotopia_sports_orders", "luotopia_sports_rules", "luotopia_sports_bulletins",
      "luotopia_sports_blacklist"
    ]
  }
}
```

### 7.1 构建与校验

```bash
cd src/openclaw-plugin
npx typescript@5.9.3 tsc -p tsconfig.json      # 产出 dist/
openclaw plugins validate --root . --entry ./dist/index.js
# 该命令会提示 "plugin entry does not expose tool or feature authoring metadata"，
# 对 channel 插件属预期（工具元数据在 openclaw.plugin.json 的 contracts/toolMetadata 声明）。
```

打包约定（实测于 OpenClaw 2026.11.7）：`openclaw` 放在 `peerDependencies`（与官方 path 插件一致），
`typebox` 必须是实体依赖并随包提供 `node_modules/typebox`；安装目录内不得出现指向安装根之外的符号链接，
否则 `plugins install` 的安全扫描会拒绝。

网关侧仍需在真实环境中验证的项（本地无法完成，需部署后确认）：

- `ctx.channelRuntime.inbound.*` 三件套的运行时行为（外部插件依赖 Gateway 注入，缺失时 startAccount 会显式报错）；
- 工具卡片依赖 agent 事件的 `sessionKey` 与 inbound 路由一致（不一致时只丢卡片，不影响消息）；
- 插件工具 `execute` 的返回值为 `AgentToolResult`：错误以文本 `工具错误（<code>）：<message>` 交给模型
  （2026.11.10 的 `AgentToolResult` 没有 `isError` 字段）。

## 8. 验证清单

- [x] 服务端 `go build ./...` 通过；
- [x] App `flutter analyze` 通过；
- [x] Gateway 插件 `tsc` 编译通过；
- [ ] 服务端部署后执行 `cmd/migrate`；
- [ ] 配置三个环境变量并部署；
- [ ] App 登录 Luotopia + WHU → 开启授权 → 服务端 `GET /openclaw/authorization` 可见；
- [ ] Gateway 配置 channel token 启动 → `openclaw channels status` 在线；
- [ ] App 聊天页发消息 → agent 回复 → 工具卡片可见（真机验收由用户执行）。

## 9. 线上部署记录（2026-12-08）

- 阿里云生产（8.133.4.116）：交叉编译 linux/amd64 的 `luotopia-server` 与 `luotopia-migrate`，替换 `prebuilt/bin/`（先 scp 到 /tmp 再 `mv`，bind mount 文件不能就地覆盖）；
  新增 `prebuilt/migrations/openclaw/0001_openclaw_core.sql`；`configs/.env` 追加 `LUOTOPIA_OPENCLAW_VAULT_KEY/CHANNEL_TOKEN/SERVICE_TOKEN/ALLOW_WRITES`（`SESSION_TTL` 已改为可选，缺省不设上限）；
  `docker compose ... run --rm migrate` 后重启 server 容器。验证：`openclaw_*` 6 张表存在、日志“OpenClaw 线 B 已启用”、`/api/v1/openclaw/*` 无凭证 401。
  回滚备份：`prebuilt/bin/*.bak-20261208025439`、`configs/.env.bak-20261208025439`、`prebuilt/migrations.bak-20261208025439.tar.gz`。
- 腾讯云 OpenClaw 网关（ubuntu@1.15.96.71，2026.11.7）：`plugins install <path> --link` 安装 `~/luotopia-plugin`（openclaw 为 peerDependency，typebox 实体依赖）；
  `channels.luotopia` 指向 `https://api.luotopia.cn`；`tools.alsoAllow` 加入 21 个 `luotopia_*` 只读工具（写工具与 whu_http 保持关闭）。
  配置备份：`openclaw.json.bak-lineb-*`、`openclaw.json.bak-before-channel`。
- 端到端冒烟：注入隔离测试会话（test 用户，非真实账号）→ Agent 调用 `luotopia_weather_current` → 回复落库，验证 Server→channel→agent→tool→Server 全链路；测试数据已清理。
- 真机验收（App 授权开关与聊天）由用户执行。
