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
   - OpenClaw 工作时，App 把**当前武大教务系统的唯一最高会话 token** 动态提供给 Gateway；
   - Gateway 侧工具使用该 token **直接按工具指示爬取武大教务/智慧珞珈、操作应用**，不要求服务端预先封装每个校园业务；
   - token 只存在于工具执行路径中：**不进入模型上下文、不写日志、不落盘持久化**；
   - 默认只读，写操作必须审批，支付类能力不提供。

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

- 已具备：Gateway WebSocket 协议 v4、设备配对、会话、工具事件（见 `openclaw-delegation-implementation.md` 5.1/6.x/10.x）；
- 已具备：工具注入的 MCP 通道与工具策略；
- 缺口：
  1. App 的 WHU 会话无法被 Gateway 使用；
  2. 没有“当前用户最新 WHU 会话”的托管与下发机制；
  3. Gateway 侧没有可直接使用的、带用户会话的 HTTP/浏览器工具；
  4. 没有面向模型的操作指示（skill/提示词）。

### 2.3 关键事实

- WHU 各系统（教务、智慧珞珈、场馆）均通过 CAS 会话授权；App 已持有可用会话；
- 服务端目前没有 WHU 业务实现，也没有 CAS 代持；
- OpenClaw 的工具执行发生在 Gateway 侧，不在 App；
- 因此线 B 的最小可行路径是：**App 提供会话 → 服务端短期托管 → Gateway 工具注入使用**。

---

## 3. 双线架构

### 3.1 组件图

```text
┌──────────────────────────────────────────────────────────────┐
│ Luotopia App                                                 │
│  线 A（不变）：QuickJS 插件、插件数据、校园页面、whu_auth     │
│  线 B 新增：OpenClaw 授权开关 + 当前 WHU 会话上报/撤销        │
└───────────────┬──────────────────────────────┬───────────────┘
                │ 线 A：直连 WHU / 既有 API      │ 线 B：加密上报 token（仅授权时）
                ▼                              ▼
      ┌──────────────────┐          ┌──────────────────────────┐
      │ WHU 教务/珞珈/场馆│          │ Luotopia Server           │
      │ （线 A 照旧访问） │          │  token vault（单值、加密）│
      └──────────────────┘          │  绑定元数据（user↔WHU）   │
                                    │  审计                     │
                                    └────────────┬─────────────┘
                                                 │ 内部取用（服务凭证）
                                                 ▼
                                    ┌──────────────────────────┐
                                    │ OpenClaw Gateway          │
                                    │  工具：whu_http / browser │
                                    │  注入用户会话，白名单     │
                                    │  按工具指示爬取/操作      │
                                    └────────────┬─────────────┘
                                                 │ 携带用户会话访问
                                                 ▼
                                    ┌──────────────────────────┐
                                    │ WHU 教务/珞珈/场馆        │
                                    └──────────────────────────┘
```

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
| D2 | 线 B 工具来源 | Gateway 侧工具（`whu_http`，可选 `whu_browser`） | 不把每个校园业务封装成服务端 API；由 Claw 按指示直接访问上游 |
| D3 | token 定义 | “最高 token”= App 当前有效的 WHU CAS 会话（cookie 集合）；如 Claw 需操作 Luotopia 应用，另行签发短期 scoped JWT | 不把用户密码交给任何一方；不把 Luotopia 长期 JWT 交给 Gateway |
| D4 | token 下发 | App → Luotopia Server token vault（加密、单值）→ Gateway 内部取用 | 不做 App 直连 Gateway 推送（需要协议扩展且难审计）；不让 token 进入工具参数/模型上下文 |
| D5 | 唯一性 | 每用户仅保留最新一份；新会话覆盖旧值；撤销即删除 | 不保留历史会话，避免“哪份 token 有效”歧义 |
| D6 | 读/写 | 默认只读（GET）；写操作（POST/PUT/PATCH/DELETE）需 OpenClaw 审批或策略显式放行 | 支付、E 卡、选课类禁止提供工具 |
| D7 | 授权入口 | App 内独立开关“允许 OpenClaw 使用我的武大会话”，默认关闭 | 不默认开启；不在安装时静默授权 |
| D8 | 日志 | token 不进日志、不进模型上下文、不进工具结果 | 工具结果只返回业务数据 |
| D9 | 账户 | Luotopia 账户唯一；WHU 为绑定项（第 7 章） | 双账户体系会让 token 归属与审计失去主体 |
| D10 | 与 openclaw 文档关系 | WS 协议、配对、会话、审批沿用；其 7.x 服务端封装路线由本文档替代 | 避免两套校园访问实现同时维护 |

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
  tool        text NOT NULL,                -- whu_http / whu_browser / luotopia_api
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

**方案 A（推荐，本方案采用）**

1. App → `POST /openclaw/whu-session`，body 为加密后的会话与元数据（device_id、expires_at、scopes），使用 Luotopia JWT 认证；
2. Gateway → `GET /internal/openclaw/whu-session?user_id=...`，使用服务间凭证（预共享密钥/mTLS），返回解密后的会话与 scope，仅限内部网络；
3. 工具使用后不缓存超过 60 秒；撤销后最长 60 秒内失效。

**方案 B（备选，不推荐）**

- App 通过 OpenClaw WS 自定义事件直接把会话推给 Gateway；
- 需要扩展协议并自定义插件，审计与撤销分散，暂不采用。

### 6.5 Gateway 侧工具

**`whu_http`（必需）**

```json
{
  "name": "whu_http",
  "description": "以当前用户的武大 CAS 会话访问白名单内的武大系统接口。默认只读 GET；写操作需要审批。",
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
- GET 默认可执行；POST 进入审批（6.7）。

**`whu_browser`（可选）**

- 无头浏览器 + 用户 cookie 注入，用于必须执行 JS 的页面；
- 同样受域名白名单与审批约束；
- 若 `whu_http` 已覆盖目标接口，不启用此项。

**`luotopia_api`（可选）**

- 使用短期 scoped JWT 调用 Luotopia 后端（日程、事项等）；
- scope 与操作白名单在网关配置，写操作审批；
- 不暴露用户长期 token。

### 6.6 工具指示（给模型的“操作手册”）

为每个目标系统提供工具指示（OpenClaw skill 或工具描述扩展）：

- 说明当前会话可访问的系统与域名；
- 列出常用端点、参数、分页方式、返回结构（课表、成绩、空闲教室、通知）；
- 说明只读与写操作的审批要求；
- 明确禁止事项：不访问非白名单域名、不尝试登录、不提交支付/选课类操作；
- 示例：

```text
查询当前用户本学期课表：
1. GET /jwgl/.../kbcx?xn=2026&xq=1（示例端点，以实际接口为准）
2. 解析返回的课程列表；
3. 结果以周次/星期/节次整理后回答。
只读，不需审批。
```

工具指示只描述方法与参数，不包含任何 token。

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

### 7.5 解绑、过期与删除

- 解绑：`status = revoked`，清空凭据与 vault；停止线 B 访问；已导入数据（线 A）不受影响；
- 过期：`status = expired`，工具返回 `LOGIN_REQUIRED`，不自动重试登录；
- 主账户删除：级联删除绑定、vault、审计关联；
- 审计：绑定、解绑、重新认证、过期、删除均写 `linked_account_events`。

### 7.6 先例与设计依据

| 参照 | 采用的规则 |
| --- | --- |
| Auth0 / Okta Account Linking | 主账户 + `identities[]`；用户主动链接；链接前验证；删除主账户连带清理；禁止基于邮箱自动合并 |
| 开放银行 / Mint + Plaid | 外部账户是授权数据源而非登录方式；绑定前展示用途与 scope；同意看板；一键撤销；定期重新认证 |
| 超级课程表 / WakeUp 课程表 | 校园产品先例：主账户 + 教务系统绑定导入；验证了场景可行性，但其密码抓取形态不作为目标安全模型 |
| Connected Accounts UX | 状态徽章、权限说明、解绑二次确认、最后登录方式保护 |

### 7.7 验收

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

### N1 服务端 token vault 与绑定元数据（预计 3–5 天）

**目标**：线 B 的服务端基础可读写、可撤销、可审计。

**服务端**

- 迁移：`openclaw_whu_sessions`、`openclaw_token_events`、`openclaw_tool_calls`、`user_linked_accounts`、`linked_account_events`（按 6.2/7.2，可合并）；
- 用户 API：
  - `POST /openclaw/whu-session`（JWT + device_id + 加密会话）
  - `DELETE /openclaw/whu-session`
  - `GET /openclaw/authorization`（当前授权状态、过期时间）
- 内部 API：`GET /internal/openclaw/whu-session?user_id=`（服务间凭证）；
- 加密：AES-GCM，密钥来自环境；单值覆盖；读取时判定过期；
- 审计写入；
- 单测：覆盖、过期、撤销、跨用户隔离、服务间鉴权。

**客户端**：无。

**验收**：接口可用；同一用户重复上报只保留最新；撤销后内部接口返回 `LOGIN_REQUIRED`。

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

### N3 Gateway `whu_http` 只读工具（预计 1 周）

**目标**：OpenClaw 可按工具指示读取 WHU 数据。

**Gateway 侧**

- 实现 `whu_http` 工具（插件或 MCP server 均可，推荐 Gateway 插件以便直接拿内部接口）：
  - 从 Luotopia 内部接口取当前用户会话；
  - 域名白名单校验、私网/回环拒绝；
  - 超时 15s、响应 1 MiB 上限；
  - GET 默认可执行；POST 进入审批（N5）；
  - 返回业务数据，不含 token；
- 工具描述与错误码（`LOGIN_REQUIRED`、`HOST_NOT_ALLOWED`、`TIMEOUT`、`UPSTREAM_ERROR`）。

**验收**

- 工具能读取课表/成绩/教室等只读接口（以实际可用接口为准）；
- 非白名单域名被拒绝；
- 未授权用户返回 `LOGIN_REQUIRED`；
- 审计可见每次调用（host/path/status）。

**回退**：关闭工具注册。

### N4 工具指示与只读场景验收（预计 3–5 天）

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

### N5 写操作与审批（可选，预计 1 周）

**目标**：经审批的写操作可执行（仅限明确允许的范围）。

**工作**

- `whu_http` 的 POST/PUT/DELETE 接入 OpenClaw 审批；
- 审批卡片展示方法、域名、路径、参数摘要、purpose；
- 白名单只放开非高风险接口（如事项备注类；具体清单在 N0 确认）；
- 支付、E 卡、选课/退课、评价提交默认禁止。

**验收**：写操作必须出现审批；拒绝后无副作用；审计完整。

**回退**：关闭写方法，只保留 GET。

### N6 账户统一 UI（可延后，预计 1–2 周）

**目标**：登录入口只保留 Luotopia 账户，WHU 登录降级为绑定入口。

**工作**

- 登录/注册页只保留 Luotopia 账户；
- `whu_auth` 入口改为“绑定武汉大学教务”（设置项）；
- 设置页分组：Luotopia 账户 / 已绑定账户 / 设备与安全；
- 绑定管理页：状态、学号脱敏、上次同步、解绑确认；
- 线 A 的本地执行与数据不变（仅入口位置变化）。

**验收**：仅 Luotopia 账户可完成登录；WHU 绑定/解绑可用；线 A 功能回归通过。

**回退**：恢复 WHU 登录入口。

### N7 线 A 回归与收尾（预计 2–3 天）

**目标**：确认双线改造对线 A 零影响。

**工作**

- 回归：插件打开/操作/数据、校园页面、备份导入导出、本地 WHU 登录；
- 关闭线 B 开关，对比改造前行为；
- 更新 `AGENTS.md` 与开发文档中与执行位置相关的描述（仅 `dev-docs/`，不改 `docs/`）；
- 记录 APK 体积与性能无回归。

**验收**：全部线 A 用例通过；线 B 开关关闭时行为一致。

### 依赖关系

```text
N0 → N1 → N2 → N3 → N4 → N5（可选）
                 └→ N6（可延后）
N1 → N6（绑定表）
线 A 回归贯穿每一步；N7 收尾
```

- N2/N6 依赖 N1 的表与接口；
- N3/N4 依赖 N2 的上报链路；
- N5 依赖 N3 工具与 openclaw 审批能力；
- N6 与线 A 账户入口相关，可与 N3–N5 并行但需回归。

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
2. Gateway 工具形态：OpenClaw 插件（推荐）还是 MCP server？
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

- `internal/modules/openclaw/token_vault/`（N1）
- `internal/modules/account/linked/`（N1，可与 vault 合并）
- `internal/database/migrations/openclaw/0001_token_vault.sql`
- `internal/database/migrations/account/0003_linked_accounts.sql`

**服务端修改**

- `cmd/server/main.go`：注册 vault 与内部接口
- `internal/platform/config/config.go`：服务密钥、TTL、白名单

**App 新增**

- `lib/features/openclaw/authorization/`（授权开关、上报、状态）
- OpenClaw 设置页（AI 设置内新增授权分组）

**App 修改**

- `features/whu_auth/`：暴露当前会话读取接口（只读，不改登录流程）
- `features/pages/settings/presentation/pages/settings_ai_page.dart`：授权入口

**Gateway**

- `whu_http` 工具插件（或 MCP server）
- 工具指示/skill 文档
- 工具策略与审批配置

**线 A：无改动**（N6 除外，且仅账户入口）

### 附录 F：实施检查清单

**N0**

- [ ] token 定义与白名单确认
- [ ] 合规口径确认
- [ ] 授权文案评审

**N1**

- [ ] vault 单值覆盖与过期
- [ ] 内部接口服务间鉴权
- [ ] 加密与审计
- [ ] 跨用户隔离

**N2**

- [ ] 开关默认关闭
- [ ] 上报/撤销链路
- [ ] 线 A 回归

**N3**

- [ ] 白名单与私网拒绝
- [ ] GET 只读可用
- [ ] token 不出现在任何输出

**N4**

- [ ] 课表/成绩/教室场景通过
- [ ] 工具卡片展示

**N5**

- [ ] 写操作审批
- [ ] 高风险接口禁用

**N6**

- [ ] Luotopia 账户唯一登录
- [ ] WHU 绑定入口
- [ ] 线 A 回归

**N7**

- [ ] 全量线 A 回归
- [ ] 关闭线 B 后行为一致

