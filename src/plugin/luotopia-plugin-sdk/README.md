# Luotopia 外部 JavaScript 插件 SDK（SPI v1）

本目录可独立复制给插件作者；无需 Flutter、App 私有 Dart 包或 npm 安装。`index.d.ts` 提供编辑器类型提示，`pack.py` 使用 Python 3.12+ 标准库完成开发期预检及打包。SDK 不提供运行引擎或宿主权限实现。权威契约见仓库的 `docs/plugins/SPI-v1.md`，本工具通过不代表 App 已可安装或已通过设备验收。

## 最小接入：校园计数

[`example/`](example/) 是可直接复制和修改的无权限 provider，只含 `manifest.json`、`main.js`、`LICENSE.txt` 三个载荷，使用 MIT 许可。它提供一个校园卡片，打开后点击“加一”更新当前页面计数；关闭页面后重新进入从 0 开始，无需网络、存储或 npm 依赖。入口使用 `globalThis.luotopiaPlugin`，类型提示相对路径为 `../index`。

从仓库根目录执行（需要 Python 3.12+；Windows 可用 `py -3.12` 替代 `python`）：

```powershell
python src/plugin/luotopia-plugin-sdk/pack.py src/plugin/luotopia-plugin-sdk/example campus-counter-1.0.0.luoplugin
```

将生成的包复制到 Android 设备，在 Luotopia 的“设置 → 插件管理”导入。确认权限列表为空、贡献位置为校园卡片，安装后从“校园”打开“校园计数”。再次打包时请选择新的输出文件名。

宿主从包内的 `manifest.json` 读取入口，按 `slot` 把卡片加入校园页。打开卡片时，宿主加载 `main.js`，找到 `globalThis.luotopiaPlugin` 后调用 `render`。点击“加一”会调用同一对象的 `onAction`，宿主用返回的页面和计数更新显示。增加符合这套接口的新卡片只需导入新包。

在插件管理中停用示例，卡片入口和已打开的会话随即失效。重新启用并打开卡片后，计数从 0 开始。若新版本的某个入口试运行失败，安装器会报告错误并保留旧版本。操作执行失败时，当前页面显示错误并保留上一次成功的结果。

## 从示例开始

示例位于 `src/samples/plugins/study-time/`。从仓库根目录运行（Windows 可使用 `py -3.12` 替代 `python`）：

```powershell
node src/samples/plugins/study-time/test.mjs
node src/plugin/luotopia-plugin-sdk/tests/bridge-security.mjs
python -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests
New-Item -ItemType Directory -Path study-time-payload
Copy-Item src/samples/plugins/study-time/manifest.json,src/samples/plugins/study-time/main.js,src/samples/plugins/study-time/LICENSE.txt study-time-payload
python src/plugin/luotopia-plugin-sdk/pack.py study-time-payload study-time-1.0.0.luoplugin
```

暂存目录必须**恰好**包含 `manifest.json`、`main.js`、`LICENSE.txt` 三个普通文件，不递归收集文件，不能放 README、测试、依赖或密钥。输出文件必须使用 `.luoplugin` 后缀且事先不存在；工具拒绝覆盖已有发行物。成功返回退出码0，失败返回非0并打印错误。命令不执行 `main.js`、不安装插件，也不连接网络。Node 只用于本地行为测试，打包只需要 Python。

## manifest 与身份

以示例 manifest 为可运行模板。必填字段为 `schemaVersion,id,name,version,apiVersion,entry,description,author,license,permissions,networkHosts,views,contributions,config`。v1 的两个版本字段均为整数1，entry 固定 `main.js`。工具拒绝未知字段，尤其不能提供 `core/nativeBuilder/route/protected` 等宿主字段。

插件ID最长96字符，符合 `^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`，禁止 `luotopia.` 前缀。发布版本为无前导零的 `major.minor.patch`，不能带预发布标识。更新应保持ID并提高版本，作者字段不证明身份。

版本字符串最多32字符。name、author、license均为1..128个UTF-16代码单元，description为1..2000；贡献title为1..64；配置label、选项value/label为1..128。SDK按Dart/JavaScript的UTF-16长度计算，例如两个emoji占4个代码单元。文本配置default允许空串，其他上述文本不得为空。

贡献和view ID均符合 `^[a-z][a-z0-9_-]{0,47}$`。单包最多32个贡献，局部贡献ID唯一；宿主生成 `pluginId/contributionId`。每个贡献有 `id,slot,title,icon,viewId,allowedViews`；slot只接受 `navigation/campusCard/settingsRow`。allowedViews必须包含根viewId并且全部属于本包views。导航不允许凭空跳到另一个贡献的设置页。卡片可设 `size:small|wide` 与宿主颜色名 `color`；设置行可设 `group:extensions`。图标、颜色最终由宿主支持列表验证。

views 数量为 1..32，networkHosts 最多 16，config 最多 32，allowedViews 最多 32 且不可重复。当前公开图标为 `timer,tune,home,list,forum,school,settings,book,calendar,star,code,cloud,chart,info`，颜色为 `sky,blue,green,amber,purple,pink,slate`，打包预检会拒绝未知值。可选的 size/color/group 缺省或为 null 时使用默认值。networkHosts 须使用规范小写 DNS 标签（每段 1..63 字符，全长最多 253），顶级域名仅限 2..63 个英文字母；不接受 IP、URL、端口、通配符、尾点及当前宿主不支持的数字或连字符顶级域名。

SDK配置字段采用以下有边界的JSON形状，全部需要 `key,type,label,default`，key唯一、符合 `^[a-zA-Z][a-zA-Z0-9_]{0,47}$`；默认值必须满足对应边界：

| type | 额外字段 | 示例 |
| --- | --- | --- |
| text | maxLength（1..4096） | `{"key":"caption","type":"text","label":"标题","default":"学习","maxLength":40}` |
| number | min、max（有限数） | `{"key":"targetMinutes","type":"number","label":"目标分钟数","default":120,"min":1,"max":1440}` |
| boolean | 无 | `{"key":"showGoal","type":"boolean","label":"显示目标","default":true}` |
| choice | options（1..100个唯一value/label） | `{"key":"unit","type":"choice","label":"单位","default":"minutes","options":[{"value":"minutes","label":"分钟"}]}` |

配置仅用于普通偏好设置，v1 不支持敏感字段，请勿保存令牌。宿主负责校验更新后的配置，并在 context.config 中提供结果；preferences 只是普通的声明式 view，示例仅用它展示目标，实际修改需在宿主的插件管理配置中完成。

## 编写 main.js

脚本须自包含，定义 `globalThis.luotopiaPlugin`，`apiVersion:1`，提供 `render(request,context)` 和 `onAction(request,context)`；可选 `activate(context)` 与 `deactivate()`。每个方法可同步返回或返回Promise。不要使用 import、require、浏览器DOM、fetch、XMLHttpRequest、Node文件系统或Shell。需要构建工具时，作者自行预打包为单个源码文件，App不运行构建步骤。

JavaScript作者可加 `// @ts-check` 和 `@type {import('./index').LuotopiaPlugin}`（按实际目录调整相对路径）；TypeScript作者可通过 `import type` 引入声明，最终交付仍只有自包含 `main.js`。类型声明不替代运行时安全校验。

context包含宿主绑定的pluginId、contributionId、viewId、locale（zh/en）、theme（light/dark）、已校验config和host。render的request含初始null的state；onAction另含actionId与当前表单input。必须验证实际业务输入，禁止宽松 `parseInt` 将 `1.5/1e2` 等意外当整数。示例接收0..1440的整数，最多100项、500字符；空项、负数、小数、非字符串均显示错误，`30,45`输出75。

activate/render只可读取自己的存储，禁止写入、网络和导航；初始化也不可弹窗。只有明确用户动作触发的onAction可调用已授权写入/网络/openView。deactivate是尽力清理，不能依靠它保存业务数据。宿主按对象方法绑定this；如使用辅助方法，也要维持绑定。

每次返回 `{state,view:{title,nodes}}`，包含完整新界面。state按view实例隔离，共享信息用插件自己的storage；不要用脚本全局变量混合多个入口状态。插件停用、更新或销毁后宿主丢弃旧generation结果，插件不能自报身份绕过此机制。

## 原生界面协议

`index.d.ts`完整列出text、input、number、toggle、select、button、list七类节点及字段。所有节点需要唯一id；button的actionId来自最近一次有效view。节点描述内容，宿主绘制导航/卡片/设置外壳，不能传HTML、CSS、Widget或任意布局脚本。输入只包含当前表单字段。

每view最多100节点，list最多200项；完整返回JSON最多256KiB、深度16，state最多64KiB。数值必须有限，不接受函数、undefined、BigInt、循环引用、NaN或Infinity。输入默认上限4096字符、表单合计64KiB；业务输入超限应拒绝，不能静默截断后计算。节点字段详见类型声明；未知节点会被宿主拒绝。

## Host API 与权限

| API | 许可与阶段 |
| --- | --- |
| `await host.storage.get(key)` | storage.self；仅当前插件命名空间，不存在返回null |
| `await host.storage.set(key,json)` / `remove(key)` | storage.self；仅用户动作；每插件1MiB，原子写入 |
| `await host.http.request({url,method,headers?,body?})` | network.https；仅用户动作；GET/POST，精确networkHosts许可 |
| `await host.openView(viewId)` | 仅用户动作；当前贡献allowedViews内，保留入口身份 |
| `host.log(level,message)` | v1接受调用但不保存或输出插件日志 |

storage key为1..128个 `[a-zA-Z0-9._-]` 字符，不是路径。networkHosts为小写精确DNS主机名，不能用通配符、端口或URL。网络仅HTTPS/443；不能带用户信息、Cookie/Authorization/Host等凭据头或自报IP，宿主另做公网IP校验、重定向检查、TLS与取消。不要访问账号Cookie、应用数据库、AI密钥或宿主文件系统：v1不提供这些能力。

HTTP默认10秒、最多3次重定向、请求体256KiB、响应1MiB，每请求最多32次能力调用（HTTP最多4次）；并发、缓冲、引擎实例和执行预算由宿主限制，超额会失败，不应自动无限重试。首版JS同步预算500ms、总请求15秒、清理100ms、引擎内存32MiB/栈1MiB，仍需真机校准。处理Promise拒绝和保存失败，勿先显示保存成功。

宿主能力调用失败时，Promise 会以 `Error` 拒绝，其中 `error.message` 为错误码，不提供 phase、retryable 或 requestId 字段。Dart 宿主使用 `PluginException(code,message)`，界面会保留输入并展示可读错误。PERMISSION_DENIED 不可通过旁路绕过；超时或内存超限会终止实例；RESOURCE_LIMIT_EXCEEDED 会拒绝新任务；更新失败时保留旧版本。错误信息中请勿泄露用户输入、凭据或原始堆栈。

## 工具检查范围与交付验收

pack.py检查三个精确文件名、普通文件/链接、严格UTF-8、重复JSON键、基本manifest及配置、ID/版本/权限/贡献/view引用、公开图标颜色、文本/列表边界、文件和包大小。manifest≤64KiB、脚本≤2MiB、LICENSE.txt≤1MiB、总解压≤10MiB、ZIP≤5MiB。仅含Dart空白字符或BOM的脚本/许可也拒绝。开发阶段预检不能检查脚本可信度、死循环、真实输出、网络安全、当前已安装版本或权限授权；宿主仍必须对实际ZIP流量、安全执行和所有返回值做最终校验。ZIP内容摘要只证明一致性，不证明作者身份。

`tests/bridge-security.mjs`从App实际runtime文件提取桥接源码，在Node VM执行原型toJSON攻击、1000次调用洪泛、绑定身份篡改及自定义toJSON结果拒绝检查。该开发回归测试需要仓库中的App源码，不是独立打包流程的依赖；它不能替代QuickJS硬中断、native资源释放和真机测试。

在支持 SPI v1 的 App 中手动选择安装包，审阅权限和三个入口后完成安装。分别进入导航与卡片页面，输入 30,45 确认输出 75，并在设置入口查看目标；仅隐藏 card 不影响其他入口；停用插件后旧链接不可进入。提高第二版的 version 后再次导入，验证失败回滚行为。完整的接入验收还需提供同一已安装 APK 前后摘要一致、真实 Android 设备运行及故障隔离的证据。本 SDK 的 CLI/VM 测试不代表已完成上述 App 验收。

本次开发检查及RED/GREEN记录见 `TESTING.md`。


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
