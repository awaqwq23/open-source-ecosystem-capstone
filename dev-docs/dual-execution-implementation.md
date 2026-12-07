# 双执行线实施方案：客户端本地执行与 OpenClaw 动态授权

> 状态：设计定稿，待实施
> 日期：2026-12-08
> 基线：`dev/chy`
> 适用范围：`src/Luotopia-app`、`src/Luotopia-server`、OpenClaw Gateway 部署配置
> 关联文档：`dev-docs/openclaw-delegation-implementation.md`（AI 委托的 WS 协议、配对与 MCP 部分继续有效；其 7.x“服务端封装全部校园工具”由本文件第 6 章的 token 直通方案替代）
> 说明：本文件替代先前的“插件功能服务端化”方案；该方案已回退，仅在 git 历史中保留，不作为实施依据。

---

## 0. 摘要

项目维护**两套互不依赖的执行逻辑**：

1. **线 A（客户端本地执行，保持现状）**
   - App 内的 QuickJS 插件、插件数据、校园页面直连 WHU、本地登录态（`whu_auth`）全部**不动**；
   - 不迁移数据、不改插件运行时、不改备份格式、不改执行位置；
   - 后续只做缺陷修复与既有能力维护。

2. **线 B（OpenClaw 动态授权执行）**
   - **接入方式采用 channel 插件模式（与飞书、QQ bot 同构）**：Luotopia Server 作为 OpenClaw 的一个 channel，App 与 Server 通信，Server 与 Gateway 的 `luotopia` channel 插件收发消息；App 不需要直连 Gateway，也不需要每设备配对；
   - OpenClaw 工作时，App 把**当前武大教务系统的唯一最高会话 token** 动态提供给 Server，Gateway 工具按需取用；
   - Gateway 侧工具使用该 token **直接按工具指示爬取武大教务/智慧珞珈、操作应用**，不要求服务端预先封装每个校园业务；
   - token 只存在于工具执行路径中：**不进入模型上下文、不写日志、不落盘持久化**；
   - 默认只读，写操作必须审批，支付类能力不提供；
   - “一次配对永久有效”：channel 凭证配置一次；用户首次授权时建立 `sender ↔ Luotopia 用户` 映射，之后长期有效，直到用户解绑。

两条线共享同一 Luotopia 账户体系（第 7 章），但线 B 不修改线 A 的任何本地执行逻辑。

---

## 1. 目标与非目标

### 1.1 目标

1. 线 A 零改动：现有插件与校园功能继续在客户端本地执行，行为、数据、备份、直连方式保持不变。
2. 线 B 可用：用户在 App 内授权后，OpenClaw 能读取课表、成绩、空闲教室、通知等校园数据，并按工具指示执行经批准的操作。
3. token 动态化：App 登录 WHU 后自动上报当前会话；重新登录覆盖旧值；退出登录/关闭授权立即撤销。
4. token 唯一：对 OpenClaw 可见的 WHU 会话每个用户同时只有一份（最新一份），不保留历史。
5. 安全边界：单用户、单设备授权、短期有效、可随时撤销、全量审计、日志脱敏。
6. 账户统一：登录主体为 Luotopia 账户，WHU 教务账户降级为其下的绑定项（第 7 章；不改变线 A 的执行位置）。

### 1.2 非目标

- 不把 App 插件/校园逻辑搬到服务端执行；不引入服务端 JS 运行时；不迁移本地插件数据。
- 不在服务端重写校园业务 API（线 B 由 Claw 按工具指示直接访问上游）。
- 不向模型暴露 token；不让模型直接持有原始 cookie 文本。
- 不做多用户共享 token；不做无人值守的后台爬取。
- 不覆盖支付、E 卡付款码、选课等高风险写操作（禁止提供工具）。

---

## 2. 现状盘点

### 2.1 线 A：客户端本地执行（保持不变）

| 能力 | 位置 | 现状 |
| --- | --- | --- |
| 插件运行时 | `lib/features/plugins/runtime/plugin_engine.dart` | QuickJS（Android），桥能力：storage / http / schoolTimetable / openView |
| 插件数据 | `PluginStore`（`state.json`） | 本地权威，1 MiB/插件、64 MiB 总量 |
| 插件管理/市场 | `plugin_manager.dart`、`plugin_market_service.dart` | 本地状态；市场直读 Git 仓库 |
| 校园页面 | `features/pages/campus/*` | 成绩、空闲教室、全校课表、课评、场馆等直连 WHU 或既有服务端 API |
| WHU 登录 | `features/whu_auth/*` | App 本地 CAS 会话（cookie），本地加密存储 |
| 备份 | 本地数据库 + `state.json` 快照 | schema 1/2 |

线 A 的约束：以上全部保持原样。本方案**不修改**插件执行位置、插件权限、插件数据格式、校园页面数据流与 WHU 本地登录流程。

### 2.2 线 B：OpenClaw 侧现状与缺口

- 已具备：OpenClaw 的 channel 插件机制（飞书、QQ 等 bot 的接入形态）与工具插件机制（`api.registerTool`）；
- 已具备：工具策略、审批、工具事件（见 `openclaw-delegation-implementation.md` 5.1/5.4/6.6）；
- 选择：线 B 采用 channel 插件模式，App 不直连 Gateway，不再依赖设备配对与 deviceToken；
- 缺口：
  1. App 的 WHU 会话无法被 Gateway 使用；
  2. 没有“当前用户最新 WHU 会话”的托管与下发机制；
  3. 没有 `luotopia` channel 插件与消息通道；
  4. Gateway 侧没有可直接使用的、带用户会话的 HTTP/浏览器工具；
  5. 没有面向模型的操作指示（skill/提示词）。

### 2.3 关键事实

- WHU 各系统（教务、智慧珞珈、场馆）均通过 CAS 会话授权；App 已持有可用会话；
- 服务端目前没有 WHU 业务实现，也没有 CAS 代持；
- OpenClaw 的工具执行发生在 Gateway 侧，不在 App；
- 因此线 B 的最小可行路径是：**App 提供会话 → 服务端短期托管 → Gateway 工具注入使用**。

---

## 3. 双线架构

### 3.1 组件图

```text
┌──────────────────────────────────────────────────────────────────┐
│ Luotopia App                                                     │
│  线 A（不变）：QuickJS 插件、插件数据、校园页面、whu_auth         │
│  线 B 新增：OpenClaw 聊天/授权页、当前 WHU 会话上报/撤销          │
└──────────────┬───────────────────────────────┬───────────────────┘
               │ 线 A：直连 WHU / 既有 API       │ 线 B：消息 + 加密 token（HTTP/WS）
               ▼                               ▼
     ┌──────────────────┐           ┌─────────────────────────────┐
     │ WHU 教务/珞珈/场馆│           │ Luotopia Server              │
     │ （线 A 照旧访问） │◄──────────│  openclaw/channel：消息路由  │
     └──────────────────┘  封装工具  │  token vault（单值、加密）   │
                                    │  sender ↔ user 映射（一次）  │
                                    │  tools：封装工具（MCP/内部API│
                                    │  审计 / 审批状态             │
                                    └──────────────┬──────────────┘
                                                   │ channel 协议（WS/SSE + HTTP）
                                                   ▼
                                    ┌─────────────────────────────┐
                                    │ OpenClaw Gateway             │
                                    │  luotopia channel 插件       │
                                    │   └ 收消息 → agent 会话      │
                                    │   └ agent 回复 → Server      │
                                    │  luotopia tools 插件         │
                                    │   └ 封装工具（薄转发，可选）  │
                                    │   └ whu_http（兜底，默认关闭）│
                                    └──────────────┬──────────────┘
                                                   │ 仅兜底开启时携带会话访问
                                                   ▼
                                    ┌─────────────────────────────┐
                                    │ WHU 教务/珞珈/场馆            │
                                    └─────────────────────────────┘
```

> 与飞书/QQ bot 的对应关系：`luotopia` channel ≈ `feishu`/`qq` channel；Luotopia Server ≈ 飞书开放平台/QQ 机器人平台；App ≈ 飞书/QQ 客户端；服务端封装工具 ≈ 飞书插件里的文档/表格等专用工具；`whu_http` ≈ 通用 HTTP 兜底工具，默认关闭。区别在于会话 token 来自 App 上报，而不是平台自带身份。

### 3.2 两条线的隔离

| 维度 | 线 A | 线 B |
| --- | --- | --- |
| 执行位置 | App 本地 | OpenClaw Gateway |
| 数据 | 本地 `state.json` / drift | 不读写 App 本地数据 |
| WHU 会话 | 本地 `whu_auth` 持有，App 自用 | App 主动上报副本，仅授权开启时 |
| 用户可见结果 | App 页面 | AI 对话/工具卡片 |
| 失败影响 | 只影响对应页面 | 不影响线 A；撤销授权即停 |

隔离原则：线 B 的任何改动不得改变线 A 的数据结构、读写路径与执行结果；线 B 关闭时 App 行为应与改造前完全一致。

---

## 4. 关键决策

| # | 决策点 | 选择 | 不选与原因 |
| --- | --- | --- | --- |
| D1 | 线 A 执行位置 | **完全不动** | 不做服务端插件执行、不迁移数据；降低风险与工作量 |
| D2 | 线 B 工具来源 | **封装优先**：能封装的校园业务在服务端实现为工具（MCP / 内部 API），OpenClaw 直接调用；仅未封装场景用 `whu_http` 兜底 | 不让 Claw 直接爬所有页面：封装工具可结构化、可审计、可限流，且 WHU 会话不离开服务端；兜底保留灵活性 |
| D3 | token 定义 | “最高 token”= App 当前有效的 WHU CAS 会话（cookie 集合）；如 Claw 需操作 Luotopia 应用，另行签发短期 scoped JWT | 不把用户密码交给任何一方；不把 Luotopia 长期 JWT 交给 Gateway |
| D4 | token 下发 | App → Luotopia Server token vault（加密、单值）→ Gateway 内部取用 | 不做 App 直连 Gateway 推送（需要协议扩展且难审计）；不让 token 进入工具参数/模型上下文 |
| D5 | 唯一性 | 每用户仅保留最新一份；新会话覆盖旧值；撤销即删除 | 不保留历史会话，避免“哪份 token 有效”歧义 |
| D6 | 读/写 | 默认只读（GET）；写操作（POST/PUT/PATCH/DELETE）需 OpenClaw 审批或策略显式放行 | 支付、E 卡、选课类禁止提供工具 |
| D7 | 授权入口 | App 内独立开关“允许 OpenClaw 使用我的武大会话”，默认关闭 | 不默认开启；不在安装时静默授权 |
| D8 | 日志 | token 不进日志、不进模型上下文、不进工具结果 | 工具结果只返回业务数据 |
| D9 | 账户 | Luotopia 账户唯一；WHU 为绑定项（第 7 章） | 双账户体系会让 token 归属与审计失去主体 |
| D10 | 与 openclaw 文档关系 | 接入改为 **channel 插件模式（飞书/QQ bot 同构）**；其 WS 协议、审批、工具事件沿用；7.x 服务端封装路线由本文档替代 | 避免两套校园访问实现同时维护；channel 模式无需 App 直连 Gateway |
| D11 | Server ↔ Gateway 协议 | 自有 channel 协议：`GET /openclaw/channel/stream`（WS/SSE 收消息）+ `POST /openclaw/channel/messages`（回回复）+ channel token 认证 | 不复用飞书/QQ 的协议；两者协议绑定各自平台；这里只需要消息收发语义 |
| D12 | 一次配对永久 | Gateway 配置一次 channel token；用户首次授权建立 `sender(luotopia:<user_id>) ↔ 会话` 映射，长期有效，解绑即删 | 不做每设备配对；不做每连接审批；token 映射与 WHU 会话解耦 |

---

## 5. 线 A：客户端本地执行（保持不变）

### 5.1 不变量清单

以下内容在本方案实施期间**不得改变**：

1. `PluginEngine` 仍在本地 QuickJS 中执行插件脚本；插件权限仍为 `storage.self`、`network.https`、`schoolTimetable.read`；
2. 插件数据仍以 `state.json` 为权威，容量限制（1 MiB/插件、64 MiB 总量、16 命名空间）不变；
3. 插件市场仍按现有方式读取仓库；安装/卸载/备份/恢复逻辑不变；
4. 校园页面（成绩、空闲教室、全校课表、课评、场馆、E 卡等）仍按现有方式直连 WHU 或既有服务端 API；
5. `whu_auth` 本地登录流程与本地会话存储不变；
6. 本地数据库 schema、备份格式（schema 1/2）不变；
7. AppShell、路由、设置页结构不变（第 7 章账户统一另行列明例外）。

### 5.2 允许的改动

- 缺陷修复、崩溃修复、已有功能的兼容性更新；
- 新增与线 B 相关的页面/开关（OpenClaw 授权页、连接页），但不得改变线 A 的数据流；
- 文案、图标、样式修复。

### 5.3 隔离检查（每次涉及插件的改动执行）

- [ ] 插件运行时未变；
- [ ] `state.json` 结构与读写路径未变；
- [ ] 校园页面请求路径未变；
- [ ] `whu_auth` 本地会话未变；
- [ ] 关闭线 B 开关后，App 行为与改造前一致。

---

## 6. 线 B：OpenClaw 动态最高 token

### 6.1 “最高 token”的定义

- **默认指 App 当前有效的 WHU CAS 会话**（教务/智慧珞珈/场馆所需的 cookie 集合，具体名称以各系统当前实现为准）；
- 该会话由 App 在最近一次 WHU 登录后持有，是用户在当前设备上的“最高权限”会话；
- 服务端不保存用户密码，只保存 App 上报的会话密文；
- 若 Claw 需要操作 Luotopia 自身数据（日程、事项等），由服务端另行签发短期、按 scope 限制的 Luotopia JWT，不把用户的长期登录 token 交给 Gateway；
- token 本身**永不进入模型上下文**：由 Gateway 工具在发起请求时注入。

### 6.2 服务端 token vault

```sql
CREATE TABLE openclaw_whu_sessions (
  user_id       uuid PRIMARY KEY,           -- 每用户唯一（唯一最高）
  ciphertext    bytea NOT NULL,             -- AES-GCM(CAS cookie 集合)
  device_id     text NOT NULL,              -- 授权设备
  scopes        text[] NOT NULL,            -- 允许访问的上游域/操作
  issued_at     timestamptz NOT NULL,
  expires_at    timestamptz NOT NULL,
  updated_at    timestamptz NOT NULL
);

CREATE TABLE openclaw_token_events (
  id         bigserial PRIMARY KEY,
  user_id    uuid NOT NULL,
  action     text NOT NULL,                 -- grant / refresh / revoke / expire
  device_id  text,
  detail     jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE openclaw_tool_calls (
  id          bigserial PRIMARY KEY,
  user_id     uuid,
  tool        text NOT NULL,                -- luotopia_*（封装） / whu_http（兜底）
  method      text,
  host        text,
  path        text,
  status      text NOT NULL,
  error_code  text,
  duration_ms int NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
```

规则：

- `user_id` 主键保证“唯一最高”：同一用户只存最新一份，新上报直接覆盖；
- 凭据加密密钥来自环境/Secret Manager，与数据库分离；
- `expires_at` 默认不超过 30 分钟或与 CAS 会话剩余有效期取小；
- 撤销即删除整行；过期由读取时判断（不依赖后台任务）。

### 6.3 生命周期与流转

```text
App WHU 登录成功
  → 用户开启“允许 OpenClaw 使用我的武大会话”
  → App 加密上报 POST /openclaw/whu-session
  → vault 写入/覆盖（单值）
  → Gateway 工具调用
  → 服务端内部接口按 user_id 取最新会话
  → 工具注入 Cookie，访问白名单域名
  → 返回业务结果（不含 token）
App 会话刷新 / 重新登录
  → 重新上报覆盖
App 退出 WHU / 关闭开关 / 解绑
  → DELETE /openclaw/whu-session
  → 工具立即返回 LOGIN_REQUIRED
会话过期
  → 读取时判定过期 → 删除 → 工具返回 LOGIN_REQUIRED
```

### 6.4 下发路径

channel 模式下只有一条路径：

1. App → `POST /openclaw/whu-session`，body 为加密后的会话与元数据（device_id、expires_at、scopes），使用 Luotopia JWT 认证；
2. Gateway 的 `luotopia` 插件工具在执行时 → `GET /internal/openclaw/whu-session?user_id=...`，使用服务间凭证（预共享密钥/mTLS），返回解密后的会话与 scope，仅限内部网络；
3. 工具不把会话写入 Agent 上下文、日志或工具结果；撤销后最长 60 秒内失效。

不采用 App 直连 Gateway 推送 token 的形态：它需要扩展 WS 协议，且审计与撤销分散在两端。

### 6.5 工具设计：封装优先，兜底爬取

工具分两层：能封装的校园业务在服务端实现，OpenClaw 直接调用；只有未封装场景才使用通用爬取工具。

#### 6.5.1 封装工具（首选，服务端执行）

| 工具（服务端名） | 说明 | 数据来源 | 只读 |
| --- | --- | --- | --- |
| `weather_current` | 校园天气 | 已有 weather 模块 | 是 |
| `notifications_list` | 通知列表 | 已有 notification 模块 | 是 |
| `timetable_current` | 当前用户课表 | WHU 教务（vault 会话） | 是 |
| `scores_list` | 成绩列表 | WHU 教务（vault 会话） | 是 |
| `classroom_search` | 空闲教室 | 智慧珞珈（vault 会话） | 是 |
| `course_review_subject` / `course_review_list_reviews` | 课程评价 | 已有 course_review 模块 | 是 |
| `school_timetable_search_courses` | 全校课表 | 已有 school_timetable 模块 | 是 |

实现要点：

- handler 在服务端内按 `user_id` 取 vault 会话，调用上游、解析、返回结构化 JSON；**WHU 会话不离开服务端**；
- 入参/出参 schema 固定，分页默认 20、最大 50；
- 错误码：`LOGIN_REQUIRED`、`PERMISSION_DENIED`、`UPSTREAM_UNAVAILABLE`、`TIMEOUT`；
- 写工具（后续）必须审批，默认不注册；
- 工具描述写给模型看：用途、范围、只读、是否需要登录。

暴露面二选一，共用同一 handler：

1. **MCP Server `/mcp`（推荐）**：OpenClaw 原生 MCP 客户端直接调用，工具名 `luotopia__<tool>`；
2. **内部 API + Gateway 工具插件**：`/internal/openclaw/tools/{name}`，插件只做薄转发。

#### 6.5.2 兜底工具（次选，未封装场景）

**`whu_http`**

```json
{
  "name": "whu_http",
  "description": "以当前用户的武大 CAS 会话访问白名单内的武大系统接口，用于尚未封装为专用工具的页面。默认只读 GET；写操作需要审批。",
  "inputSchema": {
    "type": "object",
    "properties": {
      "method": {"type": "string", "enum": ["GET", "POST"]},
      "url": {"type": "string", "description": "完整 URL，必须命中白名单域名"},
      "headers": {"type": "object", "description": "可选附加请求头"},
      "body": {"type": "string", "description": "写操作的请求体"},
      "purpose": {"type": "string", "description": "本次调用的目的，写入审计"}
    },
    "required": ["method", "url", "purpose"]
  }
}
```

约束：

- 域名白名单（按实际配置）：教务、智慧珞珈、场馆等 `*.whu.edu.cn` 已知子域；
- 禁止私网、回环、IP 直连、云元数据地址；禁止非白名单域名；
- 响应上限 1 MiB，超时 15 秒；二进制/大文件不返回；
- GET 默认可执行；POST 进入审批（6.7）；
- **默认 `tools.deny`**，仅当明确需要访问未封装页面时由管理员开启；开启后仍受审批约束。

**`whu_browser`（可选）**

- 无头浏览器 + 用户 cookie 注入，用于必须执行 JS 的页面；
- 同样受域名白名单与审批约束，默认 deny；
- 若封装工具或 `whu_http` 已覆盖目标接口，不启用此项。

**`luotopia_api`（可选）**

- 使用短期 scoped JWT 调用 Luotopia 已有业务 API（日程、事项等）；
- scope 与操作白名单在网关配置，写操作审批；
- 不暴露用户长期 token。

#### 6.5.3 工具策略

- `tools.allow` 默认只放开封装工具；
- 兜底工具默认 deny，按需开启；
- 服务端工具名不带前缀，MCP 侧自动 `luotopia__<tool>`；
- 同一能力不得同时存在“封装工具”和“兜底调用”两条路径被模型看到，避免选择歧义（兜底仅在封装缺失时开放）。

### 6.6 工具指示（给模型的“操作手册”）

封装工具优先时，模型的“指示”就是工具自身的 description 与参数 schema：

- 每个封装工具说明：用途、范围、入参、分页、错误码、是否只读；
- 模型不需要知道上游 URL、cookie、页面结构；
- 敏感工具（成绩、评价正文）默认不注册，按需放行；
- 示例：

```text
timetable_current：查询当前用户本学期课表。只读。
输入：无（或 term 可选）。
输出：课程列表（课程名、教师、周次、星期、节次、地点）。
错误：LOGIN_REQUIRED 表示用户未在 App 内授权武大会话。
```

只有兜底 `whu_http` 被显式开启时，才需要额外的 skill 说明：

- 可访问的域名与端点、参数、返回结构、分页；
- 明确禁止事项：不访问非白名单域名、不尝试登录、不提交支付/选课类操作；
- 兜底指示不包含任何 token。

### 6.7 写操作与审批

- 默认只读：`GET` 直接执行；
- `POST/PUT/PATCH/DELETE`：必须经过 OpenClaw 审批（`operator.approvals`）或工具策略显式放行；
- 审批卡片展示：方法、域名、路径、参数摘要、`purpose`；
- 禁止提供：支付、E 卡付款码、下单、选课/退课、评价提交（除非后续显式决策并单独设计）；
- 写操作结果写入审计，不写响应正文。

### 6.8 撤销与失效

| 触发 | 行为 |
| --- | --- |
| 用户关闭 App 内授权开关 | App 调用 `DELETE /openclaw/whu-session` |
| App 退出 WHU 登录 | 删除 vault 记录 |
| 账户解绑 WHU（第 7 章） | 删除 vault 记录与绑定 |
| 会话过期 | 读取时判定并删除，工具返回 `LOGIN_REQUIRED` |
| Gateway 侧缓存 | 最长 60 秒；撤销后不立即中断已发起请求，但新请求被拒绝 |

### 6.9 审计与脱敏

记录到 `openclaw_tool_calls`：

- `user_id`、工具名、方法、host、path（不含 query 敏感参数）、状态、错误码、耗时；
- 不记录 cookie、token、请求体、响应正文；
- 审计保留期与项目现有日志策略一致；
- 日志中禁止出现 `CASTGC`、`JSESSIONID` 等会话字段。

### 6.10 与线 A 的关系

- 线 B 不读写 App 本地数据（`state.json`、drift 表）；
- AI 产生的日程/事项由用户在对话中确认后，由用户决定是否在 App 内录入；
- 撤销线 B 授权不影响 App 本地 WHU 登录与线 A 功能；
- 线 A 的插件与页面不感知线 B 的存在。

---

### 6.11 接入形态：channel 插件（飞书/QQ bot 模式）

两种可选形态：

| | 直连 WS（openclaw-delegation 旧方案） | **channel 插件（本方案）** |
| --- | --- | --- |
| 连接方 | App 直连 Gateway WebSocket | Gateway 的 `luotopia` channel 插件连 Luotopia Server |
| 认证 | 设备配对、deviceToken | channel token（配置一次）+ 用户 JWT（App ↔ Server） |
| App 改造量 | 大：WS 客户端、协议 v4、重连、事件 | 小：普通 HTTP/WS 客户端 |
| 审计/审批 | 分散在 App 与 Gateway | 集中在 Server，符合飞书/QQ 的 bot 形态 |
| 多端 | 每台设备分别配对 | 所有设备共用一个账户，天然多端 |
| 消息历史 | App 自建 | Server 保存会话（可作为线 B 历史） |

结论：**采用 channel 插件模式**。直连 WS 仅保留为开发调试选项，不进入交付路径。

与飞书/QQ 的对应：

- 飞书：飞书开放平台（消息 API + 事件订阅）↔ `feishu` channel 插件 ↔ OpenClaw agent；
- QQ：QQ 机器人平台 ↔ `qq` channel 插件 ↔ OpenClaw agent；
- Luotopia：Luotopia Server（channel 消息 API + 事件流 + token vault）↔ `luotopia` channel 插件 ↔ OpenClaw agent。

### 6.12 Gateway 插件工程结构

新增一个 OpenClaw 插件子项目（TypeScript），与飞书插件同构：

```text
src/openclaw-plugin/                 # 新增子项目
├─ package.json
├─ openclaw.plugin.json             # manifest：channels / tools 契约
├─ tsconfig.json
├─ src/
│  ├─ index.ts                      # 入口：defineBundledChannelEntry + registerFull
│  ├─ config.ts                     # baseUrl / channelToken / 白名单
│  ├─ channel/
│  │  ├─ client.ts                  # 与 Luotopia Server 的 channel 协议（WS/SSE + HTTP）
│  │  ├─ inbound.ts                 # 收到消息 → 投递给 agent
│  │  └─ outbound.ts                # agent 回复 → Server
│  ├─ session.ts                    # sender → user_id；向 Server 取 WHU 会话
│  └─ tools/
│     ├─ register.ts                # api.registerTool 工厂
│     ├─ timetable.ts               # 封装工具薄转发
│     ├─ scores.ts
│     ├─ classroom.ts
│     ├─ whu_http.ts                # 兜底，默认不注册
│     ├─ whu_browser.ts             # 可选
│     └─ luotopia_api.ts            # 可选
└─ dist/
```

`openclaw.plugin.json`（示意，字段以 OpenClaw 插件规范为准）：

```json
{
  "id": "luotopia",
  "name": "Luotopia Channel & Tools",
  "version": "1.0.0",
  "contracts": {
    "channels": ["luotopia"],
    "tools": [
      "luotopia_timetable_current",
      "luotopia_scores_list",
      "luotopia_classroom_search",
      "whu_http",
      "whu_browser",
      "luotopia_api"
    ]
  },
  "toolMetadata": {
    "luotopia_timetable_current": {
      "configSignals": [
        { "rootPath": "channels.luotopia", "required": ["baseUrl", "channelToken"] }
      ],
      "optional": false,
      "sideEffecting": false
    },
    "luotopia_scores_list": {
      "configSignals": [
        { "rootPath": "channels.luotopia", "required": ["baseUrl", "channelToken"] }
      ],
      "optional": false,
      "sideEffecting": false
    },
    "luotopia_classroom_search": {
      "configSignals": [
        { "rootPath": "channels.luotopia", "required": ["baseUrl", "channelToken"] }
      ],
      "optional": false,
      "sideEffecting": false
    },
    "whu_http": {
      "configSignals": [
        { "rootPath": "channels.luotopia", "required": ["baseUrl", "channelToken"] }
      ],
      "optional": true,
      "sideEffecting": true
    },
    "whu_browser": {
      "configSignals": [
        { "rootPath": "channels.luotopia", "required": ["baseUrl", "channelToken"] }
      ],
      "optional": true,
      "sideEffecting": true
    },
    "luotopia_api": {
      "configSignals": [
        { "rootPath": "channels.luotopia", "required": ["baseUrl", "channelToken"] }
      ],
      "optional": true,
      "sideEffecting": true
    }
  }
}
```

Gateway 配置（`~/.openclaw/openclaw.json`）：

```json5
{
  channels: {
    luotopia: {
      enabled: true,
      baseUrl: "https://api.luotopia.cn",
      channelToken: "${LUOTOPIA_CHANNEL_TOKEN}",
      agentId: "main",                 // 可选：绑定到指定 agent
      dmPolicy: "allowlist"            // 只允许已映射的 Luotopia 用户
    }
  },
  tools: {
    profile: "messaging",
    // 封装工具默认可用；兜底工具默认关闭
    alsoAllow: [
      "luotopia_timetable_current",
      "luotopia_scores_list",
      "luotopia_classroom_search"
    ],
    deny: ["whu_http", "whu_browser", "luotopia_api"]
  }
}
```

安装方式（与飞书插件一致）：本地路径安装或打包发布于插件源。

### 6.13 Channel 插件实现（代码骨架）

入口（示意）：

```ts
// src/index.ts
import { defineBundledChannelEntry } from "openclaw/plugin-sdk";
import { readConfig } from "./config";
import { LuotopiaChannelClient } from "./channel/client";
import { registerLuotopiaTools } from "./tools/register";

export default defineBundledChannelEntry({
  id: "luotopia",
  name: "Luotopia",
  async registerFull(api) {
    const config = readConfig(api);
    if (!config?.enabled) return;

    const client = new LuotopiaChannelClient({
      baseUrl: config.baseUrl,
      token: config.channelToken,
    });

    // 收消息 → 投递给 agent（API 名称以 plugin-sdk 实际为准）
    client.onMessage(async (msg) => {
      await api.dispatchInbound({
        channel: "luotopia",
        sender: `luotopia:${msg.userId}`,
        conversation: `luotopia:${msg.conversationId}`,
        messageId: msg.messageId,
        text: msg.text,
        attachments: msg.attachments ?? [],
        replyTo: msg.replyTo,
      });
    });

    // agent 回复 → 回传 Server（流式增量与最终消息）
    api.onOutbound(async (reply) => {
      if (reply.channel !== "luotopia") return;
      await client.sendReply({
        conversationId: reply.conversation.replace("luotopia:", ""),
        messageId: reply.messageId,
        runId: reply.runId,
        delta: reply.delta,
        text: reply.text,
        final: reply.final,
        toolCards: reply.toolCards,
      });
    });

    registerLuotopiaTools(api, config, client);
  },
});
```

Channel 客户端（示意）：

```ts
// src/channel/client.ts
export class LuotopiaChannelClient {
  private socket?: WebSocket;

  constructor(private opts: { baseUrl: string; token: string }) {}

  connect() {
    this.socket = new WebSocket(
      `${toWs(this.opts.baseUrl)}/openclaw/channel/stream`,
      { headers: { Authorization: `Bearer ${this.opts.token}` } },
    );
    this.socket.on("message", (raw) => this.handler?.(JSON.parse(raw)));
    this.socket.on("close", () => this.scheduleReconnect());
  }

  onMessage(handler: (msg: InboundMessage) => void) {
    this.handler = handler;
  }

  async sendReply(reply: OutboundReply) {
    await fetch(`${this.opts.baseUrl}/openclaw/channel/messages`, {
      method: "POST",
      headers: { Authorization: `Bearer ${this.opts.token}`, "Content-Type": "application/json" },
      body: JSON.stringify(reply),
    });
  }
}
```

要点：

- 断线重连采用指数退避（与 Bot 平台长连接一致）；
- `conversation` 映射到 OpenClaw session：`luotopia:<conversationId>` 作为稳定键（不按数字 offset）；
- 只处理 `dmPolicy` 允许的 sender；未知 sender 直接拒绝；
- 插件不保存 WHU token，只在工具执行时按需向 Server 取。

### 6.14 工具插件实现（封装工具优先）

两种暴露方式：

- **MCP（推荐）**：Gateway 配置 `mcp.servers.luotopia` 指向服务端 `/mcp`，封装工具由服务端直接提供，不需要本节代码；
- **工具插件薄转发**：Gateway 插件把每个封装工具转发到服务端内部 API（本节骨架）。兜底 `whu_http` 也在这里注册，默认关闭。

与飞书的 `registerTool(factory, {name, workspaceAccess})` 同构：工厂在每次调用时拿上下文，检查 sender，返回工具对象或 `null`。

```ts
// src/tools/register.ts
import { registerTimetable } from "./timetable";
import { registerScores } from "./scores";
import { registerClassroom } from "./classroom";
import { registerWhuHttp } from "./whu_http";   // 兜底，默认不注册

export function registerLuotopiaTools(api, config) {
  registerTimetable(api, config);
  registerScores(api, config);
  registerClassroom(api, config);
  if (config.enableWhuHttp) registerWhuHttp(api, config);
  // whu_browser 默认不注册，按需开启
}
```

封装工具薄壳示例（服务端执行，Gateway 不接触 WHU 会话）：

```ts
// src/tools/timetable.ts
import { Type } from "typebox";

export function registerTimetable(api, config) {
  api.registerTool(
    (ctx) => {
      const sender = ctx.requester?.sender ?? ctx.sender;
      if (!sender?.startsWith("luotopia:")) return null;
      return {
        name: "luotopia_timetable_current",
        label: "Current timetable",
        description: "查询当前用户本学期课表。只读。",
        parameters: Type.Object({}),
        resultContentSource: "network",
        async execute() {
          const userId = sender.slice("luotopia:".length);
          const res = await fetch(
            `${config.baseUrl}/internal/openclaw/tools/timetable_current?user_id=${encodeURIComponent(userId)}`,
            { headers: { "X-Service-Token": config.serviceToken } },
          );
          return { content: await res.text(), isError: !res.ok };
        },
      };
    },
    { name: "luotopia_timetable_current", workspaceAccess: "read" },
  );
}
```

以下为兜底工具 `whu_http` 的实现（仅当封装缺失、管理员显式开启时注册）：

```ts
// src/tools/whu_http.ts
import { Type } from "typebox";
import { fetchWhuSession } from "../session";
import { assertAllowedHost } from "../config";

export function registerWhuHttp(api, config, channel) {
  api.registerTool(
    (ctx) => {
      const sender = ctx.requester?.sender ?? ctx.sender;
      if (!sender?.startsWith("luotopia:")) return null;   // 只服务 Luotopia 用户
      return {
        name: "whu_http",
        label: "WHU HTTP",
        description:
          "以当前用户的武大 CAS 会话访问白名单内的武大系统接口。默认只读 GET；写操作需要审批。",
        parameters: Type.Object({
          method: Type.Union([Type.Literal("GET"), Type.Literal("POST")]),
          url: Type.String(),
          headers: Type.Optional(Type.Record(Type.String(), Type.String())),
          body: Type.Optional(Type.String()),
          purpose: Type.String(),
        }),
        resultContentSource: "network",
        async execute(_toolCallId, params) {
          const userId = sender.slice("luotopia:".length);
          const cookies = await fetchWhuSession(config, userId);   // 服务端内部接口
          if (!cookies) {
            return { isError: true, content: "需要先在 Luotopia App 内登录武大并授权 OpenClaw。" };
          }
          assertAllowedHost(params.url, config);                    // 白名单 + 私网拒绝
          const res = await fetch(params.url, {
            method: params.method,
            headers: {
              ...cookiesToHeaders(cookies),
              ...(params.headers ?? {}),
            },
            body: params.method === "GET" ? undefined : params.body,
            signal: AbortSignal.timeout(15_000),
          });
          const text = await readLimited(res, 1024 * 1024);
          return { content: text, isError: !res.ok };
        },
      };
    },
    { name: "whu_http", workspaceAccess: "read" },
  );
}
```

```ts
// src/session.ts
export async function fetchWhuSession(config, userId: string) {
  const res = await fetch(
    `${config.baseUrl}/internal/openclaw/whu-session?user_id=${encodeURIComponent(userId)}`,
    { headers: { "X-Service-Token": config.serviceToken } },
  );
  if (res.status === 404 || res.status === 401) return null;
  const body = await res.json();
  return body.cookies;
}
```

要点：

- 默认只注册封装工具（`luotopia_*`），它们调用服务端内部 API，**Gateway 不接触 WHU 会话**；
- `whu_http` 是兜底：默认不注册，开启后才会调用 `fetchWhuSession` 取会话；
- 工具名、描述、schema 决定模型能否正确调用（与飞书工具一致：描述写给模型看）；
- `sideEffecting: true`（manifest）使 OpenClaw 把工具视为可写工具，配合审批；
- `workspaceAccess` 与工具策略（`tools.allow`）配合；
- 写操作（POST）在工具内部检查审批上下文；具体审批 API 以 OpenClaw plugin-sdk 为准（`operator.approvals` 事件与 `approval.resolve`）。

### 6.15 App 端代码改动

新增目录（不碰线 A）：

```text
lib/features/openclaw/
├─ data/
│  ├─ openclaw_api.dart             # HTTP 客户端（聊天、授权、会话上报）
│  └─ whu_session_reporter.dart     # 读取 whu_auth 会话 → 加密 → 上报
├─ domain/
│  └─ openclaw_authorization.dart   # 授权状态模型
├─ application/
│  └─ openclaw_controller.dart      # 状态机：未授权/已授权/过期/撤销
└─ presentation/
   ├─ openclaw_authorization_page.dart
   └─ openclaw_chat_page.dart       # 可选：App 内聊天（走 Server）
```

改动点：

1. `features/whu_auth/`：**只新增只读方法**，例如 `WhuAuthGateway.currentSessionSnapshot()`，返回当前 CAS cookie 集合；不改登录流程、存储位置、失效逻辑；
2. `settings_ai_page.dart`（或 AI 设置）：新增“OpenClaw”分组：
   - 授权开关（默认关闭）；
   - 状态：已授权/未授权/会话过期；
   - “立即重新上报”“撤销授权”；
   - 说明文案：用途、范围、期限、可随时撤销；
3. `whu_session_reporter.dart`：
   - 读取 `currentSessionSnapshot()`；
   - 使用服务端公钥或会话密钥加密（具体加密方案在 N0 定：AES-GCM + 服务端公钥封装）；
   - `POST /openclaw/whu-session`，携带 device_id、scopes、expires_at；
   - 监听 `whu_auth` 状态变化，登录/刷新后自动重新上报；
   - 关闭授权/退出登录时 `DELETE`；
4. 聊天页（可选，N3 之后）：
   - 会话列表、消息流、工具卡片，走 Server 的 `/openclaw/conversations/*`；
   - 不在 App 内执行任何 agent/工具逻辑。

不变量：上述改动不得修改 `plugin_engine.dart`、`plugin_manager.dart`、`state.json`、校园页面、`whu_auth` 的登录与存储逻辑。

### 6.16 服务端 channel 模块

```text
src/Luotopia-server/internal/modules/openclaw/
├─ channel/
│  ├─ transport/http.go        # 用户面 + channel 面路由
│  ├─ app/service.go           # 消息路由、sender 映射、回执
│  └─ domain/types.go
├─ token_vault/
│  ├─ app/service.go
│  └─ infra/gorm_repository.go
├─ session/
│  └─ internal.go              # /internal/openclaw/whu-session（仅兜底工具使用）
├─ tools/                      # 封装工具（首选）
│  ├─ register.go              # 统一注册；同时供内部 API 与 MCP 使用
│  ├─ timetable.go
│  ├─ scores.go
│  ├─ classroom.go
│  ├─ weather.go
│  ├─ notification.go
│  └─ transport.go             # /internal/openclaw/tools/{name}
└─ mcp/                        # 可选：/mcp（Streamable HTTP）
```

数据表（在 6.2 基础上补充）：

```sql
CREATE TABLE openclaw_conversations (
  id              uuid PRIMARY KEY,
  user_id         uuid NOT NULL,
  title           text,
  session_key     text,                 -- Gateway 侧会话键（channel 插件回填）
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE openclaw_messages (
  id              uuid PRIMARY KEY,
  conversation_id uuid NOT NULL,
  role            text NOT NULL,        -- user / assistant / tool
  content         jsonb NOT NULL,
  run_id          text,
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE openclaw_sender_links (
  user_id         uuid PRIMARY KEY,
  sender          text NOT NULL UNIQUE, -- luotopia:<user_id>
  status          text NOT NULL,        -- linked / revoked
  linked_at       timestamptz NOT NULL DEFAULT now(),
  revoked_at      timestamptz
);
```

API：

| 面 | 方法 | 路径 | 说明 |
| --- | --- | --- | --- |
| App | POST | `/openclaw/conversations` | 新建会话 |
| App | GET | `/openclaw/conversations` | 会话列表 |
| App | GET | `/openclaw/conversations/{id}/messages` | 历史消息 |
| App | POST | `/openclaw/conversations/{id}/messages` | 发送消息（入队） |
| App | GET | `/openclaw/conversations/{id}/stream` | 订阅回复（WS/SSE） |
| App | POST/DELETE/GET | `/openclaw/whu-session` | 上报/撤销/查看授权 |
| Channel | GET | `/openclaw/channel/stream` | Gateway 插件订阅消息 |
| Channel | POST | `/openclaw/channel/messages` | Gateway 插件回传回复/工具卡片 |
| Internal | GET/POST | `/internal/openclaw/tools/{name}` | 封装工具调用（服务间凭证；服务端执行，token 不离开服务端） |
| Internal | GET | `/internal/openclaw/whu-session` | 兜底工具取 token（仅 whu_http 使用） |
| Internal | POST | `/internal/openclaw/sender-links` | 首次授权建立 sender 映射 |
| MCP | POST | `/mcp` | 可选：封装工具经 MCP 暴露为 `luotopia__<tool>` |

鉴权：

- App 面：Luotopia JWT（`AuthMiddleware`）；
- Channel 面：`LUOTOPIA_CHANNEL_TOKEN`（配置一次，长期）；
- Internal 面：`X-Service-Token`/mTLS，仅内网；
- sender 映射：`luotopia:<user_id>` 由服务端生成，不允许客户端伪造其他 sender。

消息流：

1. App 发消息 → 写入 `openclaw_messages(role=user)` → 放入该用户 channel 队列（Redis List/Stream；无 Redis 时用 DB + 轮询）；
2. Gateway channel 插件从 `/openclaw/channel/stream` 收到消息（带 `sender`、`conversationId`）；
3. 插件投递给 agent；agent 调封装工具（如 `timetable_current`，未封装场景才用 `whu_http`）；
4. 工具调 `/internal/openclaw/whu-session` 取 token，访问 WHU；
5. agent 回复 → 插件 `POST /openclaw/channel/messages`；
6. Server 写 `openclaw_messages(role=assistant)` 并通过 `/stream` 推给 App。

### 6.17 端到端时序（channel 模式）

```text
用户              App                Server                  Gateway(luotopia 插件)        WHU
 |  打开聊天        |                   |                            |                        |
 |----------------->|  列会话/历史      |                            |                        |
 |                  |------------------>|                            |                        |
 |  发送消息        |                   |                            |                        |
 |----------------->| POST messages     |                            |                        |
 |                  |------------------>| 写库 + 入队                |                        |
 |                  |                   |---- stream 推送 ---------->|                        |
 |                  |                   |                            | 投递给 agent           |
 |                  |                   |                            | 调用封装工具            |
 |                  |                   |<-- 内部取 token -----------|                        |
 |                  |                   |--- 会话 ------------------>|                        |
 |                  |                   |                            |--- 携带 Cookie ------>|
 |                  |                   |                            |<-- 数据 ---------------|
 |                  |                   |<-- 回复/工具卡片 ----------|                        |
 |                  |<-- stream 推送 ---|                            |                        |
 |<-----------------|  渲染消息          |                            |                        |
```

---

## 7. 账户与绑定（线 B 的身份基础）

> 本章沿用上一版账户统一设计的核心，但**不再作为服务端化的前置**：线 A 的本地执行与 `whu_auth` 保持不变。本章的作用是让线 B 的 token 有明确的归属主体，并为后续“只留 Luotopia 账户”的产品化提供路径。

### 7.1 目标与原则

1. 登录主体唯一为 Luotopia 账户（手机/邮箱/密码/验证码/社交登录）；
2. WHU 教务系统账户是 Luotopia 账户下的绑定项（`provider = whu-cas`），只做数据授权与 token 来源，不承担登录；
3. 不保存 WHU 密码；绑定只保存加密会话与元数据；
4. 一个 WHU 学号只能绑定一个 Luotopia 账户；一个 Luotopia 账户同一 provider 只保留一个绑定；
5. 可解绑、可过期、可审计。

### 7.2 数据表

```sql
CREATE TABLE user_linked_accounts (
  id                    uuid PRIMARY KEY,
  user_id               uuid NOT NULL,
  provider              text NOT NULL,          -- whu-cas / whu-zhlj / whu-gym
  subject               text NOT NULL,          -- 学号等机构内标识
  status                text NOT NULL CHECK (status IN ('linked','expired','revoked')),
  scopes                text[] NOT NULL,        -- timetable.read / score.read / classroom.read
  credential_ciphertext bytea,                  -- 与 6.2 的 vault 可合并存储
  credential_expires_at timestamptz,
  linked_at             timestamptz NOT NULL DEFAULT now(),
  last_verified_at      timestamptz,
  UNIQUE (provider, subject),
  UNIQUE (user_id, provider)
);

CREATE TABLE linked_account_events (
  id         bigserial PRIMARY KEY,
  user_id    uuid NOT NULL,
  provider   text NOT NULL,
  action     text NOT NULL,                     -- link / unlink / verify / expire / delete
  result     text NOT NULL,
  detail     jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
```

实现说明：线 B 的 vault（6.2）与绑定表可以合并为同一模块的两张表，`user_linked_accounts` 记录“绑定关系”，`openclaw_whu_sessions` 记录“当前会话密文”；也可以合并为一张表，用 `credential_ciphertext` 承载会话。二选一在 N1 拍板。

### 7.3 绑定流程

1. 设置 → 账户 → 已绑定账户 → “绑定武汉大学教务”；
2. 展示授权摘要：用途（课表、成绩、空闲教室、OpenClaw）、scope、有效期、可随时解绑；
3. 登录环节：
   - **形态 A（目标）**：App 打开服务端托管的登录页 `/auth/linked-accounts/whu/start`，服务端完成 CAS 登录并回调；
   - **形态 B（过渡，推荐先做）**：App 在本地完成 WHU 登录后，把会话加密上报（与 6.4 同一接口）；
   - 两种形态都不收集明文密码上传；
4. 服务端校验后写入绑定与 vault，触发一次同步（可选）；
5. App 显示“已绑定 · 学号（脱敏）· 上次同步时间”。

### 7.4 与线 A 的关系

- 线 A 的 `whu_auth` 本地登录**保持不变**；用户仍可只在 App 内登录 WHU 而不绑定 OpenClaw 授权；
- 账户统一（登录 UI 只保留 Luotopia 账户）作为独立步骤 N6 实施，不阻塞线 B；
- 在 N6 完成前，App 内可同时存在 Luotopia 账户与 WHU 本地登录，但线 B 的 token 必须关联到 Luotopia `user_id`（通过绑定或上报时的 JWT 认证）。

### 7.5 sender 映射与一次配对永久

channel 模式下不再有“设备配对”，改为两级绑定：

1. **Gateway ↔ Server（配置一次，长期）**
   - 在 Gateway 的 `channels.luotopia.channelToken` 填入 Server 生成的长期 channel token；
   - 整个 Gateway 与 Server 之间只有一个凭证，改配置即换；
   - 不需要逐设备、逐用户配置。

2. **Luotopia 用户 ↔ Gateway sender（首次授权一次，长期）**
   - 用户首次在 App 内开启“允许 OpenClaw 使用我的武大会话”时，Server 创建：
     - `openclaw_sender_links(user_id, sender = "luotopia:<user_id>", status = linked)`；
     - 会话键 `sessionKey = luotopia:<conversationId>`（由 channel 插件与 Server 对齐）；
   - 之后该用户的所有消息都带这个 sender，永久有效；
   - 解绑/关闭授权 → `status = revoked`，channel 拒绝该 sender，vault 删除。

3. **与飞书/QQ 的差异**
   - 飞书/QQ 的身份由平台提供（open_id/QQ 号）；
   - Luotopia 的 identity 由自身账户体系提供，因此 sender 由 Server 生成并保证唯一；
   - “配对”动作因此退化为一次授权确认，而不是设备审批。

### 7.6 解绑、过期与删除

- 解绑：`status = revoked`，清空凭据与 vault；停止线 B 访问；已导入数据（线 A）不受影响；
- 过期：`status = expired`，工具返回 `LOGIN_REQUIRED`，不自动重试登录；
- 主账户删除：级联删除绑定、vault、审计关联；
- 审计：绑定、解绑、重新认证、过期、删除均写 `linked_account_events`。

### 7.7 先例与设计依据

| 参照 | 采用的规则 |
| --- | --- |
| Auth0 / Okta Account Linking | 主账户 + `identities[]`；用户主动链接；链接前验证；删除主账户连带清理；禁止基于邮箱自动合并 |
| 开放银行 / Mint + Plaid | 外部账户是授权数据源而非登录方式；绑定前展示用途与 scope；同意看板；一键撤销；定期重新认证 |
| 超级课程表 / WakeUp 课程表 | 校园产品先例：主账户 + 教务系统绑定导入；验证了场景可行性，但其密码抓取形态不作为目标安全模型 |
| Connected Accounts UX | 状态徽章、权限说明、解绑二次确认、最后登录方式保护 |

### 7.8 验收

- 只使用 Luotopia 账户即可登录 App 基础功能（N6 后）；
- 绑定 WHU 后线 B 工具可用；未绑定/未授权时返回 `LOGIN_REQUIRED`；
- 同一学号无法绑定第二个 Luotopia 账户；
- 解绑后线 B 立即停止，线 A 不受影响；
- 删除主账户级联清理；
- 绑定、解绑、过期、重新认证均有审计。

---

## 8. 分步实施计划

约定：

- 线 A 的代码与数据在本计划中始终保持可运行；每步提交后线 A 必须回归；
- 线 B 每一步可独立回滚（关闭开关/删除路由/移除工具）；
- 提交信息沿用 `type(scope): ...` 中文；真机效果由用户验收。

### N0 安全基线与接口冻结（预计 2–3 天）

**目标**：明确 token 定义、白名单、scope、审计字段与授权文案，代码不改。

**交付物**

- 本文档 6.1/6.5 的配置项落为配置文件草案：域名白名单、响应上限、超时、审批规则；
- App 授权开关的文案与交互稿（“允许 OpenClaw 使用我的武大会话”，说明用途、期限、撤销方式）；
- 审计字段与脱敏规则确认；
- 与用户确认合规口径（学校对会话代持/代理访问的要求）。

**验收**：白名单与 scope 清单评审通过；无代码改动。

**回退**：不适用。

### N1 服务端 token vault、channel 模块与绑定元数据（预计 1 周）

**目标**：线 B 的服务端基础可读写、可撤销、可审计，channel 端点可用。

**服务端**

- 迁移：`openclaw_whu_sessions`、`openclaw_token_events`、`openclaw_tool_calls`、`user_linked_accounts`、`linked_account_events`、`openclaw_conversations`、`openclaw_messages`、`openclaw_sender_links`（按 6.2/6.16/7.2，可合并）；
- 用户 API：
  - `POST /openclaw/conversations`、`GET /openclaw/conversations`
  - `POST /openclaw/conversations/{id}/messages`、`GET /openclaw/conversations/{id}/messages`
  - `GET /openclaw/conversations/{id}/stream`（WS/SSE）
  - `POST /openclaw/whu-session`（JWT + device_id + 加密会话）
  - `DELETE /openclaw/whu-session`
  - `GET /openclaw/authorization`
- Channel API：
  - `GET /openclaw/channel/stream`（channel token 认证）
  - `POST /openclaw/channel/messages`（channel token 认证）
- 内部 API：
  - `GET /internal/openclaw/whu-session?user_id=`（服务间凭证）
  - `POST /internal/openclaw/sender-links`（首次授权建立映射）
- 加密：AES-GCM，密钥来自环境；单值覆盖；读取时判定过期；
- 消息队列：Redis Stream/List；无 Redis 时 DB 轮询（开发环境）；
- 审计写入；
- 单测：覆盖、过期、撤销、跨用户隔离、服务间鉴权、channel token 校验、sender 映射唯一。

**客户端**：无。

**验收**：接口可用；同一用户重复上报只保留最新；撤销后内部接口返回 `LOGIN_REQUIRED`；channel 端点能收发测试消息。

**回退**：删除路由与表；线 A 不受影响。

### N2 App 授权开关与会话上报（预计 3–5 天）

**目标**：用户可在 App 内一键授权/撤销，App 自动上报当前 WHU 会话。

**客户端**

- 设置 → AI/OpenClaw → “允许 OpenClaw 使用我的武大会话”开关（默认关闭）；
- 开关打开时：读取 `whu_auth` 当前会话 → 加密 → `POST /openclaw/whu-session`；会话刷新/重新登录时重新上报；
- 开关关闭 / 退出 WHU：调用 `DELETE`；
- 状态展示：已授权、剩余有效期、上次上报时间；
- 不影响 `whu_auth` 既有流程与线 A 页面。

**验收**：授权后服务端可见最新会话；关闭后立即不可用；线 A 登录/插件/校园页面行为不变。

**回退**：隐藏开关（默认关闭），删除上报调用。

### N3 Gateway 插件工程与 channel 插件（预计 1–2 周）

**目标**：Luotopia 作为 OpenClaw channel 可收发消息，接入形态与飞书/QQ bot 一致。

**Gateway 侧**

- 新建 `src/openclaw-plugin/`：`package.json`、`openclaw.plugin.json`、`tsconfig.json`、`src/index.ts`；
- manifest 声明 `contracts.channels: ["luotopia"]` 与工具契约（工具在 N4 注册）；
- `channel/client.ts` 连接 Server `/openclaw/channel/stream`（channel token）；
- 收到消息投递给 agent：`sender = luotopia:<user_id>`，`conversation = luotopia:<conversationId>`；
- agent 回复经 `channel/outbound.ts` 回传 `/openclaw/channel/messages`；
- 断线重连（指数退避）、`dmPolicy` allowlist、未知 sender 拒绝；
- Gateway 配置：`channels.luotopia`（baseUrl、channelToken、agentId）。

**验收**

- Gateway 启动后 channel 在线；
- App 发消息可到达 agent，回复可回传；
- 未映射 sender 被拒绝；
- 断开 Server 后自动重连；
- 与飞书/QQ channel 同时启用互不干扰。

**回退**：禁用插件或移除配置；线 A 不受影响。

### N4 服务端封装工具与工具暴露面（预计 1–2 周）

**目标**：能封装的校园能力由服务端实现，OpenClaw 直接调用；WHU 会话不离开服务端。

**服务端**

- 新增 `openclaw/tools/`：
  - 实现 4–6 个只读工具：`timetable_current`、`scores_list`、`classroom_search`、`notifications_list`、`weather_current`、`school_timetable_search_courses`；
  - 每个 handler 按 `user_id` 从 vault 取会话 → 调用上游 → 解析 → 返回结构化 JSON；
  - 分页（默认 20、最大 50）、错误码、限流；
- 暴露面（二选一，共用 handler）：
  - **MCP `/mcp`（推荐）**：工具名 `luotopia__<tool>`；
  - **内部 API + Gateway 薄转发**：`/internal/openclaw/tools/{name}`；
- 兜底 `whu_http`：默认 deny、不注册；仅在未封装页面需要时由管理员开启。

**Gateway 侧（若走薄转发）**

- `tools/register.ts` 注册封装工具薄壳（`luotopia_*`），每个工具调用内部 API；
- `tools/whu_http.ts` 兜底实现保留但默认不注册；
- `tools.allow` 只放开封装工具。

**验收**

- 模型可调用 `luotopia__timetable_current` 等工具，返回结构化课表/成绩/教室；
- 兜底工具未开启时 Gateway 无直接访问 WHU 的能力；
- 未授权用户返回 `LOGIN_REQUIRED`；
- WHU 会话不出现在 Gateway 日志/工具结果；
- 审计可见每次工具调用。

**回退**：关闭 MCP/工具注册；线 A 不受影响。

### N5 工具指示与只读场景验收（预计 3–5 天）

**目标**：模型能按指示完成常见校园查询。

**工作**

- 编写 skill/工具指示：课表、成绩、空闲教室、通知的端点与解析说明；
- 场景测试：
  - “今天下午有哪些空教室？”
  - “我这学期成绩怎么样？”
  - “帮我看看下周课表。”
- 校验：结果正确、无 token 泄露、失败时给出可操作提示（重新登录/重新授权）。

**验收**：上述场景在真机上由用户验收；工具调用卡片正常显示。

**回退**：回退指示文档；工具仍可用但需手动构造请求。

### N6 写操作与审批（可选，预计 1 周）

**目标**：经审批的写操作可执行（仅限明确允许的范围）。

**工作**

- `whu_http` 的 POST/PUT/DELETE 接入 OpenClaw 审批；
- 审批卡片展示方法、域名、路径、参数摘要、purpose；
- 白名单只放开非高风险接口（如事项备注类；具体清单在 N0 确认）；
- 支付、E 卡、选课/退课、评价提交默认禁止。

**验收**：写操作必须出现审批；拒绝后无副作用；审计完整。

**回退**：关闭写方法，只保留 GET。

### N7 账户统一 UI（可延后，预计 1–2 周）

**目标**：登录入口只保留 Luotopia 账户，WHU 登录降级为绑定入口。

**工作**

- 登录/注册页只保留 Luotopia 账户；
- `whu_auth` 入口改为“绑定武汉大学教务”（设置项）；
- 设置页分组：Luotopia 账户 / 已绑定账户 / 设备与安全；
- 绑定管理页：状态、学号脱敏、上次同步、解绑确认；
- 线 A 的本地执行与数据不变（仅入口位置变化）。

**验收**：仅 Luotopia 账户可完成登录；WHU 绑定/解绑可用；线 A 功能回归通过。

**回退**：恢复 WHU 登录入口。

### N8 线 A 回归与收尾（预计 2–3 天）

**目标**：确认双线改造对线 A 零影响。

**工作**

- 回归：插件打开/操作/数据、校园页面、备份导入导出、本地 WHU 登录；
- 关闭线 B 开关，对比改造前行为；
- 更新 `AGENTS.md` 与开发文档中与执行位置相关的描述（仅 `dev-docs/`，不改 `docs/`）；
- 记录 APK 体积与性能无回归。

**验收**：全部线 A 用例通过；线 B 开关关闭时行为一致。

### 依赖关系

```text
N0 → N1 → N2 → N3 → N4 → N5 → N6（可选）
        └→ N7（可延后）
N1 → N7（绑定表）
线 A 回归贯穿每一步；N8 收尾
```

- N2/N7 依赖 N1 的表与接口；
- N3（channel 插件）依赖 N1 的 channel 端点；
- N4（工具插件）依赖 N3 的插件工程与 N2 的上报链路；
- N5 依赖 N4 工具可用；
- N6 依赖 N4 与 Gateway 审批能力；
- N7 与线 A 账户入口相关，可与 N3–N6 并行但需回归；
- N8 收尾。

---

## 9. 安全与合规

### 9.1 威胁模型

| 威胁 | 场景 | 控制 |
| --- | --- | --- |
| token 泄露到模型 | 工具参数/结果包含会话 | 工具内部注入，token 不进模型上下文、不进工具结果 |
| token 泄露到日志 | 调试日志打印 cookie | 统一脱敏；禁止记录 CASTGC/JSESSIONID |
| 模型滥用写操作 | 提示注入诱导提交操作 | 默认只读；写操作审批；高风险接口禁止 |
| SSRF | 工具访问内网/元数据地址 | 域名白名单 + 私网/回环/IP 直连拒绝 |
| 跨用户使用 | 拿到他人 user_id | 内部接口服务间凭证 + 严格按 user_id 隔离 |
| 共享账号 | 多人共用一个 WHU 会话 | 唯一绑定约束 + 审计 + 异常提示 |
| 设备丢失 | 手机被他人使用 | 授权开关默认关闭；撤销入口；App 锁屏 |
| 上游风控/封禁 | 高频爬取触发学校限制 | 限速（每用户每分钟请求数）、只读优先、失败退避 |
| 合规风险 | 代持会话违反校规 | 用户知情授权、只读优先、可撤销、不存密码 |

### 9.2 token 安全

- 传输：App → 服务端使用 HTTPS；服务端内部接口仅内网/服务间凭证；
- 存储：AES-GCM 加密，密钥与数据库分离；
- 唯一：每用户仅最新一份；
- 期限：≤ 30 分钟或 CAS 剩余有效期；
- 撤销：删除即失效；Gateway 缓存 ≤ 60 秒；
- 最小暴露：工具只注入请求头，不回显、不记录。

### 9.3 工具安全

- 域名白名单只包含武大相关域；禁止任意 URL；
- 禁止私网、回环、链路本地、云元数据地址；
- 请求/响应大小限制、超时、并发限制；
- GET 默认可执行，写方法必须审批；
- 工具指示明确禁止登录尝试、支付、选课类操作。

### 9.4 隐私

- WHU 数据只进入 Gateway 的模型上下文用于回答，不写入第三方日志；
- 审计只记录元数据（host/path/status），不记录响应正文；
- 在授权页明确提示“OpenClaw 可读取你的课表/成绩等数据”；
- 提供一键撤销。

### 9.5 合规

- 上线前与用户确认学校对“会话代持/代理访问”的规定；
- 默认只读，写操作逐次审批；
- 不保存密码，不共享 token；
- 用户可随时撤销并删除会话。

### 9.6 与线 A 的隔离

- 线 B 的 token vault 与线 A 的 `whu_auth` 本地会话互不依赖；
- 撤销线 B 不影响线 A；
- 线 B 的审计与数据不进入 App 本地数据库。

---

## 10. 测试与验收

### 10.1 服务端

- vault：上报/覆盖/过期/撤销/跨用户隔离/加密存储；
- 内部接口：服务间鉴权、`LOGIN_REQUIRED`；
- 审计：字段完整、无敏感内容；
- 绑定：唯一约束、状态流转、级联删除。

### 10.2 客户端

- 授权开关：默认关闭、开启上报、关闭删除、状态展示；
- 会话刷新自动重新上报；
- 线 A 回归：插件、校园页面、备份、本地登录。

### 10.3 Gateway 工具

- 白名单命中/拒绝；
- 私网/回环/IP 直连拒绝；
- GET 执行、POST 审批；
- 超时与大小限制；
- token 不出现在工具输入/输出/日志。

### 10.4 真机验收（用户执行）

- 开启授权 → 在 AI 中查询课表/成绩/教室；
- 关闭授权 → 立即不可用；
- 重新登录 WHU → 新会话生效；
- 线 A 全部功能与改造前一致。

### 10.5 安全测试

- 尝试让模型输出 token：工具结果不含；
- 尝试访问非白名单地址：拒绝；
- 尝试写操作：审批出现；
- 抓包检查 App 上报内容：仅密文与元数据。

---

## 11. 风险与待决

### 11.1 风险

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| “最高 token”指代不明确 | 实现偏差 | N0 前确认：CAS cookie 集合 vs Luotopia JWT；默认前者 |
| 上游页面/接口变更 | 工具指示失效 | 指示文档可维护；工具只做透传，不硬编码解析 |
| 学校风控 | 账号受限 | 限速、只读优先、用户授权、失败退避 |
| 审批体验差 | 写操作不可用 | 只读优先；写操作按需开启 |
| 线 A 被误改 | 回归风险 | 不变量清单 + 每步回归 |
| 合规未确认 | 上线受阻 | N0 与用户确认口径 |

### 11.2 待决问题

1. “最高 token”精确指代：WHU CAS cookie 集合（默认）还是也包括 Luotopia JWT？
2. 工具暴露面：封装工具优先；MCP `/mcp`（推荐）与 Gateway 薄转发插件二选一，需在 N4 前拍板；兜底 `whu_http` 默认关闭；
3. 是否需要 `whu_browser`（无头浏览器）覆盖 JS 页面？
4. 写操作允许清单（N5）与审批策略；
5. N6 账户统一 UI 是否本期实施；
6. 学校合规口径与用户知情授权文案。

---

## 12. 附录

### 附录 A：token 流转时序

```text
用户                App                     Server                  Gateway               WHU
 |  开启授权          |                        |                       |                     |
 |------------------->|  读取 whu_auth 会话    |                       |                     |
 |                    |--- 加密上报 --------->|  vault 覆盖(单值)      |                     |
 |                    |                        |                       |                     |
 |  在 AI 中提问      |                        |                       |                     |
 |-----------------------------------------------------------> chat.send                     |
 |                    |                        |  <-- 内部取会话 ------|                     |
 |                    |                        |--- 解密会话 --------->|                     |
 |                    |                        |                       |--- 注入 Cookie ---->|
 |                    |                        |                       |<-- 业务数据 --------|
 |                    |                        |                       |  返回结果(不含 token)|
 |<----------------------------------------- 流式回答 + 工具卡片 ----------------------------|
 |  关闭授权          |                        |                       |                     |
 |------------------->|--- DELETE ------------>|  删除 vault           |                     |
```

### 附录 B：API 草案

```http
POST /openclaw/whu-session
Authorization: Bearer <luotopia-jwt>
Content-Type: application/json

{
  "device_id": "device-abc",
  "expires_at": "2026-12-08T12:30:00Z",
  "scopes": ["timetable.read", "score.read", "classroom.read"],
  "ciphertext": "<base64 AES-GCM>"
}
```

```http
DELETE /openclaw/whu-session
Authorization: Bearer <luotopia-jwt>
```

```http
GET /internal/openclaw/whu-session?user_id=<uuid>
X-Service-Token: <service-secret>
```

响应（仅内网）：

```json
{
  "user_id": "...",
  "scopes": ["timetable.read", "score.read"],
  "expires_at": "2026-12-08T12:30:00Z",
  "cookies": [{"name": "CASTGC", "value": "..."}]
}
```

**Channel 协议（Server ↔ Gateway 插件）**

订阅（Gateway 插件连接）：

```http
GET /openclaw/channel/stream
Authorization: Bearer <channel-token>
Accept: text/event-stream
```

用户消息事件（Server → 插件）：

```json
{
  "type": "message",
  "conversationId": "conv_123",
  "messageId": "msg_456",
  "userId": "user-uuid",
  "sender": "luotopia:user-uuid",
  "text": "帮我看看明天下午有没有空教室",
  "createdAt": "2026-12-08T10:00:00Z"
}
```

回复（插件 → Server）：

```json
{
  "type": "reply",
  "conversationId": "conv_123",
  "messageId": "msg_457",
  "runId": "run-789",
  "final": false,
  "delta": "正在查询空闲教室……"
}
```

工具卡片（插件 → Server）：

```json
{
  "type": "tool",
  "conversationId": "conv_123",
  "runId": "run-789",
  "toolCallId": "call-1",
  "name": "whu_http",
  "phase": "result",
  "isError": false
}
```

### 附录 C：工具指示示例

```text
目标：查询本学期成绩。

可用工具：whu_http（自动注入用户会话）。

步骤：
1. 使用 GET 访问教务成绩页（端点以工具指示中的清单为准）；
2. 若返回登录页，说明会话过期，提示用户回 App 重新登录并授权；
3. 解析课程、学分、成绩；
4. 按学期汇总后回答。

限制：只读；不要尝试其他域名；不要提交任何表单。
```

### 附录 D：审计字段

`openclaw_tool_calls`：`user_id`、`tool`、`method`、`host`、`path`、`status`、`error_code`、`duration_ms`、`created_at`。

不含：cookie、token、请求体、响应正文、query 中的敏感参数。

### 附录 E：主要文件改动清单

**服务端新增**

- `internal/modules/openclaw/`（channel、token_vault、session、tools、mcp、linked，见 6.16）
- `internal/database/migrations/openclaw/0001_openclaw_core.sql`
- `internal/database/migrations/account/0003_linked_accounts.sql`

**服务端修改**

- `cmd/server/main.go`：注册 openclaw 模块（用户面、channel 面、内部面）
- `internal/platform/config/config.go`：channel token、服务密钥、TTL、白名单

**App 新增**

- `lib/features/openclaw/data/openclaw_api.dart`
- `lib/features/openclaw/data/whu_session_reporter.dart`
- `lib/features/openclaw/domain/openclaw_authorization.dart`
- `lib/features/openclaw/application/openclaw_controller.dart`
- `lib/features/openclaw/presentation/openclaw_authorization_page.dart`
- `lib/features/openclaw/presentation/openclaw_chat_page.dart`（可选）

**App 修改**

- `features/whu_auth/`：新增只读 `currentSessionSnapshot()`（不改登录流程）
- `features/pages/settings/presentation/pages/settings_ai_page.dart`：OpenClaw 授权分组
- `app/router/app_router.dart`：新增授权页/聊天页路由（可选）

**Gateway（新增子项目）**

- `src/openclaw-plugin/package.json`
- `src/openclaw-plugin/openclaw.plugin.json`
- `src/openclaw-plugin/src/index.ts`
- `src/openclaw-plugin/src/channel/{client,inbound,outbound}.ts`
- `src/openclaw-plugin/src/session.ts`
- `src/openclaw-plugin/src/tools/{register,timetable,scores,classroom,whu_http,whu_browser,luotopia_api}.ts`
- 工具指示/skill 文档（N5）
- Gateway 配置：`channels.luotopia`、`tools.allow`

**线 A：无改动**（N7 除外，且仅账户入口）

### 附录 F：实施检查清单

**N0**

- [ ] token 定义与白名单确认
- [ ] 合规口径确认
- [ ] 授权文案评审

**N1**

- [ ] vault 单值覆盖与过期
- [ ] 内部接口服务间鉴权
- [ ] channel token 校验
- [ ] sender 映射唯一
- [ ] 加密与审计
- [ ] 跨用户隔离

**N2**

- [ ] 开关默认关闭
- [ ] 上报/撤销链路
- [ ] 线 A 回归

**N3**

- [ ] 插件工程可构建、可安装
- [ ] channel 收发消息
- [ ] 未映射 sender 拒绝
- [ ] 断线重连

**N4**

- [ ] 封装工具（课表/成绩/教室/通知/天气）可用
- [ ] 工具名 `luotopia__*` 与模型描述正确
- [ ] 兜底工具默认关闭
- [ ] token 不出现在任何输出

**N5**

- [ ] 课表/成绩/教室场景通过
- [ ] 工具卡片展示

**N6**

- [ ] 写操作审批
- [ ] 高风险接口禁用

**N7**

- [ ] Luotopia 账户唯一登录
- [ ] WHU 绑定入口
- [ ] 线 A 回归

**N8**

- [ ] 全量线 A 回归
- [ ] 关闭线 B 后行为一致

