# 插件功能服务端化与统一调用实施文档

> 状态：设计定稿，待实施
> 日期：2026-12-08
> 基线：`dev/chy`（工作区，含 `b818995` 之后的本地改动）
> 适用范围：`src/Luotopia-app`、`src/Luotopia-server`、`src/plugin`、`src/samples`
> 关联文档：`dev-docs/openclaw-delegation-implementation.md`（AI 委托与 MCP）；本文件是其前置工程

---

## 0. 摘要

把插件系统的执行面、数据面与分发面从 App 全部搬到服务端：

1. **执行**：插件 JS 不再在手机 QuickJS 中运行，统一在 Luotopia Server 的沙箱中执行；
2. **数据**：插件数据（storage）以服务端为权威，App 只保留只读缓存；
3. **分发**：插件市场与包管理由服务端托管，App 不再直连 Git 仓库；
4. **调用**：服务端建立统一 Tool Registry，同一份能力同时供 App（REST）、OpenClaw（MCP）与后续 SDK 调用；
5. **配对**：OpenClaw 设备采用一次配对永久有效的绑定方式（对标飞书/QQ 扫码登录体验），详见第 10 章。

分期按 **P（前置）→ M0–M9** 执行：P 为账户统一与 WHU 绑定预步骤，是后续服务端化的先决条件；M0–M4 完成后 App 不再执行任何插件脚本；M5–M6 补齐校园数据类插件；M7–M8 完成市场与统一调用层；M9 清理本地运行时。

> **预步骤定位**：第 8 章“账户统一与 WHU 绑定”不新增产品功能，它的唯一目的是让后续应用逻辑迁移到服务端后**有一个唯一、稳定的用户主体可以归属**。服务端的插件状态、插件数据、个人课表、AI 会话、审计与配额全部以 Luotopia `user_id` 为键；WHU 教务账户降级为该主体下的绑定授权项，不再承担登录身份。未完成 P 不进入 M0。

---

## 1. 目标与非目标

### 1.1 目标

1. 所有插件功能在服务端执行：App 端删除 `PluginEngine`/`PluginSession` 的本地 QuickJS 路径，仅保留 view JSON 渲染器、插件管理界面与离线缓存。
2. 插件数据服务端权威：storage 读写经服务端 API 落库，按 `user_id + plugin_id` 隔离，多设备一致。
3. 插件能力统一注册：服务端 Tool Registry 维护每个插件暴露的工具（名称、描述、入参 schema、只读/写入、是否需审批），REST、MCP、SDK 从同一注册表生成。
4. 保留现有插件包协议：`manifest.json` + `main.js` + `LICENSE.txt`、`schemaVersion/apiVersion = 1`、view JSON 节点类型不变，已有插件与测试可直接复用。
5. 原生校园功能（成绩、空闲教室、课评、场馆等）按同一注册表收敛为“原生插件/工具”，消除 App 直连实现。
6. OpenClaw 配对一次完成、永久有效，用户无需在 Gateway 侧反复批准。
7. 账户体系统一：唯一登录主体为 Luotopia 账户；WHU 教务账户作为其下的绑定授权项（linked account），这是全部服务端迁移能够生效的前置条件（第 8 章）。

### 1.2 非目标

- 不重写 view JSON 协议；不引入任意原生代码执行（只允许受控 JS 与声明式能力）。
- M0–M4 不实现 WHU CAS 服务端登录；个人课表先以“App 上传 JSON”方式服务端化（M5），CAS 服务端会话复用 `openclaw-delegation-implementation.md` 的 P2。
- 不做跨用户共享的插件数据；不做插件之间的数据互访。
- 不改变现有备份格式的对外语义（schema 1/2 可导入，见 7.2）。
- 不在本阶段实现 AI 聊天界面；MCP 暴露只做工具面。

---

## 2. 现状盘点

### 2.1 App 端插件架构（工作区实测）

| 组件 | 位置 | 职责 | 服务端化影响 |
| --- | --- | --- | --- |
| `PluginManifest` | `lib/features/plugins/domain/plugin_manifest.dart` | 校验 manifest、贡献与 config 契约 | 原样迁移为服务端校验规则 |
| `PluginPackage` | `lib/features/plugins/data/plugin_package.dart` | 包解析、digest、`.luoplugin` 加载 | 服务端包存储复用同一格式 |
| `PluginManager` | `lib/features/plugins/application/plugin_manager.dart` | 安装/启用/布局/配置/数据/备份 | 状态与数据迁服务端；布局保留本地缓存 |
| `PluginStore` | `lib/features/plugins/data/plugin_store.dart` | `state.json` 原子写入，64 MiB 上限 | 服务端改为数据库事务 |
| `PluginEngine` | `lib/features/plugins/runtime/plugin_engine.dart` | QuickJS isolate、桥协议、资源限制 | M9 删除；限制数值迁服务端执行器 |
| `PluginSession` | `lib/features/plugins/runtime/plugin_session.dart` | 生命周期、能力注入、权限校验 | 改造为 `RemotePluginSession` |
| `PluginHttpScope` | `lib/features/plugins/runtime/plugin_http.dart` | HTTPS 白名单、10s 超时、TLS pin | 服务端出网代理复用同一策略 |
| `PluginSchoolTimetable` | `lib/features/plugins/runtime/plugin_school_timetable.dart` | 读取个人课表（App 本地） | 依赖个人课表服务端化（M5） |
| 渲染器 | `plugin_page.dart`、`plugin_view_content.dart` | 渲染 view JSON、表单/按钮/列表 | 不改 |
| 市场 | `plugin_market_service.dart`、`plugin_market_page.dart` | 直读 Git `function-plugins/<id>/` | M7 改走服务端 API |

当前能力与限制（必须在新执行器中保持同等或更严）：

- 权限仅 3 种：`storage.self`、`network.https`、`schoolTimetable.read`；
- 桥 API：`storage.get/set/remove`、`http.request`、`schoolTimetable.listTimetables/getCourses`、`openView`、`log`（日志不含插件数据）；
- 单次调用：15 秒超时、宿主调用 ≤ 32 次、并发挂起 ≤ 16、参数 ≤ 256 KiB；
- 视图：≤ 100 节点、≤ 256 KiB；列表 ≤ 200 行；JSON 深度 ≤ 16；
- 数据：每插件 ≤ 1 MiB、总命名空间 ≤ 16、整体 ≤ 64 MiB；
- 执行平台：Android-only，其他平台返回 `UNSUPPORTED_RUNTIME`；
- 生命周期：`activate` → `render` → `onAction` → `deactivate`；`storage.set/remove` 只允许在 `onAction` 中调用。

### 2.2 功能清单与依赖矩阵

内置校园卡（`builtin_plugins.dart`，13 张 + 天气宽卡）：

| 功能 | 当前实现 | 数据/依赖 | 目标 |
| --- | --- | --- | --- |
| 课程表 | 原生页面 `/campus/timetable` | App 本地 | 保持原生，后续接服务端个人课表 |
| 自习预约 | 原生 WebView | App | 保持原生 |
| 图书借阅 | bundled JS `luotopia.library` | storage.self | 迁服务端（M4） |
| 运动场馆 | 原生页面 | App | 服务端化随校园 API（后续） |
| 珞珈 E 卡 | 原生 WebView | App | 保持原生 |
| E 卡付款码 | 原生 WebView | App | 保持原生 |
| 成绩 | 原生页面 | WHU 直连 | 服务端化随校园 API（后续） |
| 空闲教室 | 原生页面 | WHU 直连 | 服务端化随校园 API（后续） |
| 蹭课 | bundled JS `luotopia.audit-course` | 内置静态快照 | 迁服务端，改为查询全校课表（M6） |
| 全校课表 | 原生页面 | 服务端 `school_timetable` | 已服务端化 |
| 课程给分 | bundled JS `luotopia.grading` | storage.self | 迁服务端（M4） |
| 课程评价 | 原生页面 | 服务端 `course_review` | 已服务端化 |
| 学习资料共享 | bundled JS `luotopia.study-materials` | storage.self | 迁服务端（M4） |
| 天气与通知 | 内置宽卡 | pull 数据 | 保持 |
| 校园新闻 | bundled JS `luotopia.campus-news` | `news.whu.edu.cn` 出网 | 迁服务端（M6，服务端出网） |

附加插件（`src/samples/plugins`）：

| 插件 | 依赖 | 目标阶段 |
| --- | --- | --- |
| 校园记账 `org.openwhu.campus-ledger` | storage.self | M4 |
| 作业清单 `org.openwhu.homework-list` | storage.self + schoolTimetable.read | M6（依赖个人课表） |
| 今天吃什么 `org.openwhu.meal-picker` | storage.self | M4 |
| 番茄钟 `org.example.study-time` | storage.self | M4（注意状态含本地时间，服务端执行后以服务端时间为准） |
| 学习时长统计 `org.example.study-time` | 无 | M4 |
| 课表空档 `org.openwhu.timetable-free-time` | schoolTimetable.read | M6 |
| 我的教务课表 `org.example.school-timetable` | schoolTimetable.read | M6 |

### 2.3 服务端现状与可复用

- 入口：`src/Luotopia-server/cmd/server/main.go`，按模块 `registerX` 函数注册；
- 技术栈：Go 1.26.2、Gin 1.12、GORM 1.31 + Postgres、Redis（可选）、S3 兼容对象存储配置（`StorageConfig`）；
- 认证：`internal/modules/account/auth`，JWT access/refresh、验证码/密码/社交登录；`httpserver.AuthMiddleware` 提供 `user_id`；
- 同步：`internal/modules/push-and-pull/pull`，按 scope 聚合 `weather / notification / hot_update / sync / stats / school_timetable`，客户端传 `client_state`；
- 已有业务：`agenda-sync`（`/sync/changes` GET/POST，带 JWT）、`course_review`、`school_timetable`（公开读 + 无认证管理接口）、`notification`、`weather`、`hot_update`、`user-stats`；
- 迁移：`internal/database/migrations/<module>/NNNN_*.sql`，`cmd/migrate` 顺序全量执行（无版本表，需保持幂等或按空库部署）；
- **缺口**：无 JS 运行时；无插件模块；无个人课表服务端数据；无工具注册层；无插件市场服务端。

### 2.4 关键缺口与前置依赖

1. **个人课表在 App 本地**（drift + whu_auth），服务端只有全校课表。所有 `schoolTimetable.read` 插件与“课表空档/作业清单”都依赖它 → M5 必须先完成个人课表上传与查询 API。
2. **WHU 登录在 App**。若 M5 采用“App 上传已导入课表”，可先不做 CAS 服务端会话；若要求服务端主动拉取，则依赖 openclaw 文档 P2。
3. **插件数据在本地 `state.json`**。迁移必须幂等、可回滚，且兼容备份 schema 1/2。
4. **市场直连 Git 仓库**（`LUOTOPIA_PLUGIN_REPOSITORY`）。服务端化后 App 只信服务端目录与包。
5. **无统一工具面**。MCP 文档所需的 `luotopia__*` 工具需要服务端注册表，不能每个插件手写一遍。
6. **账户主体不唯一**。当前 App 同时存在 Luotopia 账户与 WHU 认证（`features/whu_auth`）两套登录态，服务端化后无法确定插件数据、个人课表与 AI 会话归属于谁。必须先完成第 8 章的账户统一预步骤。

---

## 3. 目标架构

### 3.1 组件图

```text
┌──────────────────────────────────────────────────────────────┐
│ Luotopia App（纯展示 + 本地缓存）                             │
│  - 插件卡片网格 / view JSON 渲染器（协议不变）                │
│  - 插件管理：安装、启停、配置、布局、备份入口                 │
│  - 本地缓存：插件状态、最近 view、数据（只读）                │
│  - 远程调用：GET /plugins/{id}/view、POST /plugins/{id}/action│
│  - 无 QuickJS、无插件脚本执行、无插件数据写本地               │
└──────────────────────────┬───────────────────────────────────┘
                           │ HTTPS + JWT（Luotopia 账号）
┌──────────────────────────▼───────────────────────────────────┐
│ Luotopia Server                                              │
│  ┌─────────────────────────────────────────────────────────┐ │
│  │ plugins 模块                                             │ │
│  │  - catalog：内置/市场/用户安装                            │ │
│  │  - state：启用、配置、布局、generation                    │ │
│  │  - data：user_id + plugin_id KV（服务端权威）             │ │
│  │  - executor：goja 沙箱 + 能力宿主 + view 校验             │ │
│  │  - market：包托管、校验、发布                            │ │
│  └─────────────────────────────────────────────────────────┘ │
│  ┌─────────────────────────────────────────────────────────┐ │
│  │ Tool Registry（统一能力面）                              │ │
│  │  - 每插件声明 tools（只读/写入/审批）                     │ │
│  │  - REST / MCP / SDK 同一来源                             │ │
│  └─────────────────────────────────────────────────────────┘ │
│  ┌─────────────────────────────────────────────────────────┐ │
│  │ 能力层                                                   │ │
│  │  - personal_timetable（个人课表）                         │ │
│  │  - school_timetable / course_review / agenda-sync（已有） │ │
│  │  - outbound proxy（插件 HTTPS 白名单）                    │ │
│  └─────────────────────────────────────────────────────────┘ │
│  Postgres（状态/数据/审计） + S3（插件包）                    │
└──────────────────────────┬───────────────────────────────────┘
                           │ MCP（Streamable HTTP）
┌──────────────────────────▼───────────────────────────────────┐
│ OpenClaw Gateway → 模型                                      │
│  工具名：luotopia__<tool>                                    │
└──────────────────────────────────────────────────────────────┘
```

### 3.2 典型数据流

1. **打开插件卡片**
   App `GET /plugins/{id}/view?viewId=main&locale=zh&theme=light`
   → 服务端加载用户状态、配置、插件脚本 → 沙箱执行 `activate` + `render`
   → 返回 `{generation, state, view}`（结构同现有 `PluginResult`）
   → App 渲染并写本地缓存。

2. **用户操作**
   App `POST /plugins/{id}/action`，body `{actionId, input, viewId, generation}`
   → 服务端校验 view/action 契约（复用 `PluginView.validateAction` 规则）
   → 沙箱执行 `onAction`，storage 写入落库（版本号递增）
   → 返回新 `{state, view, nextView?}`。

3. **AI 调用同一能力**
   模型调用 `luotopia__campus_ledger_add`（MCP）
   → Tool Registry 路由到同一插件的 `onAction`（或原生 handler）
   → 写入同一数据表 → 工具结果返回 Gateway。

4. **多设备同步**
   App 启动后 `pull` scope `plugins`，携带 `plugin_version`
   → 服务端返回自该版本以来的状态/数据变更与当前目录快照
   → App 更新本地缓存；只读离线可用，写入必须在线。

---

## 4. 关键决策

### 4.1 决策表

| # | 决策点 | 选择 | 不选与原因 |
| --- | --- | --- | --- |
| D1 | 服务端 JS 引擎 | **goja**（纯 Go，无 CGO） | 不选 quickjs-go：CGO 增加交叉编译与部署复杂度；不选 Node 子进程：多一套运行时与部署面。goja 已支持 async/await（2022 年合入）与可选链，现有插件语法可覆盖；用 `Interrupt` 做 CPU 超时 |
| D2 | 视图协议 | 保持 view JSON v1 原样 | 不改协议可复用 App 渲染器与全部插件测试；避免双协议并存 |
| D3 | 插件形态 | JS 插件（manifest + main.js）+ **原生插件**（Go handler，无脚本） | 不把核心校园功能硬塞进 JS：成绩/教室等需要结构化的服务端能力，Go 实现更稳；JS 只承载轻量交互插件 |
| D4 | 数据权威 | 服务端权威，App 只读缓存 | 不在 App 保留可写本地数据，避免双写冲突与多设备不一致 |
| D5 | 执行边界 | `render` 只读；`storage` 写入仅允许 `onAction` 或工具调用 | 与现有 App 端约束一致，防止渲染副作用 |
| D6 | 个人课表 | 服务端新增 `personal_timetable`，先支持 App 上传 JSON | 不阻塞在 CAS 服务端登录；上传方式可在 M5 先用，后续接 CAS |
| D7 | 市场 | 服务端镜像 Git 仓库并托管包下载 | App 不再直连 Git（`LUOTOPIA_PLUGIN_REPOSITORY` 迁服务端） |
| D8 | 布局状态 | 服务端保存，App 本地缓存 | 多设备一致；离线仍可渲染上次布局 |
| D9 | 备份兼容 | 服务端提供导入接口，接受现有 schema 1/2 | 不要求用户手动重建插件数据 |
| D10 | 已安装外部插件 | 服务端执行 + 服务端保存包 | App 卸载重装不再丢数据 |
| D11 | OpenClaw 配对 | setup code / 配对码一次完成，deviceToken 永久保存 | 不做每连接审批；不长期保存共享 operator token（见第 10 章） |
| D12 | 工具命名 | MCP 侧 `luotopia__<tool>`；服务端内部名不带前缀 | 与 openclaw 文档一致，避免网关侧改名 |
| D13 | 账户主体 | **Luotopia 账户是唯一登录主体**；WHU 教务账户为 `linked account`（provider = `whu-cas`），只做数据授权，不做登录 | 不保留双账户体系：服务端数据归属、审计、配额、MCP per-requester 都需要单一 user_id；双体系会让每个模块都要处理身份歧义 |
| D14 | 绑定实现 | 优先服务端 CAS / WebView 回调完成授权；绝不明文存储教务密码；过渡期允许 App 上传已导入会话 | 参照开放银行“授权而非代持密码”；超级课程表式“学号+密码抓取”仅作体验参考，不作为目标形态（见 8.2） |

### 4.2 goja 执行器约束

- 每个请求创建独立 `goja.Runtime`（或按插件池化，带 generation 失效），禁止跨用户复用；
- CPU：`vm.Interrupt` 在 500ms 触发（对齐 App 端 CPU 预算）；整体调用 15s 上限；
- 内存：goja 无硬上限，用三层控制——输入/输出各 256 KiB、view 校验、单次调用对象计数上限；进程级内存告警另行监控；
- 禁止暴露宿主对象：只注入 `__luo` 桥（与 App 端同构），插件拿不到 Go 反射；
- 随机性与时间：`Date.now()` 可用；番茄钟等依赖本地时间的插件以服务端时间为准（文档 2.2 已标注）；
- 每次执行前后校验脚本 digest，防止运行中替换。

---

## 5. 服务端设计

### 5.1 模块目录

```text
src/Luotopia-server/internal/modules/plugins/
├─ app/
│  ├─ service.go            # 目录、安装、启停、配置、布局
│  ├─ executor.go           # render/action 编排
│  ├─ data.go               # 用户数据读写与版本
│  ├─ backup.go             # 备份导入导出（schema 1/2）
│  └─ tools.go              # 工具注册与调用
├─ domain/
│  ├─ types.go              # 插件、状态、数据、工具模型
│  └─ validate.go           # manifest/view/action 校验（移植 App 规则）
├─ infra/
│  ├─ gorm_repository.go
│  ├─ package_store.go      # S3/本地包存储
│  └─ outbound.go           # HTTPS 白名单出网代理
├─ runtime/
│  ├─ js_engine.go          # goja 沙箱与桥协议
│  └─ bridge.js             # 与 App 端 _bridgeSource 同构的桥
├─ transport/
│  └─ http.go               # /plugins/* 路由
└─ market/
   ├─ service.go            # 仓库镜像、校验、发布
   └─ sync.go               # 定时/手动同步
```

挂载方式沿用 `main.go` 的 `registerPlugins(server, cfg, db, storage)`。

### 5.2 数据模型

迁移文件：`internal/database/migrations/plugins/0001_plugin_core.sql`。

```sql
-- 全局插件目录（内置 + 市场同步 + 用户上传后审核入库）
CREATE TABLE plugin_packages (
  id            text PRIMARY KEY,
  name          text NOT NULL,
  version       text NOT NULL,
  source        text NOT NULL CHECK (source IN ('system','market','external')),
  manifest      jsonb NOT NULL,
  script        text,
  digest        text NOT NULL,
  license       text,
  enabled       boolean NOT NULL DEFAULT true,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

-- 用户安装/启用/布局
CREATE TABLE user_plugin_states (
  user_id       uuid NOT NULL,
  plugin_id     text NOT NULL,
  enabled       boolean NOT NULL DEFAULT true,
  hidden        boolean NOT NULL DEFAULT false,
  config        jsonb NOT NULL DEFAULT '{}'::jsonb,
  presentation  jsonb NOT NULL DEFAULT '{}'::jsonb,
  ordering      int,
  generation    int NOT NULL DEFAULT 0,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, plugin_id)
);

-- 插件数据 KV（替代 state.json 的 data）
CREATE TABLE user_plugin_data (
  user_id       uuid NOT NULL,
  plugin_id     text NOT NULL,
  key           text NOT NULL,
  value         jsonb NOT NULL,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, plugin_id, key)
);

-- 变更流（增量同步）
CREATE TABLE user_plugin_changes (
  user_id       uuid NOT NULL,
  version       bigint NOT NULL,
  plugin_id     text NOT NULL,
  key           text,
  value         jsonb,
  deleted       boolean NOT NULL DEFAULT false,
  created_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, version)
);

CREATE TABLE user_plugin_versions (
  user_id       uuid PRIMARY KEY,
  version       bigint NOT NULL DEFAULT 0,
  updated_at    timestamptz NOT NULL DEFAULT now()
);

-- 工具调用审计
CREATE TABLE plugin_tool_calls (
  id            bigserial PRIMARY KEY,
  user_id       uuid,
  plugin_id     text NOT NULL,
  tool          text NOT NULL,
  status        text NOT NULL,
  error_code    text,
  duration_ms   int NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now()
);
```

约束与限制（服务端强制）：

- 每用户插件命名空间 ≤ 16（活动 + 保留）；
- 每插件数据 ≤ 1 MiB（按 `jsonb` 字节长度校验）；
- 单 key ≤ 128 字符、值深度 ≤ 16；
- 用户状态、数据写入全部走事务并递增 `user_plugin_versions.version`；
- `user_plugin_changes` 保留最近 30 天或 10 万条，超出归档。

### 5.3 HTTP API

用户面（全部 JWT，`AuthMiddleware` 注入 `user_id`）：

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/plugins` | 目录 + 用户状态（替代本地 `PluginManager.list()`） |
| GET | `/plugins/{id}` | 详情（manifest、配置、数据摘要） |
| POST | `/plugins/install` | 上传 `.luoplugin` 或 market id；校验权限并记录授权 |
| POST | `/plugins/{id}/enable` | 启用/停用 body `{enabled}` |
| POST | `/plugins/{id}/uninstall` | `{deleteData}` |
| POST | `/plugins/{id}/restore` | 恢复内置可选插件 |
| PUT | `/plugins/{id}/config` | 校验后写配置 |
| PUT | `/plugins/{id}/presentation` | 标题/图标/颜色/位置 |
| PUT | `/plugins/order` | 排序（campusCard） |
| GET | `/plugins/{id}/view` | 执行 render，返回 `{generation, state, view}` |
| POST | `/plugins/{id}/action` | 执行 onAction，返回新 view |
| GET | `/plugins/{id}/data` | 读取数据（管理/调试） |
| GET | `/plugins/backup` | 导出（schema 2） |
| POST | `/plugins/restore` | 导入（schema 1/2，幂等） |
| GET | `/plugins/market` | 市场目录 |
| GET | `/plugins/market/{id}/package` | 下载包（服务端校验后） |

错误码沿用现有 `plugin_error` 语义并加服务端错误：

| code | 含义 |
| --- | --- |
| `PLUGIN_NOT_FOUND` / `PLUGIN_DISABLED` / `CONTRIBUTION_HIDDEN` | 不存在/停用/隐藏 |
| `PERMISSION_DENIED` | 权限未授予或能力越权 |
| `INVALID_VIEW` / `INVALID_INPUT` | 视图/入参不合法 |
| `RESOURCE_LIMIT_EXCEEDED` | 超限（大小、数量、并发） |
| `EXECUTION_TIMEOUT` | 沙箱超时 |
| `MEMORY_LIMIT_EXCEEDED` | 沙箱内存超限 |
| `REVISION_CONFLICT` | 布局/状态版本冲突 |
| `LOGIN_REQUIRED` | 未登录或 token 失效 |
| `UNSUPPORTED_RUNTIME` | 服务端引擎未启用该插件类型 |

兼容说明：`view`/`action` 返回结构与 App 现有 `PluginResult` 完全一致，App 端只需替换传输层。

### 5.4 执行器

```text
请求 → 鉴权 → 加载用户状态/配置/脚本 → 校验 digest/generation
     → 创建 goja Runtime → 注入 __luo 桥
     → 执行 activate（仅首次）/render 或 onAction
     → 校验返回值（复用 domain.View 规则）
     → 写数据变更（如为 action）→ 返回
```

关键点：

1. **桥协议与 App 端 `_bridgeSource` 同构**：`storage.get/set/remove`、`http.request`、`schoolTimetable.listTimetables/getCourses`、`openView`、`log`；方法名、参数、错误码保持一致，插件零改动。
2. **能力实现**：
   - `storage` → `user_plugin_data`；`set/remove` 仅允许在 `onAction`（或工具调用）中；
   - `http.request` → 服务端出网代理：仅 HTTPS、域名精确白名单（来自 manifest `networkHosts`）、禁私网/回环/元数据地址、10s 超时、响应 ≤ 1 MiB；
   - `schoolTimetable` → `personal_timetable` 模块；未绑定 WHU 或会话过期时返回 `LOGIN_REQUIRED`（见 8.5）；
   - `openView` → 返回 `nextView` 字段，App 端跳转逻辑不变。
3. **资源限制**：CPU 500ms 中断、调用 15s、宿主调用 32 次、挂起 16、参数/结果 256 KiB、view 100 节点；每用户每分钟 render/action 60 次、每个插件 30 次（令牌桶，Redis 可选，降级为进程内）。
4. **隔离**：每请求独立 Runtime；用户态、脚本、数据不跨请求共享；`generation` 变更（启停/更新/配置变更）使旧会话失效。
5. **语言与时间**：`locale/theme` 来自请求，`Date` 使用服务端 UTC，插件如需本地日期由 App 在 context 中传 `timezone`（新增可选字段，兼容现有插件忽略）。

### 5.5 同步协议（pull 扩展）

`pull` 新增 scope `plugins`，`PullClientState` 增加 `plugin_version`：

```json
{
  "scopes": ["plugins"],
  "client_state": {"plugin_version": 42}
}
```

响应新增块：

```json
{
  "plugins": {
    "changed": true,
    "version": 57,
    "states": [
      {"plugin_id": "luotopia.campus-ledger", "enabled": true, "hidden": false,
       "config": {"budget": 1500}, "presentation": {}, "ordering": 3, "generation": 2}
    ],
    "changes": [
      {"version": 43, "plugin_id": "luotopia.campus-ledger", "key": "expenses.2026-12",
       "value": [...], "deleted": false}
    ]
  }
}
```

规则：

- 首次同步（`plugin_version = 0`）返回全量 states + 数据快照；
- 增量返回 `changes`，App 按 `version` 顺序应用，重复应用幂等；
- 服务端数据永久权威；App 本地缓存仅用于离线渲染；
- 没有 `plugins` scope 的旧客户端不受影响（向后兼容）。

### 5.6 工具注册与统一调用

Tool Registry 结构：

```go
type Tool struct {
    Name        string          // 不带 luotopia__ 前缀
    Description string
    InputSchema json.RawMessage
    ReadOnly    bool
    Destructive bool
    RequireAuth bool
    Handler     ToolHandler     // 原生实现或插件 action 路由
}
```

来源分两类：

1. **原生插件/系统工具**：Go 实现，如 `score_list`、`classroom_search`、`personal_timetable_get`；
2. **JS 插件工具**：manifest 新增可选字段：

```json
{
  "tools": [
    {
      "name": "campus_ledger_add",
      "description": "记一笔支出。写入用户插件数据。",
      "inputSchema": {"type": "object", "properties": {"amount": {"type": "number"}}, "required": ["amount"]},
      "action": "save",
      "readOnly": false
    }
  ]
}
```

服务端把 `action` 映射到该插件的 `onAction`（工具调用上下文不带 UI 表单校验，只校验 actionId 与 input schema）。`schemaVersion/apiVersion` 保持 1，`tools` 为可选字段，未声明工具的插件不进入 MCP。

暴露面：

- REST：`/tools`（列表）、`/tools/{name}`（调用），仅服务端内部/管理员可用；
- MCP：`luotopia__<name>`，经 Streamable HTTP（见 openclaw 文档 7.x）；
- SDK：由 Registry 生成 OpenAPI 与 Dart 客户端（M8）。

权限与审批：

- `ReadOnly` 工具默认允许；写工具要求 `RequireAuth` 且可标记 `Destructive`（交给 OpenClaw 审批）；
- 敏感工具族（成绩、订单、评价正文）默认不注册到 MCP，按 openclaw 文档 5.4 的工具策略显式开启；
- 工具调用同样写 `plugin_tool_calls` 审计（不含完整结果与敏感内容）。

### 5.7 市场与包管理

- 服务端定时（或手动）同步 `LUOTOPIA_PLUGIN_REPOSITORY` 的 `function-plugins/<id>/`：拉取 `manifest.json`、`main.js`、`LICENSE.txt`，校验大小（64 KiB / 2 MiB / 1 MiB）与 digest；
- 同步结果写入 `plugin_packages`，包体存 S3（`StorageConfig`），无 S3 时存数据库 BYTEA（开发环境）；
- App `GET /plugins/market` 获取目录（含版本、digest、说明）；安装时服务端下发包并校验 digest；
- 用户上传的外部包走 `POST /plugins/install`：服务端校验 manifest、权限、大小、digest 后入库；默认仅本人可见（`source = external`），管理员可提升为市场包；
- 发布流程：仓库合并 → 同步任务 → 目录可见；服务端保留旧版本 digest 供回滚。

### 5.8 安全

服务端执行用户脚本等于把代码执行面搬到服务器，控制要求高于 App：

1. **沙箱**：goja Runtime 无宿主对象、无文件/进程/网络原生绑定；仅桥能力；CPU/时间/大小限制；每请求隔离；
2. **出网**：只允许 manifest 白名单 HTTPS 域名；禁 IP 直连、私网、`.local`、云元数据；TLS 校验不可关闭；
3. **数据**：按 `user_id` 隔离；插件只能访问自己的 `plugin_id` 命名空间；管理接口不提供跨用户查询；
4. **审计**：工具调用、安装、权限变更写审计；日志脱敏（Authorization、cookie、插件输入内容不落日志）；
5. **供应链**：市场包 digest 校验、来源固定、LICENSE 必填；用户上传包默认不共享；
6. **限流**：按用户 + 插件维度；执行并发按用户限 4（对齐 App 端 `_active >= 4`）；
7. **升级**：执行器版本变更需回归 `src/samples/bundled-plugins/test.mjs` 与全部插件 golden 用例。

---

## 6. 客户端改造

### 6.1 职责变化

| 能力 | 现在 | 之后 |
| --- | --- | --- |
| 插件脚本执行 | App QuickJS（Android-only） | 服务端 goja |
| 插件数据 | `state.json`（可写） | 服务端 DB（权威）；App 只读缓存 |
| 插件状态（启用/配置/布局） | 本地 `state.json`（可写） | 服务端（权威）；App 缓存 + 乐观更新 |
| 市场 | App 直连 Git | 服务端 API |
| 依赖检查/权限授权 | 本地解析 manifest | 服务端返回待授权清单，App 展示确认 |
| 渲染 | view JSON | 不变 |
| 备份/恢复 | 本地导出/导入 `state.json` 快照 | 服务端导出/导入；App 仅提供入口 |

### 6.2 PluginManager 拆分

保留 `PluginManager` 作为**展示与缓存层**，删除写路径，增加远程同步：

- `load()`：先读本地缓存（drift 或精简后的 `state.json` 只读快照），随后异步 `GET /plugins` + `pull(plugins)` 刷新；
- `entries(campusCard)`、`isVisible`、`redirectNative`、`contribution` 逻辑保留（纯展示）；
- `install/uninstall/setEnabled/updateConfig/reorder/...` 改为调用服务端 API，成功后应用返回快照；
- `storageGet/storageWrite` 删除（由 `RemotePluginSession` 经服务端完成）；
- `exportBackup/restoreBackup` 改为服务端接口封装；
- 保留 `revision/generation` 语义，服务端返回的 `generation` 用于防止旧页面误操作。

本地缓存建议新增 drift 表（`shared/data/database/app_database.dart`，schema 13）：

```dart
class PluginStateCacheRows extends Table {
  TextColumn get pluginId => text()();
  TextColumn get stateJson => text()();   // enabled/hidden/config/presentation/ordering/generation
  DateTimeColumn get syncedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {pluginId};
}

class PluginDataCacheRows extends Table {
  TextColumn get pluginId => text()();
  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get version => integer()();
  @override
  Set<Column> get primaryKey => {pluginId, key};
}
```

### 6.3 RemotePluginSession

新增 `lib/features/plugins/runtime/remote_plugin_session.dart`，接口与现有 `PluginSession` 对齐：

```dart
class RemotePluginSession {
  Future<PluginResult> open();                       // GET /plugins/{id}/view
  Future<PluginResult> action(String id, Map input); // POST /plugins/{id}/action
  String? nextView;
  void dispose();
}
```

`PluginPage` 只替换会话类型；`PluginResult/PluginView/PluginViewContent` 全部复用。错误映射：HTTP 错误体 → `PluginException(code, message)`，保持现有展示与 `UNSUPPORTED_RUNTIME` 语义（服务端未启用时返回同名错误）。

### 6.4 渲染器与页面

- `plugin_page.dart`、`plugin_view_content.dart`、`plugin_detail_page.dart`、`campus_plugin_layout.dart` 不改协议；
- 卡片网格数据源改为 `manager.entries(campusCard)`（缓存），拖拽排序调用 `PUT /plugins/order`；
- 插件详情/管理页增加“数据保存在账号”的提示与“从本机导入历史数据”入口（M4 一次性）；
- 市场页改为服务端目录与下载；错误态区分“离线/服务端不可用/未登录”。

### 6.5 离线行为

- 离线：可展示缓存卡片与最近一次 view（只读），操作按钮禁用并提示“需要联网”；
- 重连：自动 `pull(plugins)` 合并；本地缓存只为展示，不产生写冲突；
- 未登录：插件目录不可用，校园页展示内置入口与“登录后使用插件”提示（决策见 7.4）。

### 6.6 移除本地执行

M9 执行：

- 删除 `runtime/plugin_engine.dart`、`plugin_session.dart`（含 `_bridgeSource`）、`plugin_school_timetable.dart`（能力改服务端）；
- 删除 `flutter_qjs_next` 依赖与 `src/plugin/flutter_qjs_next` 相关接入（是否保留仓库内插件工程另行确认）；
- 删除 `assets/system_plugins/*.luoplugin`（内置插件改由服务端目录提供；若保留离线内置，可保留 asset 但仅用于展示，不执行）；
- 删除本地 `state.json` 写路径与 `plugin_store.dart`（保留只读迁移工具一个版本）。

---

## 7. 数据迁移

### 7.1 本地 `state.json` → 服务端

提供一次性导入接口 `POST /plugins/restore`（复用备份格式）：

- 输入：现有 `exportBackup()` 结果（schema 2）或旧 schema 1；
- 转换：
  - `layout.disabled/removedSystem/hidden/order/presentation/config` → `user_plugin_states`；
  - `data` / `systemData` → `user_plugin_data`（按插件 id 分区）；
  - `packages`（外部插件摘要）→ 用户安装记录；重新下载包由服务端市场完成；
- 幂等：同一份备份重复导入结果一致（按插件 id 覆盖，保留 `generation` 递增）；
- 冲突：服务端已有数据时，导入以备份为准并提示；提供 dry-run 返回差异。

App 端入口：设置 → 数据更新与备份 → “导入本机插件数据”（M4 上线，M9 前保留）。

### 7.2 备份 schema 兼容

- 服务端 `GET /plugins/backup` 导出 schema 2（字段结构与现有 `exportBackup` 一致）；
- 兼容 schema 1：`data` 中 `luotopia.*` 归入 `systemData`（与现有 `_validatedBackup` 逻辑一致）；
- 大小：≤ 18 MiB（现有校验上限）；导入超限返回 `RESOURCE_LIMIT_EXCEEDED`；
- 导出内容不含用户凭据、token、日志。

### 7.3 外部插件

- 备份中 `packages` 只记录 id/version/digest/source；
- 服务端恢复时：市场包按 digest 从市场取回；无法取回的标记 `UPDATE_FAILED` 并在响应中列出，不阻塞其余插件；
- 用户上传包（`source = external` 且非市场）需重新上传，界面给出清单。

### 7.4 未登录用户策略

两个选项：

1. **要求登录**（推荐）：插件功能属于账号能力；未登录时校园页显示内置原生卡与登录引导。实现简单、数据一致；
2. **设备匿名账户**：首次启动生成设备 ID，服务端匿名账号承载数据；后续绑定正式账号时合并。实现复杂、跨设备差。

本文档按选项 1 编写，并依赖第 8 章的账户统一：登录主体唯一为 Luotopia 账户，WHU 教务是绑定项而不是登录方式。若改选 2，需在 M1 增加匿名账号与合并接口，并重新评估绑定表的主键设计。

---

## 8. 账户统一与 WHU 绑定（预步骤）

> **定位：预步骤，不是功能交付。** 本章的唯一目的是让后续“应用逻辑迁移到服务端”能够生效：服务端必须有一个唯一、稳定的用户主体，插件状态、插件数据、个人课表、AI 会话、审计与配额才有归属。WHU 教务系统账户从“另一套登录身份”降级为这个主体下的**绑定授权项**（linked account），只提供数据访问，不承担登录。未完成本章不进入 M0。

### 8.1 目标与原则

1. **唯一身份**：登录、会话、数据归属、积分/配额全部以 Luotopia `user_id` 为准；
2. **绑定即授权**：绑定要明确用途（课表/成绩/教室/场馆）、scope、期限，可随时解绑；
3. **不存密码**：服务端只保存加密后的 CAS 会话/票据与元数据，绝不明文存储教务密码；
4. **显式绑定**：由用户主动发起，绑定前必须实际登录成功；不基于邮箱、学号或昵称自动合并账户；
5. **唯一绑定**：一个 WHU 学号只能绑定一个 Luotopia 账户；一个 Luotopia 账户在同一 provider 下只保留一个绑定；
6. **可解绑、可过期、可审计**：解绑、CAS 失效、主账户删除都有明确语义与审计记录。

### 8.2 先例与设计依据

本设计不是新发明，商业软件里有成熟参照，取三者之长：

| 参照 | 采用的规则 |
| --- | --- |
| **Auth0 / Okta Account Linking** | 主账户 + `identities[]`；用户主动链接；链接时对两个身份都做认证；只链接已验证身份；删除主账户连带清理链接；禁止基于邮箱自动合并（防账号接管） |
| **开放银行 / Mint + Plaid 账户聚合** | 外部账户是主账户下的授权数据源，不是登录方式；绑定前展示用途与 scope；同意看板；一键撤销；定期重新认证；只读优先 |
| **超级课程表 / WakeUp 课程表（校园产品先例）** | 主账户为手机号/第三方登录，教务系统作为“导入数据源”绑定（选学校 → 学号 + 教务密码 → 导入）；可重复刷新、支持 SSO/扫码替代。该形态验证了校园场景可行性，但其“密码抓取”只作为体验参考，不作为目标安全模型 |
| **Connected Accounts UX 模式** | 每个 provider 一行：图标、状态徽章（未绑定/已绑定/需重新认证）、同步时间；解绑二次确认；保留最后一种可用登录方式 |

### 8.3 账户模型与数据表

```sql
CREATE TABLE user_linked_accounts (
  id                    uuid PRIMARY KEY,
  user_id               uuid NOT NULL,
  provider              text NOT NULL,          -- whu-cas / whu-zhlj / whu-gym
  subject               text NOT NULL,          -- 学号等机构内标识
  status                text NOT NULL CHECK (status IN ('linked','expired','revoked')),
  scopes                text[] NOT NULL,        -- timetable.read / score.read / classroom.read / gym.read
  credential_ciphertext bytea,                  -- CAS 会话/票据，AES-GCM
  credential_expires_at timestamptz,
  linked_at             timestamptz NOT NULL DEFAULT now(),
  last_verified_at      timestamptz,
  UNIQUE (provider, subject),                   -- 一个学号只能绑定一个 Luotopia 账户
  UNIQUE (user_id, provider)                    -- 每个 provider 每用户只保留一个绑定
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

说明：

- `provider` 预留 `whu-cas`（教务）、`whu-zhlj`（智慧珞珈）、`whu-gym`（场馆），首个实现只做 `whu-cas`；
- 凭据加密密钥来自环境/Secret Manager，与数据库分离；解绑时清空 `credential_ciphertext`；
- App 现有 `features/whu_auth` 的本地 CAS cookie 在绑定成功后清除（或保留为只读缓存并标记“已迁移”），不再作为服务端数据来源。

### 8.4 绑定流程

1. 设置 → 账户 → 已绑定账户 → “绑定武汉大学教务”；
2. 展示授权摘要：用途（课表、成绩、空闲教室）、scope、有效期、可随时解绑；
3. 登录环节（按优先级）：
   - **A. 服务端托管登录/回调**（目标形态）：App 打开服务端 `/auth/linked-accounts/whu/start`，服务端完成 CAS 登录并接收回调，App 只负责展示 WebView；
   - **B. App 上传已导入会话**（过渡形态）：App 在本地完成 WHU 登录后，把会话票据加密上传到 `POST /auth/linked-accounts/whu/session`；
   - 不采用“App 收集学号密码明文上传”的形态；
4. 服务端验证登录成功 → 写入 `user_linked_accounts`（`status = linked`）→ 触发一次课表/成绩同步（可选）；
5. App 显示“已绑定 · 学号（脱敏）· 上次同步时间”，提供“立即同步”“解除绑定”。

失败与冲突：

- 登录取消/失败：不写入绑定；
- 已存在同 provider 绑定：提示“替换”或先解绑；
- 学号已被其他 Luotopia 账户绑定：拒绝，并提示联系管理员（防止共享账号）。

### 8.5 解绑、过期与删除

- **解绑**：`status = revoked`，清空凭据，停止同步；已导入数据默认保留展示并标注“已解绑，不再更新”，用户可选择删除；
- **过期**：CAS 会话失效 → `status = expired`；校园能力返回 `LOGIN_REQUIRED`，提示重新认证，不自动重试登录；
- **主账户删除**：级联删除绑定、凭据、个人课表、插件数据（与数据删除政策一致）；
- **审计**：绑定、解绑、重新认证、过期、删除全部写 `linked_account_events`，日志脱敏。

### 8.6 服务端设计

- 模块：`internal/modules/account/linked/`（app/domain/infra/transport），并入 `registerAuth`；
- API（全部要求 JWT）：

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/auth/linked-accounts` | 列表：provider、subject（脱敏）、status、scopes、linked_at、last_verified_at |
| POST | `/auth/linked-accounts/whu/start` | 发起绑定，返回登录 URL/state（形态 A） |
| GET | `/auth/linked-accounts/whu/callback` | CAS 回调，服务端捕获会话（形态 A） |
| POST | `/auth/linked-accounts/whu/session` | 上传已导入会话（形态 B，过渡） |
| POST | `/auth/linked-accounts/{provider}/verify` | 重新认证/刷新会话 |
| DELETE | `/auth/linked-accounts/{provider}` | 解绑 |

- 校园能力模块（M5 个人课表、后续成绩/教室/场馆）只按 `user_id` 查询绑定与凭据，**不接收前端直接传入的 WHU 凭据**；
- 与 `openclaw-delegation-implementation.md` 7.6 的 WHU 会话合并为同一模块，避免两套 CAS 实现。

### 8.7 App 端改造

- 登录/注册只保留 Luotopia 账户入口；
- `features/whu_auth` 从“账户登录”改为“绑定/导入”入口，视觉与文案降级为设置项；
- 设置页账户分组：**Luotopia 账户** / **已绑定账户（武汉大学教务）** / **设备与安全**；
- 绑定管理页：状态徽章、学号脱敏、上次同步时间、立即同步、解绑二次确认（说明“解绑后将停止更新课表/成绩”）；
- 最后登录方式保护：主账户至少保留手机/邮箱/密码一种可用方式（Luotopia 账户天然满足）；
- 离线：绑定状态可缓存展示，绑定/解绑操作需联网。

### 8.8 与后续阶段的依赖（为什么必须前置）

| 阶段 | 依赖点 |
| --- | --- |
| M1 插件数据面 | 插件状态与数据按 `user_id` 落库；双账户体系下无法确定归属 |
| M5 个人课表 | 个人课表以“绑定”为凭据单元与同步主体 |
| M6 校园类插件 | 蹭课/课表空档/作业清单依赖绑定后的个人课表 |
| M8 工具注册与 MCP | per-requester 身份、敏感工具授权以 Luotopia user_id 为准 |
| openclaw 文档 P2/P4 | CAS 服务端会话与 per-requester OAuth 复用本模块 |

依赖关系：`P → M0 → …`；P 未完成时，M1/M5/M6/M8 均不得开工。

### 8.9 验收

- 只用 Luotopia 账户即可登录并使用 App 基础功能，WHU 登录不再是独立入口；
- 绑定 WHU 后课表/成绩同步可用；未绑定时相关能力返回 `LOGIN_REQUIRED`；
- 同一学号无法绑定第二个 Luotopia 账户；同一账户重复绑定被拦截；
- 解绑后停止同步，已导入数据保留展示并标注；
- 删除主账户级联清理绑定与数据；
- 绑定、解绑、过期、重新认证均有审计事件；
- 本地不保存 WHU 密码，服务端凭据为密文。

### 8.10 风险

| 风险 | 缓解 |
| --- | --- |
| 学校合规：服务端代持 CAS 会话可能违反校规 | 只读 scope、可撤销、不存密码、逐次授权说明；上线前与用户确认合规口径 |
| CAS 协议变更/反爬导致会话频繁失效 | `expired` 状态 + 重新认证入口，不自动重试 |
| 账号共享/串号 | `UNIQUE(provider, subject)` + 审计 + 异常提示 |
| 绑定实现选型未定（形态 A/B） | M5 前拍板；A 为目标，B 为过渡，二者 API 兼容 |

---

## 9. 分步实施计划

> 以下全部以第 8 章预步骤（账户统一与 WHU 绑定）完成为前提；P 未完成时不进入 M0。

约定：

- 每步结束必须可运行、可回退；提交信息沿用 `type(scope): ...` 中文；
- “验收”均含服务端单测/集成与 App 端手测；真机效果由用户验收，不做自动截图；
- 每步列出主要改动文件，未列出的配套改动以实际为准。

### M0 服务端插件骨架（预计 3–5 天）

**目标**：`/plugins` 路由可访问，目录与状态可读写，内置插件目录来自服务端。

**服务端**

- 新增 `internal/modules/plugins/`（domain/app/infra/transport 最小实现）；
- 迁移 `plugins/0001_plugin_core.sql`（5.2 中 `plugin_packages`、`user_plugin_states`）；
- `registerPlugins` 挂载到 `main.go`；
- 内置插件清单：把 `builtin_plugins.dart` 的 13 张卡 + bundled 5 个 manifest 落为 `source = system` 目录数据（启动时 upsert）；
- API：`GET /plugins`、`GET /plugins/{id}`、`PUT /plugins/{id}/config`、`POST /plugins/{id}/enable`；
- 单测：目录排序、用户状态隔离、manifest 校验复用。

**客户端**

- 新增 `PluginRemoteApi`（HTTP 封装，JWT 由现有账户 token 提供）；
- `PluginManager.load()` 增加远程刷新（feature flag `plugins.remoteCatalog`）；
- 本地缓存沿用现有 `state.json`（只读展示）。

**验收**

- 登录后 `GET /plugins` 返回 13 张卡与 5 个 bundled 插件；
- 停用/启用某插件后重启 App 生效（服务端状态）；
- 两个账号互不可见对方的启停状态。

**回退**：关闭 flag，App 走旧本地逻辑；服务端模块可整体移除。

### M1 插件数据面与同步（预计 1 周）

**目标**：插件数据服务端权威，pull 可增量同步，备份导入导出可用。

**服务端**

- 表：`user_plugin_data`、`user_plugin_changes`、`user_plugin_versions`；
- 数据 API：`GET /plugins/{id}/data`、`POST /plugins/restore`、`GET /plugins/backup`；
- 容量限制：1 MiB/插件、16 命名空间、key 规则；事务内递增版本；
- pull 扩展：scope `plugins` + `plugin_version`（5.5）；
- 单测：幂等导入、版本递增、跨用户隔离、容量上限。

**客户端**

- drift 新增 `PluginStateCacheRows`、`PluginDataCacheRows`（schema 13）；
- `PluginManager` 远程状态合并 + 缓存写入；
- 备份页接入服务端导出/导入。

**验收**

- 设备 A 停用/配置修改，设备 B pull 后一致（可先用两个测试账号验证）；
- 导入本地 `state.json` 后服务端数据完整；
- 超过 1 MiB 写入被拒绝且不影响已有数据。

**回退**：保留本地 `state.json` 写路径（双写仅在 dev flag 下）；pull 不带 plugins scope。

### M2 服务端执行器（预计 1–2 周）

**目标**：服务端可执行 bundled 5 个插件与 samples 轻量插件，输出与 App 端一致。

**服务端**

- `runtime/js_engine.go`：goja 运行时、`__luo` 桥（与 App 端同构）、CPU/时间/大小限制；
- `app/executor.go`：`GET /plugins/{id}/view`、`POST /plugins/{id}/action`；
- `domain/validate.go`：移植 `PluginView`/`PluginResult`/action 校验；
- 能力：storage（DB）、http（出网代理）、schoolTimetable（M5 前返回 `LOGIN_REQUIRED`）、openView；
- golden 测试：对每个插件跑 `render` 与 1–2 个 `onAction`，与 App 端现有测试用例对齐（`src/samples/bundled-plugins/test.mjs` 的断言迁移）；
- 资源限制测试：死循环触发 `EXECUTION_TIMEOUT`、超大返回触发 `RESOURCE_LIMIT_EXCEEDED`。

**客户端**

- 新增 `RemotePluginSession`，`PluginPage` 按 flag `plugins.remoteExec` 选择本地/远程。

**验收**

- 同一账号下，`/workspace` 调用 `GET /plugins/luotopia.campus-ledger/view` 返回与 App 本地渲染一致的节点；
- `action` 写入后 `/plugins/{id}/data` 可见；重复 action 幂等（按 generation 与 actionId）；
- 恶意脚本（死循环、超大输出、未授权 http）被限制。

**回退**：flag 关闭，保留本地 QuickJS「仅 Android」路径。

### M3 App 远程渲染灰度（预计 3–5 天）

**目标**：Android 默认走服务端执行；关闭本地 QuickJS。

**客户端**

- `PluginPage` 默认 `RemotePluginSession`；
- 错误/离线态 UI：需要联网、重新登录、插件已停用；
- 移除 Android-only 限制（远程执行全平台可用，包括桌面/网页版 Flutter）。

**验收**

- Android 真机：打开全部 bundled 插件与 samples，功能与 M2 前一致；
- Windows/桌面调试构建可打开插件（此前 `UNSUPPORTED_RUNTIME` 的行为消失）；
- 断网时卡片可见、操作禁用。

**回退**：切换 flag 回本地执行。

### M4 轻量插件数据迁移（预计 1 周）

**目标**：无校园依赖的插件全部服务端化，历史数据可导入。

**范围**：图书馆、课程给分、学习资料、校园记账、餐品选择器、番茄钟、学习时长。

**工作**

- 逐个插件核对：manifest 的 `tools` 声明（可选）、view 渲染、action 幂等；
- 本机数据导入：用户点击“导入本机插件数据” → 读 `state.json` → `POST /plugins/restore`；
- 迁移对比：导入前后卡片展示一致；关键数据抽样核对；
- 服务端关闭这些插件的本地执行路径（App 端仅远程）。

**验收**

- 7 个插件在真机可用；导入后数据完整；
- 卸载重装 App 后数据仍在（服务端）；
- 服务端升级插件版本后 `generation` 变更，旧会话失效。

**回退**：保留本地 `state.json` 快照；关闭远程 flag 可恢复本地执行（数据以本地为准）。

### M5 个人课表服务端化（预计 2–3 周）

**目标**：`schoolTimetable.*` 能力在服务端可用。

**前置**：第 8 章（P）账户统一与 WHU 绑定完成；个人课表来源按 8.4 的绑定形态 A/B 选择（A 服务端托管登录、B App 上传会话），两者 API 兼容。未绑定用户调用个人课表接口返回 `LOGIN_REQUIRED`。

**服务端**

- 新模块 `internal/modules/campus/personal_timetable/`：
  - 表 `user_timetables(user_id, term, payload jsonb, version, updated_at)`；
  - API：`PUT /campus/personal-timetable`（上传/覆盖）、`GET /campus/personal-timetable`、`GET /campus/personal-timetable/version`；
  - 版本号用于缓存失效；
- `plugins` 执行器接入：`schoolTimetable.listTimetables` 返回用户课表列表，`getCourses` 返回课程；无数据返回 `LOGIN_REQUIRED` 语义错误；
- 单测：隔离、版本、空数据。

**客户端**

- 课表导入成功后（现有教务导入流程）上传结果到服务端；
- 收到 401/版本变更时提示重新上传；
- 开关：设置中“课表同步到账号”。

**验收**

- 导入课表后，服务端 `GET /campus/personal-timetable` 可见；
- `schoolTimetable.read` 插件在服务端执行可读取；
- 两个账号课表互不可见。

**回退**：关闭上传开关；插件 `schoolTimetable` 能力回退为 `LOGIN_REQUIRED`。

### M6 校园类插件迁移（预计 2 周）

**目标**：蹭课、校园新闻、我的教务课表、课表空档、作业清单全部服务端执行。

**工作**

- 蹭课：从内置静态快照改为查询 `school_timetable`（服务端已有全校课表模块），参数（学期/星期/节次/教师）与服务端 API 对齐；
- 校园新闻：服务端出网代理抓取 `news.whu.edu.cn`（白名单 + 缓存 10 分钟），插件改调服务端能力或改为原生插件；
- 我的教务课表/课表空档：基于 M5 个人课表；
- 作业清单：`schoolTimetable.read` + storage，课程选择来自个人课表；
- 每个插件补充 `tools` 声明（如 `campus_news_list`、`timetable_free_time`），为 M8 做准备。

**验收**

- 5 个插件真机可用，结果与迁移前一致；
- 蹭课数据来自服务端全校课表（版本变化后可刷新）；
- 校园新闻在服务端出网，App 无直接外网请求。

**回退**：按插件逐个回退到 bundled 版本（仍走服务端执行，逻辑回旧）。

### M7 市场服务端化与外部插件（预计 1–2 周）

**目标**：插件市场完全由服务端托管；外部插件可上传、安装、执行。

**服务端**

- `market/service.go` + `sync.go`：仓库镜像（`function-plugins/<id>/`）、包校验、S3/DB 存储；
- API：`GET /plugins/market`、`GET /plugins/market/{id}/package`、`POST /plugins/install`（上传）；
- 管理接口（仅管理员）：同步触发、下架、提升为市场包；
- 审计：安装、权限授予记录。

**客户端**

- 市场页改服务端目录；安装流程：下载 → 展示权限 → 用户确认 → 服务端登记授权；
- 删除直连 Git 与 `LUOTOPIA_PLUGIN_REPOSITORY` 客户端读取；
- 外部插件卸载保留数据（服务端 sealed 语义沿用 `uninstall(deleteData)`）。

**验收**

- 市场安装/更新/卸载全流程可用；
- 上传自定义 `.luoplugin` 可安装并在服务端执行；
- 未声明权限或 digest 不符的包被拒绝。

**回退**：市场页切回本地 Git 读取（flag），外部插件禁用。

### M8 统一调用层：Tool Registry + MCP + SDK（预计 2 周）

**目标**：插件与原生校园能力同一份工具定义，供 MCP/SDK 调用。

**服务端**

- `app/tools.go`：Registry、原生工具注册（weather、notification、course_review、school_timetable、personal_timetable 等）、JS 插件工具注册；
- manifest `tools` 校验与加载；
- REST：`GET /tools`、`POST /tools/{name}`（内部）；
- MCP：实现 openclaw 文档 7.2 的 `/mcp`（Streamable HTTP），工具名 `luotopia__<name>`；
- 工具策略元数据：`readOnly`、`destructive`、`requireAuth`、敏感族标记；
- 审计与限流（复用 5.8）；
- 工具 schema golden 测试（附录 D 清单）。

**客户端**

- 无界面改动；M7 前不依赖。

**验收**

- `openclaw mcp doctor luotopia --probe` 列出工具；
- 模型可调用 `luotopia__campus_news_list` 与 `luotopia__campus_ledger_add`（后者需审批）；
- 未在策略中的工具模型不可见（openclaw 文档 5.4）。

**回退**：MCP 端点可整体关闭（配置开关），REST 不受影响。

### M9 清理本地执行（预计 1 周）

**目标**：删除 QuickJS 与本地插件写路径，完成收口。

**工作**

- 删除 `plugin_engine.dart`、`plugin_session.dart`、`plugin_school_timetable.dart`、`plugin_store.dart` 写路径与 `assets/system_plugins/*.luoplugin`（若保留离线展示另议）；
- 移除 `flutter_qjs_next` 依赖与 `src/plugin/flutter_qjs_next` 接入；
- `state.json` 迁移工具保留一个版本后删除；
- 更新 `AGENTS.md`/开发文档中关于 QuickJS 的描述（注意项目约束：不改 `docs/`，只改 `dev-docs/` 与代码注释）；
- 回归：全量插件真机、备份导入导出、跨设备同步。

**验收**

- 代码中无 `flutter_qjs_next` 引用、无本地脚本执行入口；
- 安装包体积下降（记录前后 APK 大小）；
- 全部插件功能正常。

**回退**：保留 `flutter_qjs_next` 子模块与旧代码在 git 历史；发布分支可回滚。

### 依赖关系

```text
P → M0 → M1 → M2 → M3 → M4
                └→ M5 → M6
P ──────────────→ M5
M1 → M7
M2/M5 → M8
M3/M4 → M9
```

- **P（账户统一与 WHU 绑定）是全部后续阶段的前置**：没有唯一 `user_id` 主体，M1 数据面无法落库；
- M5 可与 M4 并行，但两条线都依赖 P；
- M7 依赖 M1 数据面与 M2 执行器；
- M8 依赖 M2 执行器与 M5 个人课表（原生工具）；
- M9 必须在 M4 与 M6 完成后执行。

---

## 10. 配对与设备绑定（一次配对永久）

> 本章改写在 `openclaw-delegation-implementation.md` 5.1/6.3 的配对部分，替代“每次连接需 Gateway 审批、1008 关闭后手动重连”的旧设计。

### 10.1 体验目标

对标飞书/QQ 的设备绑定：用户**只做一次**配对动作（输入配对码或扫码），之后任意时间打开 App 都直接连接，不再需要在 Gateway 侧执行 `devices approve`，也不需要重复输入 token。

### 10.2 技术流程（按优先级）

**方案 A：setup code 一次配对（首选）**

依据 OpenClaw 官方 auth 文档：内置 setup-code bootstrap 会在 `hello-ok.auth.deviceToken` 中直接返回该设备的长期令牌，这正是“一次配对、永久有效”的官方通道。

1. 用户在 Gateway 上生成配对码（如 `openclaw devices setup` / 管理界面展示二维码），有效期一次性；
2. App 连接设置页输入 Gateway URL + 配对码（或扫码）；
3. App 生成 Ed25519 设备身份（`deviceId = sha256(publicKey)`），签名 `connect.challenge`（`signedAt` 取 challenge 的 `ts`，签名载荷用 v3，`platform/deviceFamily` 一并绑定）；
4. `connect` 请求以配对码作为 `auth.token`（或 `auth.bootstrapToken`，按 Gateway 版本文档）发送；
5. Gateway 接受后返回 `hello-ok.auth.deviceToken`；
6. App 将 `deviceToken` 与 `hello-ok.auth.scopes` 存入 `flutter_secure_storage`，key 使用 `gatewayUrl + deviceId + role`（官方按 device + role 签发，可按 client 维度隔离）；
7. 配对码立即失效；之后连接只发 `auth.token = deviceToken`，**永久有效**，无需再批准。

**方案 B：首次审批一次（兼容回退）**

若所用 Gateway 版本不提供 setup code：

1. App 首次 `connect` 收到 `NOT_PAIRED`，响应带 `details.code = "PAIRING_REQUIRED"`、`details.waitForResolution = true`、`details.requestId`、`details.deviceId`；
2. App **保持 socket 打开**，展示“请在 Gateway 上批准设备（requestId …）”，监听 `device.pair.resolved` 事件；
3. 用户在 Gateway 执行一次 `openclaw devices approve <requestId>`；
4. App 收到 `device.pair.resolved`（`decision = approved`）后连接继续，`hello-ok.auth.deviceToken` 落盘；
5. 之后同方案 A 第 6–7 步，**永久有效**。

> 注意：不要在收到 `NOT_PAIRED` 后关闭 socket 再轮询重连；官方语义是同一 socket 上等待 `device.pair.resolved`，收到后 Gateway 才关闭该连接。

### 10.3 持久化与撤销

- 保存内容：`deviceToken`、`scopes`、`gatewayUrl`、`deviceId`、`role`、`signedAt`（诊断用）；
- 私钥只存本机 secure storage，永不上传；
- 设置页提供“解除绑定”：删除本地 token 与私钥，提示用户可在 Gateway 执行 `openclaw devices remove <deviceId>`；
- 换机/重装：重新走一次方案 A 或 B；旧设备凭据由用户在 Gateway 撤销；
- token 失效（`AUTH_TOKEN_MISMATCH`）时不自动降级为共享 token，提示重新配对。

### 10.4 连接状态机

```text
disconnected
  → connecting（建立 WS）
  → waitingChallenge（等待 connect.challenge，15s 超时）
  → authenticating（发送 connect）
      ├─ 成功 → connected
      ├─ PAIRING_REQUIRED → pairingRequired（保持 socket，等待 device.pair.resolved）
      └─ 认证失败 → failed（提示重新配对/检查 token）
  → reconnecting（意外断开，指数退避 1s/2s/5s/10s/30s）
```

- `pairingRequired` 不自动重连、不发起新请求；
- 已绑定设备断线走 `reconnecting`，重连后按 openclaw 文档 5.1 的恢复顺序（`sessions.subscribe`、`chat.history` 对账）。

### 10.5 错误与提示

| 场景 | 提示 |
| --- | --- |
| 配对码无效/过期 | “配对码无效或已过期，请在 Gateway 重新生成” |
| 等待批准 | 显示 requestId 与 `openclaw devices approve <id>` 命令 |
| 设备被拒绝/过期 | “配对被拒绝，请重试” |
| token 失效 | “设备凭据已失效，请重新配对” |
| 协议不匹配（1002） | “Gateway 版本不兼容，请升级客户端或 Gateway” |
| 网络不可达 | 保留已填 URL，允许手动重试 |

### 10.6 与 Gateway 版本的兼容

- 启动时读取 `hello-ok.protocol` 与 `auth.scopes`，与本地能力比对；
- 配对流程优先探测 setup code 支持：连接设置页提供“扫码/配对码”与“高级：手动审批”两种入口；
- 客户端记录 `gatewayVersion`，配对成功后写入诊断信息，便于问题排查；
- 升级 Gateway 前回归：配对、重连、工具事件、审批事件四项。

---

## 11. 测试与验收

### 11.1 服务端

- `plugins/domain`：manifest/view/action 校验与 App 端规则一致的 golden 用例（从现有 Dart 测试移植）；
- `plugins/app`：目录、启停、配置、排序、备份导入导出、容量限制、跨用户隔离；
- `plugins/runtime`：桥协议、资源限制（死循环/超大输出/未授权能力）、异步插件（async/await）、Date 行为；
- `plugins/market`：包校验、digest 不一致拒绝、镜像同步幂等；
- `tools`：schema golden、只读/写入标记、审计与限流；
- `mcp`：官方 Go SDK client 连 httptest server，验证 `tools/list`、`tools/call`、错误结构（与 openclaw 文档 7.9 一致）。

### 11.2 客户端

- `remote_plugin_session_test.dart`：HTTP 映射、错误码、generation 失效、离线禁用；
- `plugin_manager_test.dart`：远程状态合并、缓存读写、revision 冲突；
- `plugin_backup_test.dart`：服务端备份/恢复流程；
- Widget：插件页加载/错误/离线三态；市场页未登录/离线。

### 11.3 真机验收（用户执行）

- 配对：第一次配对一次完成，重启 App 直接连接；
- 插件：全部 bundled + samples 打开、操作、数据持久；
- 导入：本机旧数据导入后展示一致；
- 多设备：两台设备同账号数据一致；
- 离线：断网只读、恢复后自动同步；
- 卸载重装：数据仍在。

### 11.4 安全验收

- 恶意插件：`while(true)`、`fetch` 未授权域名、读取他人数据、超大返回、脚本内访问宿主对象，全部被拒绝；
- 日志不含 token/cookie/插件敏感数据；
- 服务端出网代理拒绝私网、回环、云元数据地址；
- 备份导出不含凭据。

---

## 12. 风险与待决

### 12.1 风险

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| goja 与 QuickJS 语义差异 | 个别插件行为变化 | M2 golden 用例覆盖全部插件；差异插件改为原生 Go 实现 |
| 服务端执行成为攻击面 | 服务器被滥用 | 沙箱限制、出网白名单、限流、审计（5.8） |
| 个人课表上依赖 | M6 延期 | M5 先做上传方案；CAS 服务端登录后置 |
| 多设备同步冲突 | 数据覆盖 | 服务端权威 + 版本号；App 不产生写冲突 |
| 离线能力下降 | 体验退化 | 只读缓存 + 明确提示；后续可加“离线草稿” |
| 迁移丢数据 | 用户投诉 | 幂等导入 + dry-run + 本地快照保留一个版本 |
| 市场供应链 | 恶意包 | digest 校验、来源固定、默认不共享用户上传包 |
| 服务端成本 | 调用量大 | 限流、缓存、按用户配额 |
| 账户绑定合规 | 代持 CAS 会话可能违反校规 | 只读 scope、可撤销、不存密码；上线前确认合规口径（第 8 章） |
| 绑定实现反复 | M5 受阻 | 形态 A/B API 兼容；先 B 后 A，不阻塞 M0–M4 |

### 12.2 待决问题

1. 未登录用户：已按第 8 章确定为“要求 Luotopia 登录”；若未来支持匿名，需重新评估 `user_linked_accounts` 的主键与合并策略；
2. WHU 绑定形态：先做 App 上传会话（形态 B）还是直接做服务端托管登录/回调（形态 A），需在 M5 前拍板（8.4）；
3. 一个 Luotopia 账户是否允许绑定多个 WHU 学号：当前 `UNIQUE(user_id, provider)` 禁止，如需支持需调整唯一约束；
4. 番茄钟等依赖本地时间的插件，服务端时间与用户时区如何处理（5.4 已给出 timezone 方案，需确认）；
5. 内置 bundled 插件是否继续放在 App assets 作为离线展示，还是完全由服务端下发（M9，原第 4 条）；
6. 用户上传外部插件是否允许在共享服务端执行，还是仅限自建实例；
7. 插件市场仓库由谁维护、发布审核流程；
8. M8 之前是否先只做 REST 工具面，MCP 随 openclaw 文档 P1 一起上线（推荐：M8 即做，因为成本集中在注册表）。

---

## 13. 附录

### 附录 A：manifest `tools` 扩展示例

```json
{
  "schemaVersion": 1,
  "apiVersion": 1,
  "id": "org.openwhu.campus-ledger",
  "name": "校园记账",
  "version": "1.1.0",
  "entry": "main.js",
  "permissions": ["storage.self"],
  "networkHosts": [],
  "views": ["main"],
  "contributions": [
    {"id": "ledger", "slot": "campusCard", "title": "校园记账", "icon": "chart",
     "viewId": "main", "allowedViews": ["main"], "size": "small", "color": "green"}
  ],
  "config": [
    {"key": "budget", "type": "number", "label": "每月预算（元）", "default": 1500, "min": 0, "max": 1000000}
  ],
  "tools": [
    {
      "name": "campus_ledger_add",
      "description": "记一笔支出，写入用户记账数据。",
      "inputSchema": {
        "type": "object",
        "properties": {
          "amount": {"type": "number", "minimum": 0},
          "category": {"type": "string"},
          "note": {"type": "string", "maxLength": 80}
        },
        "required": ["amount"]
      },
      "action": "save",
      "readOnly": false,
      "destructive": false
    },
    {
      "name": "campus_ledger_summary",
      "description": "查询指定月份支出汇总。只读。",
      "inputSchema": {
        "type": "object",
        "properties": {"month": {"type": "string"}},
        "required": ["month"]
      },
      "action": "summary",
      "readOnly": true
    }
  ]
}
```

服务端规则：

- `name` 全局唯一、小写加下划线、以插件能力域开头；
- `action` 必须是该插件 `onAction` 能处理的 actionId；
- 工具调用不经过 UI 表单校验，但必须校验 `inputSchema` 与插件声明的能力；
- 未声明 `tools` 的插件不进入 Tool Registry。

### 附录 B：API 示例

`GET /plugins/luotopia.campus-ledger/view?viewId=main`

```json
{
  "generation": 2,
  "state": {"month": "2026-12", "index": -1},
  "view": {
    "title": "校园记账",
    "nodes": [
      {"type": "text", "id": "summary", "text": "今日支出 ¥0.00 · 本月剩余 ¥1500.00"},
      {"type": "input", "id": "amount", "label": "金额（元）", "value": "", "maxLength": 10},
      {"type": "select", "id": "category", "label": "分类", "value": "餐饮", "options": [{"value": "餐饮", "label": "餐饮"}]},
      {"type": "input", "id": "note", "label": "备注（选填）", "value": "", "maxLength": 80},
      {"type": "button", "id": "save", "label": "记一笔", "actionId": "save", "style": "primary"}
    ]
  }
}
```

`POST /plugins/luotopia.campus-ledger/action`

```json
{
  "actionId": "save",
  "viewId": "main",
  "generation": 2,
  "input": {"amount": "32.50", "category": "餐饮", "note": "午饭"}
}
```

响应同上结构；数据写入后 `GET /plugins/.../data` 可见 `expenses.2026-12`。

### 附录 C：数据迁移映射

| 本地 `state.json` 字段 | 服务端 |
| --- | --- |
| `disabled[]` | `user_plugin_states.enabled = false` |
| `removedSystem[]` | 记录在用户状态扩展字段或 `presentation`，恢复时清除 |
| `hidden[]` | `user_plugin_states.hidden = true` |
| `order[slot]` | `user_plugin_states.ordering` |
| `presentation[key]` | `user_plugin_states.presentation` |
| `config[id]` | `user_plugin_states.config` |
| `data[id]` / `sealedData[id]` | `user_plugin_data`（按 key 展开） |
| `external[id]` | 用户安装记录（包由市场重新下发） |
| `retainedPackages` | 保留记录，用于恢复提示 |
| `revision/generations` | 服务端 `user_plugin_versions` 重新计数 |

### 附录 D：一期 MCP 工具清单（M8）

| 工具（服务端名） | 来源 | 只读 | 说明 |
| --- | --- | --- | --- |
| `weather_current` | 原生 | 是 | 武大校园天气 |
| `notifications_list` | 原生 | 是 | 最新通知 |
| `school_timetable_terms` | 原生 | 是 | 学期列表 |
| `school_timetable_search_courses` | 原生 | 是 | 全校课表检索 |
| `course_review_subject` | 原生 | 是 | 课程评价概览 |
| `course_review_list_reviews` | 原生 | 是 | 评价正文（需积分/权限） |
| `personal_timetable_get` | 原生 | 是 | 当前用户课表（M5） |
| `campus_ledger_add` | 插件 | 否 | 记账写入 |
| `campus_ledger_summary` | 插件 | 是 | 记账汇总 |
| `homework_list_pending` | 插件 | 是 | 待交作业 |
| `timetable_free_time` | 插件 | 是 | 课表空档 |
| `campus_news_list` | 插件/原生 | 是 | 校园新闻（M6） |

敏感族（成绩、订单、评价正文）默认不注册到 MCP，按 openclaw 文档 5.4 显式放行。

### 附录 E：主要文件改动清单

**服务端新增**

- `internal/modules/account/linked/`（P，见 8.6）
- `internal/modules/plugins/`（见 5.1）
- `internal/modules/campus/personal_timetable/`（M5）
- `internal/database/migrations/account/0003_linked_accounts.sql`（P）
- `internal/database/migrations/plugins/0001_plugin_core.sql`
- `internal/database/migrations/campus/0001_personal_timetable.sql`（M5）
- `internal/modules/mcp/`（M8，见 openclaw 文档 7.1）

**服务端修改**

- `cmd/server/main.go`：`registerLinkedAccounts`（P）、`registerPlugins`、`registerPersonalTimetable`、`registerMCP`
- `internal/modules/push-and-pull/pull/domain/types.go`：`PluginBlock`、`plugin_version`
- `internal/platform/config/config.go`：插件仓库地址、执行器开关、出网代理配置
- `go.mod`：`github.com/dop251/goja`、MCP SDK（M8）

**App 新增**

- `lib/features/plugins/runtime/remote_plugin_session.dart`
- `lib/features/plugins/data/plugin_remote_api.dart`
- drift 缓存表（`app_database.dart` schema 13）

**App 修改**

- `features/whu_auth/`：从独立登录降级为“绑定/导入”入口（P，见 8.7）
- `settings` 账户页：Luotopia 账户 / 已绑定账户 / 设备与安全 分组（P）
- `plugin_manager.dart`：远程状态合并、删除本地写路径
- `plugin_page.dart`：切换 `RemotePluginSession`
- `plugin_market_page.dart` / `plugin_market_service.dart`：服务端目录
- `settings` 数据备份页：服务端导入导出
- `app_router.dart`：无路由变化（`/plugins/...` 保持）

**App 删除（M9）**

- `runtime/plugin_engine.dart`、`plugin_session.dart`、`plugin_school_timetable.dart`、`plugin_store.dart` 写路径
- `pubspec.yaml` 的 `flutter_qjs_next` 依赖（若确认无其他用途）
- `assets/system_plugins/*.luoplugin`（按待决问题 5 定）

### 附录 F：实施检查清单

**P 账户统一（预步骤）**

- [ ] 登录入口只剩 Luotopia 账户；WHU 入口变为“绑定”
- [ ] `user_linked_accounts` 唯一约束生效（学号唯一、账户-provider 唯一）
- [ ] 绑定/解绑/过期/删除事件审计
- [ ] 凭据加密存储，解绑清空
- [ ] 未绑定返回 `LOGIN_REQUIRED`，不自动重试
- [ ] 本地不保存 WHU 密码

**M0**

- [ ] 迁移文件可重复执行（空库/已有库）
- [ ] `GET /plugins` 返回目录与用户状态
- [ ] 用户隔离单测
- [ ] App flag 可回退

**M1**

- [ ] 数据容量与 key 校验
- [ ] pull plugins scope 增量
- [ ] 备份 schema 1/2 导入
- [ ] 双设备一致性

**M2**

- [ ] goja 桥与 App 端同构
- [ ] 资源限制生效
- [ ] bundled 5 插件 golden
- [ ] `GET view` / `POST action` 稳定

**M3**

- [ ] Android 默认远程
- [ ] 桌面构建可用
- [ ] 离线态 UI

**M4**

- [ ] 7 个轻量插件迁移
- [ ] 本机数据导入
- [ ] 卸载重装数据保留

**M5**

- [ ] 个人课表上传/查询/版本
- [ ] 插件 `schoolTimetable` 能力可用
- [ ] 跨账号隔离

**M6**

- [ ] 蹭课接全校课表
- [ ] 校园新闻服务端出网
- [ ] 课表空档/作业清单迁移

**M7**

- [ ] 市场目录/下载/安装
- [ ] 外部包上传执行
- [ ] digest/权限校验

**M8**

- [ ] Tool Registry 与 REST
- [ ] MCP `/mcp`
- [ ] `openclaw mcp doctor --probe`
- [ ] 审计与限流

**M9**

- [ ] 删除 QuickJS 引用
- [ ] 全量回归
- [ ] 包体积记录

