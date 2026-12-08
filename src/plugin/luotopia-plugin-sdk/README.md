# Luotopia 外部 JavaScript 插件 SDK（SPI v1/v2）

本目录可直接复制给插件作者使用，无需 Flutter、App 私有 Dart 包或 npm 安装。编辑器类型提示由 `index.d.ts` 提供，开发期预检与打包由 `pack.py` 基于 Python 3.12+ 标准库完成。本 SDK 不包含运行引擎与宿主权限实现，权威契约请参见仓库中的 `docs/plugins/SPI-v1.md`；通过本工具检查并不代表 App 已可安装或已通过设备验收。

## 最小接入：校园计数

[`example/`](example/) 是一个可直接复制并修改的无权限 provider，采用 MIT 许可，仅包含 `manifest.json`、`main.js` 与 `LICENSE.txt` 三个载荷。该示例提供一个校园卡片，打开后点击“加一”即可更新当前页面计数，关闭页面并重新进入后计数从 0 开始，全程无需网络、存储或 npm 依赖。其入口使用 `globalThis.luotopiaPlugin`，类型提示的相对路径为 `../index`。

请在仓库根目录执行以下命令（需 Python 3.12+；Windows 环境可用 `py -3.12` 代替 `python`）：

```powershell
python src/plugin/luotopia-plugin-sdk/pack.py src/plugin/luotopia-plugin-sdk/example campus-counter-1.0.0.luoplugin
```

将生成的插件包复制到 Android 设备，通过 Luotopia 的“设置 → 插件管理”完成导入。请确认权限列表为空且贡献位置为校园卡片，安装后即可在“校园”中打开“校园计数”。如需再次打包，请指定新的输出文件名。

宿主会从包内的 `manifest.json` 读取入口配置，并依据 `slot` 将卡片添加到校园页。打开卡片时，宿主加载 `main.js`，定位到 `globalThis.luotopiaPlugin` 后调用 `render`；点击“加一”时则调用同一对象的 `onAction`，随后宿主根据返回的页面与计数更新界面显示。若要新增符合该接口的卡片，只需导入新的插件包。

在插件管理中停用该示例后，卡片入口及已打开的会话会立即失效；重新启用并打开卡片，计数将从 0 开始。如果新版本的任一入口试运行失败，安装器将报错并保留旧版本。当操作执行失败时，当前页面会显示错误信息，同时保留上一次成功的结果。

## 从示例开始

该示例位于 `src/samples/plugins/study-time/`，请在仓库根目录运行（Windows 环境可使用 `py -3.12` 代替 `python`）：

```powershell
node src/samples/plugins/study-time/test.mjs
node src/plugin/luotopia-plugin-sdk/tests/bridge-security.mjs
python -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests
New-Item -ItemType Directory -Path study-time-payload
Copy-Item src/samples/plugins/study-time/manifest.json,src/samples/plugins/study-time/main.js,src/samples/plugins/study-time/LICENSE.txt study-time-payload
python src/plugin/luotopia-plugin-sdk/pack.py study-time-payload study-time-1.0.0.luoplugin
```

暂存目录必须**恰好**包含 `manifest.json`、`main.js`、`LICENSE.txt` 这三个普通文件，工具不会递归收集文件，且目录内不得存放 README、测试、依赖或密钥。输出文件须以 `.luoplugin` 为后缀且事先不存在，工具会拒绝覆盖已有的发行物。执行成功返回退出码0，失败则返回非0退出码并打印错误信息。该命令不执行 `main.js`、不安装插件，也不连接网络；打包仅需 Python，Node 仅用于本地行为测试。

## manifest 与身份

请以示例 manifest 作为可运行模板，其必填字段为 `schemaVersion,id,name,version,apiVersion,entry,description,author,license,permissions,networkHosts,views,contributions,config`。`schemaVersion` 固定为整数 1，`apiVersion` 为 1–4，entry 固定为 `main.js`。未使用 v2 能力的旧插件可继续声明 `apiVersion: 1`；使用地图、目录、操作按钮组、fill 布局或 location.read 时必须声明 `apiVersion: 2`；声明 `aiTools` 需要 `apiVersion: 3`；使用 `appearance / entrance`、`hero / stats / section / chips` 节点、catalog 变体、`copyText` 或新增文本层级时需要 `apiVersion: 4`。工具会拒绝未知字段，尤其不可提供 `core/nativeBuilder/route/protected` 等宿主字段。

插件 ID 最长为96个字符，须符合 `^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$` 规范且禁止使用 `luotopia.` 前缀。发布版本须为无前导零的 `major.minor.patch`，不得包含预发布标识。版本更新时应保持插件 ID 不变并提高版本号，作者字段不作为身份证明。

版本字符串长度上限为32个字符。name、author 和 license 的长度均须为 1..128 个 UTF-16 代码单元，description 为 1..2000，贡献 title 为 1..64，配置 label 及选项的 value/label 为 1..128。SDK 按 Dart/JavaScript 的 UTF-16 长度进行计算，例如两个 emoji 占4个代码单元。除文本配置的 default 允许为空字符串外，其余上述文本均不能为空。

贡献 ID 与 view ID 均须符合 `^[a-z][a-z0-9_-]{0,47}$` 规范。单个包最多包含32个贡献，局部贡献 ID 须保持唯一，由宿主生成 `pluginId/contributionId`。每个贡献均包含 `id,slot,title,icon,viewId,allowedViews`，其中 slot 目前仅接受 `campusCard`。allowedViews 必须包含根 viewId，且所有项均须属于本包的 views，导航时不允许凭空跳转至另一个贡献的页面。卡片可配置 `size:small|wide` 与宿主颜色名 `color`；图标与颜色最终由宿主支持列表进行校验。

views 的数量范围为 1..32；networkHosts 最多 16 个，config 最多 32 个，allowedViews 最多 32 个且不可重复。当前公开图标为 `timer,tune,home,list,forum,school,settings,book,calendar,star,code,cloud,chart,info`，颜色为 `sky,blue,green,amber,purple,pink,slate`，打包预检将拒绝未知值。当可选字段 size 或 color 缺省或为 null 时，将采用默认值。networkHosts 必须使用规范的小写 DNS 标签（每段 1..63 个字符，全长最多 253），且顶级域名仅限 2..63 个英文字母；不接受 IP、URL、端口、通配符、尾点，以及当前宿主不支持的数字或连字符顶级域名。

SDK 配置字段采用以下带边界的 JSON 结构：所有字段均须包含 `key,type,label,default`，key 须唯一且符合 `^[a-zA-Z][a-zA-Z0-9_]{0,47}$`，同时默认值必须满足对应的边界限制：

| type | 额外字段 | 示例 |
| --- | --- | --- |
| text | maxLength（1..4096） | `{"key":"caption","type":"text","label":"标题","default":"学习","maxLength":40}` |
| number | min、max（有限数） | `{"key":"targetMinutes","type":"number","label":"目标分钟数","default":120,"min":1,"max":1440}` |
| boolean | 无 | `{"key":"showGoal","type":"boolean","label":"显示目标","default":true}` |
| choice | options（1..100个唯一value/label） | `{"key":"unit","type":"choice","label":"单位","default":"minutes","options":[{"value":"minutes","label":"分钟"}]}` |

配置仅用于存储普通偏好设置，v1 版本不支持敏感字段，请勿在其中保存令牌。更新后的配置由宿主负责校验，并通过 context.config 提供结果。preferences 仅作为普通的声明式 view，示例中只用于展示目标，实际的配置修改需在宿主的插件管理配置中完成。

## 编写 main.js

脚本必须保持自包含，定义 `globalThis.luotopiaPlugin`，其 `apiVersion` 必须与 manifest 一致（1–4），并提供 `render(request,context)` 与 `onAction(request,context)`，同时可选提供 `activate(context)` 与 `deactivate()`。各方法既可同步返回，也可返回 Promise。禁止使用 import、require、浏览器 DOM、fetch、XMLHttpRequest、Node 文件系统或 Shell。如需使用构建工具，作者须自行预打包为单个源码文件，App 不会执行构建步骤。

JavaScript 作者可添加 `// @ts-check` 与 `@type {import('./index').LuotopiaPlugin}`（需按实际目录调整相对路径）；TypeScript 作者可通过 `import type` 引入类型声明，但最终交付物仍仅为自包含的 `main.js`。类型声明不能替代运行时的安全校验。

context 包含由宿主绑定的 pluginId、contributionId、viewId、locale（zh/en）、theme（light/dark）、已校验的 config 以及 host。render 的 request 包含初始 state：普通打开时为 null，由 openView 打开时为上一个页面传入的 state；onAction 则额外包含 actionId、当前表单 input，以及从目录行或地图标记触发时的 target。必须对实际业务输入进行严格校验，禁止使用宽松的 `parseInt` 将 `1.5/1e2` 等意外值当作整数。示例接收 0..1440 的整数，最多 100 项、500 字符；遇到空项、负数、小数或非字符串时均须显示错误，`30,45` 输出 75。

activate 与 render 仅可读取自身存储（以及声明了 location.read 时的当前位置），禁止执行写入、网络请求或导航操作，初始化阶段亦不可弹窗。只有由明确用户动作触发的 onAction，才可调用已授权的写入、网络请求或 openView。deactivate 属于尽力清理机制，不能依赖它保存业务数据。宿主会按对象方法绑定 this；若使用辅助方法，也须维持该绑定。

每次均须返回 `{state,view:{title,nodes}}`，其中包含完整的新界面。state 按 view 实例进行隔离，共享信息应使用插件自身的 storage，切勿使用脚本全局变量混合多个入口的状态。插件在停用、更新或销毁后，宿主将丢弃旧 generation 的结果，插件无法通过自报身份绕过此机制。

## AI 原生工具（apiVersion 3）

插件可以在 manifest 中声明 `aiTools`，让小珞.bot 直接调用插件能力。声明后 `apiVersion` 必须为 `3`，并在 `main.js` 中提供 `aiTool(request, context)`。

```json
{
  "apiVersion": 3,
  "aiTools": [
    {
      "id": "summarize",
      "title": "汇总学习时长",
      "description": "把逗号分隔的分钟数汇总。只读。",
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

```js
aiTool(request, context) {
  if (request.name !== "summarize") throw new Error("INVALID_INPUT");
  const total = request.arguments.minutes.split(",").reduce((sum, v) => sum + Number(v), 0);
  return { total };
}
```

约束：

- `aiTools` 最多 16 个，`id` 使用 `^[a-z][a-z0-9_-]{0,47}$`；`title` ≤64、`description` ≤500、`input` ≤16 KiB 且为对象 schema。
- `aiTool` 的返回值必须是 JSON 值，作为工具结果回传；抛错会显示为插件工具错误。
- 每次调用使用独立无头引擎，不会执行 `render`/`onAction`；同一插件的 AI 调用串行执行。
- 权限沿用 manifest。只读工具（`readOnly: true`）只能读取 `storage`、只能发起 GET；写工具需要用户在插件详情页打开“允许小珞.bot 调用写工具”后才会出现在小珞的工具目录中。
- 参数会按 `input` schema 在宿主侧校验；请同时保留插件内的业务校验。

## 原生界面协议

`index.d.ts`完整列出了 v1 的 text、input、number、toggle、select、button、list 七类节点，以及 v2 的 map、catalog、actions 三类节点及其字段。v2 的 view 还可声明 `layout: "scroll" | "fill"`；`fill` 会让地图节点撑满页面，其余节点固定在底部。所有节点必须具有唯一 id，其中 button 的 actionId 须来自最近一次有效 view。节点仅用于描述内容，导航、卡片及设置外壳由宿主绘制，不可传入 HTML、CSS、Widget 或任意布局脚本，且输入仅包含当前表单字段；目录行与地图标记的点击会额外携带 target。

每个 view 最多包含 100 个节点；v1 的 list 最多 200 项，v2 的 catalog 最多 1000 项、map 最多 1000 个标记与 1000 个候选，catalog 还可带一条 `caption` 说明。完整返回 JSON 上限为 1.5MiB（视图本身 1MiB）、深度上限为 16，state 上限为 64KiB。数值必须有限，不接受函数、undefined、BigInt、循环引用、NaN 或 Infinity。输入默认上限为 4096 字符，表单合计上限为 64KiB；业务输入超限时应直接拒绝，不能静默截断后再计算。节点字段详见类型声明，未知节点会被宿主拒绝。

## Host API 与权限

| API | 许可与阶段 |
| --- | --- |
| `await host.storage.get(key)` | storage.self；仅限当前插件命名空间，若不存在则返回 null。 |
| `await host.storage.set(key,json)` / `remove(key)` | storage.self；仅限用户动作触发；每插件配额为 1MiB，采用原子写入。 |
| `await host.http.request({url,method,headers?,body?})` | network.https；仅限用户动作触发；支持 GET/POST，需匹配精确的 networkHosts 许可。 |
| `await host.openView(viewId, state?)` | 仅限用户动作触发；需在当前贡献的 allowedViews 范围内，并保留入口身份。v2 可传最多 64KiB 的 JSON state，作为新页面首次 render 的 state。 |
| `await host.location.get()` | location.read；仅限 render/onAction，返回 `{latitude,longitude,accuracyMeters}` 或 null。仅前台、按需读取，系统定位关闭或权限被拒时返回 null。 |
| `host.log(level,message)` | v1 接受调用，但不保存或输出插件日志。 |

v2 的 map 节点由宿主绘制真实底图，插件只提供 WGS-84 坐标、marker、spotlight 候选与文本；不允许插件指定瓦片地址。marker 与 catalog item 可带 `image`（HTTPS，主机必须出现在 networkHosts 中，需声明 network.https），由宿主加载并缓存；加载失败时回退为店名首字。catalog 的搜索与筛选由宿主本地完成，行点击会以 `target` 传回条目 id。map marker 点击同理。v2 的 spotlight 会在宿主侧完成减速高亮、镜头飞行与漫画气泡展示。

storage key 为 1..128 个 `[a-zA-Z0-9._-]` 字符，而非路径。networkHosts 须为小写精确 DNS 主机名，不能使用通配符、端口或 URL。网络仅支持 HTTPS/443，不得携带用户信息、Cookie/Authorization/Host 等凭据头或自报 IP，宿主会另行执行公网 IP 校验、重定向检查、TLS 与取消。请勿访问账号 Cookie、应用数据库、AI 密钥或宿主文件系统，v1 不提供这些能力。

HTTP 默认超时 10 秒、最多 3 次重定向、请求体上限 256KiB、响应上限 1MiB，每请求最多 32 次能力调用（HTTP 最多 4 次）。并发、缓冲、引擎实例和执行预算均由宿主限制，超额会失败，不应自动无限重试。单次请求 JS 同步预算为 2 秒、总请求 15 秒、清理 100ms、引擎内存 32MiB/栈 1MiB。需处理 Promise 拒绝和保存失败，勿先显示保存成功。

宿主能力调用失败时，Promise 会以 `Error` 拒绝，其中 `error.message` 为错误码，不提供 phase、retryable 或 requestId 字段。Dart 宿主使用 `PluginException(code,message)`，界面会保留输入并展示可读错误。PERMISSION_DENIED 不可通过旁路绕过；超时或内存超限会终止实例；RESOURCE_LIMIT_EXCEEDED 会拒绝新任务；更新失败时保留旧版本。错误信息中请勿泄露用户输入、凭据或原始堆栈。

## 工具检查范围与交付验收

pack.py 负责校验三个精确文件名、普通文件与链接类型、严格 UTF-8 编码、重复 JSON 键、基础 manifest 及配置、ID/版本/权限/贡献/view 引用、公开图标颜色、文本与列表边界以及文件与包体大小。具体大小限制为：manifest≤64KiB、脚本≤2MiB、LICENSE.txt≤1MiB、总解压体积≤10MiB、ZIP 包≤5MiB；仅包含 Dart 空白字符或 BOM 的脚本与许可文件同样会被拒绝。该开发阶段预检无法验证脚本可信度、死循环、真实输出、网络安全、当前已安装版本及权限授权，实际 ZIP 流量、安全执行和所有返回值的最终校验由宿主端负责。此外，ZIP 内容摘要仅用于证明一致性，不代表作者身份。

`tests/bridge-security.mjs` 会从 App 的实际 runtime 文件中提取桥接源码，并在 Node VM 中执行原型 toJSON 攻击、1000 次调用洪泛、绑定身份篡改以及自定义 toJSON 结果拒绝等检查。该开发回归测试依赖仓库中的 App 源码，而非独立打包流程的依赖项；同时，它不能替代 QuickJS 硬中断、native 资源释放以及真机测试。

在支持 SPI v1 的 App 中手动选择安装包，审阅权限与三个入口后完成安装。随后分别进入导航与卡片页面，输入 30,45 并确认输出为 75，同时在设置入口查看目标；仅隐藏 card 不会影响其他入口，停用插件后旧链接将不可进入。提高第二版的 version 后再次导入，可验证失败回滚行为。接入验收条件包括同一已安装 APK 前后摘要一致、真实 Android 设备运行及故障隔离；本 SDK 现有测试仅覆盖 CLI/VM 范围。

本次开发检查及 RED/GREEN 记录见 `TESTING.md`。


### Personal school timetable (read only)

Declare `schoolTimetable.read` in `permissions` and obtain the normal installation approval.
From `onAction` call `context.host.schoolTimetable.listTimetables()` and
`context.host.schoolTimetable.getCourses({timetableId, offset: 0, limit: 50})`.
The host requires the app's current WHU login and checks it on every call.
Only WHU-imported personal timetables and course occurrences are returned; no
cookies, tokens, account identifiers, private notes, raw responses or write methods
are exposed. This reads the app's already imported local snapshot, not the public
all-school catalogue and not a live school-server refresh. Import/refresh first in
the existing app screen. A logged-in state alone does not prove snapshot freshness.
`limit` is 1–100, `offset` 0–100000; defaults are 50 and 0. Results are capped at
256 KiB; timetable listing returns at most 100. Unknown fields are rejected.
Login loss returns `AUTH_REQUIRED`, missing permission returns `PERMISSION_DENIED`.
The API cannot run during activate/render/package preview; use an explicit button.

Privacy boundary: only timetables imported in the current unchanged WHU login session are accessible. Account/status changes revoke session provenance and clear open plugin results. Legacy or synced snapshots and snapshots from before restart fail closed; reimport to enable access. No owner identifiers reach the plugin.
