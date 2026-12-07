# 插件 API 参考（SPI v1）

本文档介绍 Luotopia 的 Android 外部 JavaScript 插件接口。初次开发插件时，可先按[插件开发指南](DEVELOPMENT.md)完成打包与导入流程；需要核对具体字段定义时，可查阅 [SDK 类型声明](../../src/plugin/luotopia-plugin-sdk/index.d.ts) 与 [SPI v1 规范](SPI-v1.md)。

### 按用途查接口

| 使用场景 | 调用入口 | 所需清单权限 |
| --- | --- | --- |
| 读写插件自身的存储数据 | [`storage.get / set / remove`](#storage) | `storage.self` |
| 请求指定站点的 HTTPS 接口 | [`http.request`](#httprequest) | `network.https`，且须配置 `networkHosts` |
| 获取用户已导入的教务课表 | [`schoolTimetable.listTimetables / getCourses`](#schooltimetable) | `schoolTimetable.read` |
| 跳转至当前插件入口下的其他页面 | [`openView`](#openview) | 目标页面须包含在该入口的 `allowedViews` 中 |
| 查看日志接口的运行表现 | [`log`](#log) | 无 |

## 包与身份

插件以 `.luoplugin` 形式的 ZIP 压缩包分发，压缩方式限定为普通存储或 Deflate。压缩包根目录须恰好包含三个 UTF-8 编码的文件：`manifest.json`、`main.js` 和 `LICENSE.txt`，且脚本与许可证文件均不能为空。

插件运行在 QuickJS 环境中，Web API 处于关闭状态。因此，脚本在打包前须构建为自包含文件并随包携带全部依赖，入口通过 `globalThis.luotopiaPlugin` 暴露，网络请求需调用 `context.host.http`。

| 文件或资源 | 上限 |
| --- | --- |
| 压缩包 | 5 MiB |
| 解压合计 | 10 MiB |
| `manifest.json` | 64 KiB |
| `main.js` | 2 MiB |
| `LICENSE.txt` | 1 MiB |

校验时要求包内文件名精确匹配，manifest 字段与 JSON 键严格遵循协议。若插件包包含未知字段、重复 JSON 键、额外文件、目录、链接、加密 ZIP 或非 UTF-8 文本，均会被拒绝。具体校验逻辑见 [plugin_package.dart](../../src/Luotopia-app/lib/features/plugins/data/plugin_package.dart)。

## manifest.json

以下字段均为必填项；若列表为空，也必须显式填写为 `[]`。

| 字段 | 类型与约束 |
| --- | --- |
| `schemaVersion`、`apiVersion` | 均为数字`1` |
| `id` | 长度 1～96 字符，须匹配`^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`，例如`org.example.study-time`；`luotopia.`前缀由应用保留 |
| `name`、`author`、`license` | 各为 1～128 个 UTF-16 代码单元 |
| `description` | 1～2000 个 UTF-16 代码单元 |
| `version` | 最长 32 字符，格式为 `major.minor.patch` 的三个非负整数，不含前导零、预发布标记或构建标记；更新时新版本号须高于旧版本 |
| `entry` | 固定值`"main.js"` |
| `permissions` | 从`storage.self`、`network.https`、`schoolTimetable.read`中选取，且数组内值唯一 |
| `networkHosts` | 最多 16 个不重复的精确 DNS 主机名；非空时须同时声明 `network.https` |
| `views` | 1～32 个互不重复的局部页面 ID |
| `contributions` | 1～32 个贡献对象，具体规则见下表 |
| `config` | 最多 32 个配置字段，具体规则见后文 |

`networkHosts` 必须使用小写域名（例如 `api.example.com`）：完整域名不超过 253 字符，每段 1～63 字符，顶级域名为 2～63 个英文字母。此处仅填写主机名本身，不能包含协议、路径或端口；子域名与重定向目标均须单独声明。

### 贡献与页面

```typescript
interface Contribution {
  id: string;
  slot: 'navigation' | 'campusCard' | 'settingsRow';
  title: string;
  icon: PluginIcon;
  viewId: string;
  allowedViews: string[];
  size?: 'small' | 'wide' | null;
  color?: PluginColor | null;
  group?: 'extensions' | null;
}
```

| 字段 | 规则 |
| --- | --- |
| `id` | 包内唯一，且与页面 ID 一样须匹配`^[a-z][a-z0-9_-]{0,47}$` |
| `slot` | `navigation`表示导航入口，`campusCard`表示校园卡片，`settingsRow`表示设置行 |
| `title` | 1～64 个 UTF-16 代码单元 |
| `icon` | 须为下文列出的公开图标名之一 |
| `viewId` | 入口根页面，必须在`views`中声明 |
| `allowedViews` | 最多 32 个唯一页面 ID，须包含根页面，且全部属于`views` |
| `size`、`color` | 仅校园卡片允许填写非空值，默认为`small`、`sky` |
| `group` | 设置行可填写`extensions`；省略或`null`时使用默认值 |

可选图标包括：`timer`、`tune`、`home`、`list`、`forum`、`school`、`settings`、`book`、`calendar`、`star`、`code`、`cloud`、`chart`、`info`。

可选颜色包括：`sky`、`blue`、`green`、`amber`、`purple`、`pink`、`slate`。

宿主会为每个贡献生成唯一键 `pluginId/contributionId`，对应的页面路由为 `/plugins/pluginId/contributionId/viewId`。同一页面可被多个贡献复用，由各贡献分别声明 `allowedViews`。页面跳转过程中始终保留当前贡献身份；若隐藏某入口，由该入口打开的旧页面也会随之失效。校园卡片展示宿主绘制的封面，点击后打开对应的插件页面。

### 配置字段

配置项在宿主管理界面中进行编辑，校验通过后写入 `context.config`。

```typescript
type ConfigField =
  | { key: string; type: 'text'; label: string; default: string; maxLength: number }
  | { key: string; type: 'number'; label: string; default: number; min: number; max: number }
  | { key: string; type: 'boolean'; label: string; default: boolean }
  | { key: string; type: 'choice'; label: string; default: string;
      options: { value: string; label: string }[] };
```

`key` 必须唯一且匹配 `^[a-zA-Z][a-zA-Z0-9_]{0,47}$`，`label` 长度为 1～128 个 UTF-16 代码单元。文本项的 `maxLength` 为 1～4096 的整数，默认文本允许为空。数值项的 `min`、`max` 和 `default` 均须为有限数值，且满足 `min <= default <= max`。选项列表包含 1～100 项，`value` 唯一，每项的 `value` 和 `label` 均为 1～128 个 UTF-16 代码单元，默认值须位于选项之中。普通配置会随应用偏好和备份一并保存，v1 版本暂不提供机密字段类型。

具体校验实现见[plugin_manifest.dart](../../src/Luotopia-app/lib/features/plugins/domain/plugin_manifest.dart)。

## 插件入口和调用顺序

```typescript
type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
interface PluginContext {
  pluginId: string;
  contributionId: string;
  viewId: string;
  locale: 'zh' | 'en';
  theme: 'light' | 'dark';
  config: { [key: string]: Json };
  host: HostApi;
}
interface RenderRequest { state: Json }
interface ActionRequest {
  actionId: string;
  input: { [fieldId: string]: Json };
  state: Json;
}
interface PluginResult { state: Json; view: PluginView }
interface LuotopiaPlugin {
  apiVersion: 1;
  activate?(context: PluginContext): void | Promise<void>;
  render(request: RenderRequest, context: PluginContext): PluginResult | Promise<PluginResult>;
  onAction(request: ActionRequest, context: PluginContext): PluginResult | Promise<PluginResult>;
  deactivate?(): void | Promise<void>;
}
```

插件需要在 `main.js` 中给 `globalThis.luotopiaPlugin = { ... }` 赋值。其中，`render` 和 `onAction` 是必需方法，宿主会以对象方法的形式调用它们，并保留 `this`。

| 阶段 | 调用与可用能力 |
| --- | --- |
| `activate(context)` | 每个页面实例首次打开时执行一次；获得 `storage.self` 授权后可读取本插件存储 |
| `render({ state }, context)` | 初始状态下 `state` 为 `null`，后续调用传入上一次有效结果的状态；可读取本插件存储 |
| `onAction({ actionId, input, state }, context)` | 按钮点击后执行，可使用已授权的存储写入、HTTP、教务课表和页面跳转 |
| `deactivate()` | 空闲实例关闭时尽力调用，预留约 100 ms 清理时间；清理阶段不可调用宿主能力 |

在创建实例时，宿主会生成当前页面环境，并提供 `context` 中的身份、语言、主题和配置（中文语言码映射为 `zh`，其余映射为 `en`）。每个页面实例拥有独立的引擎和 `state`，因此需要跨入口共享的业务数据应存入 `host.storage`。

每次调用都必须返回完整的 `{ state, view }`。宿主校验通过后会替换上一次的结果，并按新节点的 `value` 重建表单；如果计算后需要保留输入，应将输入值写回返回的节点中。由于应用退出或繁忙实例关闭时可能直接终止引擎，需要长期保留的数据应在用户操作时主动保存。

安装试运行阶段会使用独立引擎，并以默认配置渲染每个贡献的根页面，在此期间 `storage.get` 返回 `null`。编写插件时，请确保根页面在空存储下能够正常完成首次渲染，并在正式运行中逐一检查其余子页面。

## 原生界面数据

```typescript
interface PluginView { title: string; nodes: ViewNode[] }
type ViewNode =
  | { type: 'text'; id: string; text: string; tone?: 'normal' | 'muted' | 'error' }
  | { type: 'input'; id: string; label: string; value: string; maxLength: number; multiline?: boolean }
  | { type: 'number'; id: string; label: string; value: number; min: number; max: number }
  | { type: 'toggle'; id: string; label: string; value: boolean }
  | { type: 'select'; id: string; label: string; value: string;
      options: { value: string; label: string }[] }
  | { type: 'button'; id: string; label: string; actionId: string; style?: 'primary' | 'secondary' }
  | { type: 'list'; id: string; items: { id: string; title: string; subtitle?: string }[] };
```

| 类型 | 行为和限制 |
| --- | --- |
| `text` | 文本最长 4096 个 UTF-16 代码单元，允许为空。默认采用 `normal`，`muted` 使用弱化色，`error` 使用错误色 |
| `input` | 文本输入控件。`maxLength` 为 1～4096 的整数，`value` 允许为空。`multiline` 默认关闭，开启后显示 4 行输入框 |
| `number` | 数字输入控件，支持小数和负数。`min`、`max`、`value` 均为有限值，且当前值须处于闭区间内 |
| `toggle` | 布尔开关控件，`value` 必须为布尔值 |
| `select` | 下拉选择控件，包含 1～100 个选项。选项的 `value` 须唯一，当前值必须在选项范围内；每个选项的 value 与 label 长度均为 1～128 个 UTF-16 代码单元 |
| `button` | 用于触发 `actionId`，默认为 `primary`，可选 `secondary` |
| `list` | 最多包含 200 行，行 ID 在当前列表内须唯一。title 与 subtitle 各自最多 4096 个 UTF-16 代码单元，允许为空，列表行仅作展示用途 |

`view.title`、节点 ID、动作 ID 及列表行 ID 的长度均限制在 1～128 个 UTF-16 代码单元，其中节点 ID 在同一页面内必须唯一；字段和按钮的 `label` 长度同样为 1～128 个 UTF-16 代码单元。不使用可选节点属性时应直接省略，若显式传入 `null`，则会违反对应的字符串或布尔类型校验规则。

页面节点按数组顺序纵向排列，单页最多容纳 100 个节点。文字、控件、按钮及列表均由宿主 Flutter 组件负责绘制，并沿用应用当前主题。

用户修改输入内容时仅更新本地表单状态，只有点击任意按钮才会触发插件调用。点击按钮时，`input` 会以节点 ID 为键，收集当前页面中所有 `input`、`number`、`toggle` 和 `select` 节点的值。宿主会校验表单字段是否完整、是否存在多余字段、取值是否符合各字段规则，并确认 `actionId` 来自当前有效页面中的按钮；若输入文本超长，将在提交时给出提示并保留原输入内容。

返回结果支持的 JSON 数据类型包括有限数值、字符串、布尔值、null、普通对象和数组。序列化后的 UTF-8 JSON 总大小上限为 256 KiB，其中 `state` 上限为 64 KiB，嵌套深度上限为 16；表单输入 JSON 大小上限为 64 KiB。函数、undefined 成员、BigInt、循环引用、自定义原型或 `toJSON` 结果均会被拒绝。宿主完成返回数据校验后会保存当次结果，供后续操作使用。

具体实现见 [plugin_view.dart](../../src/Luotopia-app/lib/features/plugins/domain/plugin_view.dart) 及 [plugin_view_content.dart](../../src/Luotopia-app/lib/features/plugins/presentation/plugin_view_content.dart)。

## 宿主 API

以下方法均位于 `context.host` 下。异步宿主调用失败时，返回的 Promise 会以 `Error` 拒绝，其中 `error.message` 为错误码。能力参数的 JSON 大小上限为 256 KiB，并受后续调用配额限制。需要获取返回值或捕获错误的调用应使用 `await`。

### storage

```typescript
storage.get(key: string): Promise<Json>;
storage.set(key: string, value: Json): Promise<void>;
storage.remove(key: string): Promise<void>;
```

使用前需声明 `storage.self` 权限。`get` 可在激活、渲染和动作阶段调用，写入与删除操作仅限 `onAction` 阶段。键名须匹配 `^[a-zA-Z0-9._-]{1,128}$`。存储命名空间由宿主绑定到当前插件，同一插件的多个入口共享同一份存储。

当键不存在时，`get` 返回 `null`；`set` 用于保存 JSON 值，`remove` 用于删除键。SDK 以 `Promise<void>` 表示无业务返回值，当前实现调用成功时返回 `null`。单插件全部存储的 JSON 上限为 1 MiB，单次写入同时受 256 KiB 调用参数限制。保存失败时会保留原有数据；卸载插件默认保留数据，用户可在管理界面中永久删除。

常见错误码包括 `PERMISSION_DENIED`、`INVALID_INPUT`、`RESOURCE_LIMIT_EXCEEDED`、`PLUGIN_DISABLED`、`PERSISTENCE_FAILED` 和 `REVISION_CONFLICT`。

### http.request

```typescript
http.request(request: {
  url: string;
  method: 'GET' | 'POST';
  headers?: { [key: string]: string };
  body?: string;
}): Promise<{
  status: number;
  headers: { [key: string]: string };
  body: string;
}>;
```

使用前需声明 `network.https` 权限，且仅限 `onAction` 阶段调用。请求 URL 长度须在 1～4096 个 UTF-16 代码单元之间，必须使用 HTTPS 协议、443 端口及 `networkHosts` 中声明的精确主机名，且不得包含用户信息和片段。目标域名解析后须为公网地址，重定向过程中也会逐次校验。

请求头最多包含 16 项，仅接受 `Accept`、`Content-Type`、`Accept-Language`（名称不区分大小写），头值最长 1024 个 UTF-16 代码单元且不能含换行符。`body` 为字符串，省略时为空，UTF-8 编码后最多 256 KiB，同时整个请求对象仍受能力参数总量限制。

返回结果中的 `status` 为 HTTP 状态码，遇到 HTTP 错误状态时也会正常返回结果供插件自行判断。响应头仅包含实际存在的 `content-type`、`content-language`、`etag`、`last-modified`。响应体按 UTF-8 解码，非法字节会替换为替代字符。客户端通过独立连接直连网络，请求采用 `identity` 编码并关闭自动解压；发生重定向时沿用原请求方法和请求体。

单次请求超时时间为 10 秒，最多允许 3 次重定向，响应体上限为 1 MiB。当页面关闭、插件失效或动作结束时，宿主会取消未完成的在途请求。

常见错误码对应如下：参数格式错误为 `INVALID_INPUT`；权限、目标地址或请求头不合规为 `PERMISSION_DENIED`；连接、超时或重定向失败为 `NETWORK_ERROR`；响应或资源超额为 `RESOURCE_LIMIT_EXCEEDED`。

### schoolTimetable

```typescript
schoolTimetable.listTimetables(): Promise<{
  id: string; name: string; termLabel: string;
}[]>;
schoolTimetable.getCourses(query: {
  timetableId: string;
  offset?: number;
  limit?: number;
}): Promise<{
  total: number;
  items: {
    id: string;
    title: string;
    location: string;
    instructor: string;
    startAt: string | null;
    endAt: string | null;
  }[];
}>;
```

使用前需声明 `schoolTimetable.read` 权限，仅限 `onAction` 阶段调用，且要求用户已登录武大教务账户。该接口用于读取应用本地已导入的教务课表快照。课表归属记录保存在当前登录会话中，重启应用或切换登录状态后，通常需要在应用中重新导入课表，对应课表才会重新进入可读集合。

`listTimetables` 最多返回 100 个有归属记录的教务课表，结果可为空。调用 `getCourses` 时，`timetableId` 长度为 1～128 个 UTF-16 代码单元且须属于可读集合；`offset` 默认为 0（0～100000 的整数）；`limit` 默认为 50（1～100 的整数）。结果按宿主当前事项顺序分页，`total` 表示该课表的课程总数。时间字段为宿主输出的 ISO 8601 字符串，可为 `null`，时区按字段原值处理。单次课表结果 JSON 上限为 256 KiB。

常见错误码包括 `PERMISSION_DENIED`（权限或服务不可用）、`AUTH_REQUIRED`（未登录）、`INVALID_INPUT`（参数或课表 ID 无效）以及 `RESOURCE_LIMIT_EXCEEDED`（结果过大）。

### openView

```typescript
openView(viewId: string): Promise<void>;
```

该接口仅限 `onAction` 阶段调用，无需额外 manifest 权限，由宿主依据当前贡献的 `allowedViews` 校验目标页面。调用成功时返回 `null` 并记录目标页面（多次成功调用以最后一次记录为准）。当前动作仍须返回有效的 `PluginResult`，之后宿主再以独立实例和初始 `state: null` 打开新页面。

常见错误码包括 `PERMISSION_DENIED`、`PLUGIN_DISABLED`、`CONTRIBUTION_HIDDEN` 和 `PLUGIN_NOT_FOUND`。

### log

```typescript
log(level: 'debug' | 'info' | 'warn' | 'error', message: string): void;
```

当前实现保留了该方法，但会直接丢弃传入内容，调用 `log` 既无日志输出也无回执。调试需结合插件侧自检与宿主已有测试。

宿主能力的具体实现见 [plugin_session.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_session.dart)、[plugin_http.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_http.dart) 及 [plugin_school_timetable.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_school_timetable.dart)。

## 执行与资源配额

为控制插件运行时的内存、并发与执行耗时，系统在各环节设置了如下配额上限：

| 范围 | 配额 |
| --- | --- |
| 一次入口方法调用 | 最多32次宿主能力调用，其中HTTP最多4次 |
| 待处理桥接请求 | 单插件最多16个，全局最多64个 |
| 单轮桥接数据包 | 最多512 Ki个UTF-16代码单元。批量调用的参数还需共同满足此上限 |
| HTTP并发 | 单插件最多2个，全局最多8个 |
| 单动作网络收发 | 累计2 MiB |
| 在途网络缓冲 | 单插件4 MiB，全局16 MiB |
| 外部引擎 | 全局最多4个，同插件最多3个页面实例。每实例串行调用 |
| 单引擎 | QuickJS内存32 MiB，栈1 MiB |
| 执行时间 | 单次 native 执行窗口 100 ms；每次请求累计 JS 执行 500 ms；含异步等待总计 15 秒 |
| 插件命名空间 | 外部活动包、保留包和活动/封存数据按ID去重合计最多16个 |
| 宿主持久化状态 | 最多64 MiB |

当请求达到并发或引擎配额上限时，系统会立即拒绝本次请求。插件卸载后保留的数据仍计入命名空间名额。停用、卸载、更新插件或隐藏入口时，对应的旧实例会失效，旧请求返回的结果也将被丢弃。

上表所列为代码实现中设定的配额预算，设备实际表现与资源释放情况需查阅对应的验证材料。引擎与 JSON 桥的具体实现见 [plugin_engine.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_engine.dart)。

## 错误处理

在`onAction`内捕获宿主抛出的错误，并返回带有提示信息的正常视图，可在出错时保留用户当前输入。

```javascript
try {
  const result = await context.host.schoolTimetable.listTimetables();
  // 使用result生成完整PluginResult。
} catch (error) {
  const message = error.message === 'AUTH_REQUIRED'
    ? '请先在应用中登录武大教务账户。'
    : '读取失败，请检查权限后重试。';
  // 将message和原输入放回完整PluginResult。
}
```

上述代码演示了基本的错误捕获方式，完整的可运行示例见[school-timetable/main.js](../../src/samples/plugins/school-timetable/main.js)。宿主返回`Error`时，会在`message`字段中附带具体错误码；若插件代码自行抛出异常或存在未捕获的Promise拒绝，入口边界会统一将其报告为`SCRIPT_ERROR`，`throw new Error('INVALID_INPUT')`同样适用这一规则。需要向用户展示业务校验提示时，直接返回`text`节点即可。

常见错误码及对应的处理场景如下：

| 错误码 | 作者需要处理的情况 |
| --- | --- |
| `INVALID_PACKAGE`、`PACKAGE_LIMIT_EXCEEDED` | manifest、文件或包大小校验失败 |
| `RESERVED_ID`、`DUPLICATE_CONTRIBUTION` | 身份前缀或贡献ID冲突 |
| `UNSUPPORTED_API`、`UNSUPPORTED_RUNTIME` | 接口版本或运行平台不可用 |
| `PERMISSION_DENIED`、`AUTH_REQUIRED` | 能力、阶段或登录条件未满足 |
| `INVALID_INPUT` | 表单、宿主参数或课表ID无效 |
| `INVALID_VIEW` | 结果结构、节点或JSON预算校验失败 |
| `SCRIPT_ERROR` | 入口脚本抛错或Promise拒绝 |
| `EXECUTION_TIMEOUT`、`MEMORY_LIMIT_EXCEEDED` | 执行或内存预算耗尽，当前实例失败 |
| `RESOURCE_LIMIT_EXCEEDED` | 调用、并发、存储或网络配额耗尽 |
| `NETWORK_ERROR` | 网络、超时或重定向失败 |
| `PLUGIN_DISABLED`、`PLUGIN_NOT_FOUND`、`CONTRIBUTION_HIDDEN` | 插件或当前入口已失效 |
| `PERSISTENCE_FAILED`、`REVISION_CONFLICT`、`UPDATE_FAILED` | 保存、并发修订或更新失败，保留原有效数据或版本 |
| `CORE_PLUGIN_LOCKED` | 宿主核心插件的管理操作被拒绝 |

关于时长计算与输入保留的具体写法，可参考[study-time/main.js](../../src/samples/plugins/study-time/main.js)；在`state`中保存页面状态的写法见[内置library/main.js](../../src/samples/bundled-plugins/library/main.js)。
