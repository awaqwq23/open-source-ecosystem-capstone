# 插件 API 参考（SPI v1）

本手册说明 Luotopia 的 Android 外部 JavaScript 插件接口。首次编写可先参照[插件开发指南](DEVELOPMENT.md)完成打包与导入；核对字段时可对照 [SDK 类型声明](../../src/plugin/luotopia-plugin-sdk/index.d.ts) 和 [SPI v1 规范](SPI-v1.md)。

### 按用途查接口

| 想做什么 | 调用入口 | 清单权限 |
| --- | --- | --- |
| 保存或读取插件自己的数据 | [`storage.get / set / remove`](#storage) | `storage.self` |
| 访问指定网站的 HTTPS 接口 | [`http.request`](#httprequest) | `network.https`，并填写 `networkHosts` |
| 读取用户已经导入的教务课表 | [`schoolTimetable.listTimetables / getCourses`](#schooltimetable) | `schoolTimetable.read` |
| 打开当前插件入口内的另一个页面 | [`openView`](#openview) | 目标页需列入该入口的 `allowedViews` |
| 查看日志接口的行为 | [`log`](#log) | 无 |

## 包与身份

`.luoplugin` 为 ZIP 文件，根目录须恰好包含 UTF-8 编码的 `manifest.json`、`main.js` 和 `LICENSE.txt`，其中脚本与许可证文件须有实际内容，压缩方式使用普通存储或 Deflate。脚本应预先打包为自包含文件，通过 `globalThis.luotopiaPlugin` 提供入口。运行环境为 QuickJS，Web API 已关闭；依赖须随脚本一并打包，网络请求使用 `context.host.http`。

| 文件或资源 | 上限 |
| --- | --- |
| 压缩包 | 5 MiB |
| 解压合计 | 10 MiB |
| `manifest.json` | 64 KiB |
| `main.js` | 2 MiB |
| `LICENSE.txt` | 1 MiB |

包内文件名须精确匹配，manifest 字段和 JSON 键须符合协议。含未知字段、重复 JSON 键、额外文件、目录、链接、加密 ZIP 或非 UTF-8 文本的插件包会被拒绝。包校验实现见 [plugin_package.dart](../../src/Luotopia-app/lib/features/plugins/data/plugin_package.dart)。

## manifest.json

以下字段均须提供；可为空的列表也须写作 `[]`。

| 字段 | 类型和规则 |
| --- | --- |
| `schemaVersion`、`apiVersion` | 均为数字`1` |
| `id` | 1～96字符，匹配`^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`，例如`org.example.study-time`。`luotopia.`前缀由应用保留 |
| `name`、`author`、`license` | 各1～128个UTF-16代码单元 |
| `description` | 1～2000个UTF-16代码单元 |
| `version` | 最长 32 字符，格式为 `major.minor.patch` 三个非负整数，无前导零、预发布或构建标记；更新时新版本号须高于旧版本 |
| `entry` | 固定为`"main.js"` |
| `permissions` | 从`storage.self`、`network.https`、`schoolTimetable.read`中选择，值唯一 |
| `networkHosts` | 最多 16 个不重复的精确 DNS 主机名；非空时须声明 `network.https` |
| `views` | 1～32个唯一局部页面ID |
| `contributions` | 1～32个贡献对象，见下表 |
| `config` | 最多32个配置字段，见后文 |

`networkHosts` 使用小写域名（例如 `api.example.com`）：完整域名最长 253 字符，每段 1～63 字符，顶级域名为 2～63 个英文字母。只填主机名本身，不含协议、路径和端口；子域名与重定向目标均需单独声明。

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
| `id` | 本包内唯一。和页面ID一样，匹配`^[a-z][a-z0-9_-]{0,47}$` |
| `slot` | `navigation`为导航入口，`campusCard`为校园卡片，`settingsRow`为设置行 |
| `title` | 1～64个UTF-16代码单元 |
| `icon` | 下列公开图标名之一 |
| `viewId` | 入口根页面，须在`views`中声明 |
| `allowedViews` | 最多32个唯一页面ID，须含根页面，且全部属于`views` |
| `size`、`color` | 仅校园卡片可填非空值，默认`small`、`sky` |
| `group` | 设置行可填`extensions`。省略或`null`使用默认值 |

可用图标有 `timer`、`tune`、`home`、`list`、`forum`、`school`、`settings`、`book`、`calendar`、`star`、`code`、`cloud`、`chart`、`info`。

可用颜色有 `sky`、`blue`、`green`、`amber`、`purple`、`pink`、`slate`。

宿主为每个贡献生成唯一键 `pluginId/contributionId`，页面路由为 `/plugins/pluginId/contributionId/viewId`。同一页面可供多个贡献复用，由各贡献分别声明 `allowedViews`。页面跳转始终保留当前贡献身份；隐藏入口后，由该入口打开的旧页面也会失效。校园卡片展示宿主绘制的封面，点击后打开插件页面。

### 配置字段

配置项在宿主管理界面中编辑，校验通过后放入 `context.config`。

```typescript
type ConfigField =
  | { key: string; type: 'text'; label: string; default: string; maxLength: number }
  | { key: string; type: 'number'; label: string; default: number; min: number; max: number }
  | { key: string; type: 'boolean'; label: string; default: boolean }
  | { key: string; type: 'choice'; label: string; default: string;
      options: { value: string; label: string }[] };
```

`key` 须唯一且匹配 `^[a-zA-Z][a-zA-Z0-9_]{0,47}$`，`label` 为 1～128 个 UTF-16 代码单元。文本项的 `maxLength` 为 1～4096 的整数，默认文本可为空。数值项的 `min`、`max` 和 `default` 须为有限数值，且满足 `min <= default <= max`。选项含 1～100 项，`value` 唯一，每项的 `value` 和 `label` 均为 1～128 个 UTF-16 代码单元，默认值须在选项之中。普通配置会随应用偏好和备份保存，v1 不提供机密字段类型。

校验实现见[plugin_manifest.dart](../../src/Luotopia-app/lib/features/plugins/domain/plugin_manifest.dart)。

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

在 `main.js` 中为 `globalThis.luotopiaPlugin = { ... }` 赋值。`render` 和 `onAction` 为必需方法，宿主以对象方法形式调用并保留 `this`。

| 阶段 | 调用与可用能力 |
| --- | --- |
| `activate(context)` | 每个页面实例首次打开时执行一次，获 `storage.self` 授权后可读取本插件存储 |
| `render({ state }, context)` | 初始 `state` 为 `null`，后续传入上一次有效结果的状态；可读取本插件存储 |
| `onAction({ actionId, input, state }, context)` | 按钮点击后执行。可使用已授权的存储写入、HTTP、教务课表和页面跳转 |
| `deactivate()` | 空闲实例关闭时尽力调用，预留约 100 ms 清理时间；清理阶段不可调用宿主能力 |

`context` 中的身份、语言、主题和配置由宿主提供，当前页面环境在创建实例时生成（中文语言码映射为 `zh`，其余映射为 `en`）。每个页面实例拥有独立的引擎和 `state`；需跨入口共享的业务数据应存入 `host.storage`。

每次调用均须返回完整的 `{ state, view }`。宿主校验通过后替换上一结果，并按新节点的 `value` 重建表单；因此计算后若需保留输入，应将输入值写回返回的节点中。需要长期保留的数据应在用户操作时主动保存；应用退出或繁忙实例关闭时可能直接终止引擎。

安装试运行使用独立引擎，以默认配置渲染每个贡献的根页面，期间 `storage.get` 返回 `null`。请确保根页面在空存储下可正常完成首次渲染，并在正式运行中逐一检查其余子页面。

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
| `text` | 文字最长4096个UTF-16代码单元，可为空。默认`normal`，`muted`使用弱化色，`error`使用错误色 |
| `input` | 文本输入。`maxLength`为1～4096整数，`value`可为空。`multiline`默认关闭，开启后显示4行输入框 |
| `number` | 数字输入，支持小数和负数。`min`、`max`、`value`有限，且值位于闭区间内 |
| `toggle` | 布尔开关，`value`须为布尔值 |
| `select` | 下拉选择，含 1～100 项。选项 `value` 唯一，当前值须在选项之中；选项的 value/label 各为 1～128 个 UTF-16 代码单元 |
| `button` | 触发`actionId`，默认`primary`，可选`secondary` |
| `list` | 最多200行，行ID在本列表内唯一。title/subtitle各最多4096个UTF-16代码单元，可为空。列表行用于展示 |

`view.title`、节点 ID、动作 ID 和列表行 ID 均为 1～128 个 UTF-16 代码单元，节点 ID 在整个页面内须唯一，字段和按钮的 `label` 为 1～128 个 UTF-16 代码单元。可选节点属性不使用时直接省略；显式传入 `null` 会违反对应的字符串或布尔类型规则。

节点按数组顺序纵向排列，每页最多100个节点。文字、控件、按钮和列表由宿主Flutter组件绘制，沿用应用主题。

点击任意按钮时，`input` 以节点 ID 为键收集当前页面所有 `input`、`number`、`toggle`、`select` 节点的值。宿主会校验字段完整、无额外字段、取值符合各字段规则，且 `actionId` 来自当前有效页面中的按钮。修改输入本身只更新本地表单，点击按钮才调用插件；超长文本在提交时提示并保留原输入。

返回结果支持的 JSON 数据类型包括有限数值、字符串、布尔值、null、普通对象和数组。结果序列化后的 UTF-8 JSON 总量最多 256 KiB，其中 `state` 最多 64 KiB，嵌套深度最多 16；表单输入 JSON 最多 64 KiB。函数、undefined 成员、BigInt、循环引用、自定义原型或 `toJSON` 结果均会被拒绝。宿主校验返回数据后保存当次结果，供下次操作使用。

实现见[plugin_view.dart](../../src/Luotopia-app/lib/features/plugins/domain/plugin_view.dart)及[plugin_view_content.dart](../../src/Luotopia-app/lib/features/plugins/presentation/plugin_view_content.dart)。

## 宿主 API

以下方法位于 `context.host`。异步宿主调用失败时，返回的 Promise 以 `Error` 拒绝，`error.message` 即错误码。能力参数 JSON 最多 256 KiB，并受后文的调用配额限制。需要获取结果或处理错误的调用应使用 `await`。

### storage

```typescript
storage.get(key: string): Promise<Json>;
storage.set(key: string, value: Json): Promise<void>;
storage.remove(key: string): Promise<void>;
```

需声明 `storage.self` 权限。`get` 可在激活、渲染和动作阶段调用，写入和删除仅限 `onAction` 阶段。键名须匹配 `^[a-zA-Z0-9._-]{1,128}$`。命名空间由宿主绑定到当前插件，同一插件的多个入口共享同一份存储。

`get` 在键不存在时返回 `null`；`set` 保存 JSON 值，`remove` 删除键。SDK 以 `Promise<void>` 表示无业务返回值，当前实现调用成功时返回 `null`。单插件全部存储 JSON 最多 1 MiB，单次写入还受 256 KiB 调用参数限制。保存失败时保留旧数据；卸载默认保留数据，用户可在管理界面永久删除。

常见错误包括 `PERMISSION_DENIED`、`INVALID_INPUT`、`RESOURCE_LIMIT_EXCEEDED`、`PLUGIN_DISABLED`、`PERSISTENCE_FAILED`、`REVISION_CONFLICT`。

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

需声明 `network.https` 权限，仅限 `onAction` 阶段调用。URL 长度为 1～4096 个 UTF-16 代码单元，须使用 HTTPS、443 端口及 `networkHosts` 中声明的精确主机名，不含用户信息和片段。目标域名解析后须为公网地址，重定向会逐次检查。

请求头最多 16 项，仅接受 `Accept`、`Content-Type`、`Accept-Language`（名称不区分大小写）；值最长 1024 个 UTF-16 代码单元且不含换行。`body` 为字符串，省略时为空，UTF-8 编码最多 256 KiB。整个请求对象仍受能力参数总量限制。

返回结果中的 `status` 为 HTTP 状态码，HTTP 错误状态也会正常返回结果供插件判断。响应头仅包含实际存在的 `content-type`、`content-language`、`etag`、`last-modified`。响应体按 UTF-8 解码，非法字节替换为替代字符。客户端使用独立连接直连网络，请求 `identity` 编码并关闭自动解压；重定向沿用原请求方法和请求体。

单次请求超时为 10 秒，最多 3 次重定向，响应体最多 1 MiB。页面关闭、插件失效或动作结束时，会取消未完成的在途请求。

参数格式错误对应 `INVALID_INPUT`；权限、目标地址或请求头不合规对应 `PERMISSION_DENIED`；连接、超时或重定向失败对应 `NETWORK_ERROR`；响应或资源超额对应 `RESOURCE_LIMIT_EXCEEDED`。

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

需声明 `schoolTimetable.read` 权限，仅限 `onAction` 阶段调用，且用户须已登录武大教务账户。该接口读取应用本地已导入的教务课表快照。当前课表归属记录保存在登录会话内；重启应用或切换登录状态后，通常需在应用中重新导入课表，对应课表才会重新进入可读集合。

`listTimetables` 最多返回 100 个有归属记录的教务课表，结果可为空。`getCourses` 的 `timetableId` 为 1～128 个 UTF-16 代码单元，须属于可读集合；`offset` 默认 0，为 0～100000 的整数；`limit` 默认 50，为 1～100 的整数。结果按宿主当前事项顺序分页，`total` 为该课表的课程总数。时间字段为宿主输出的 ISO 8601 字符串，可为 `null`，时区按字段原值处理。单次课表结果 JSON 最多 256 KiB。

常见错误包括 `PERMISSION_DENIED`（权限或服务不可用）、`AUTH_REQUIRED`（未登录）、`INVALID_INPUT`（参数或课表ID无效）、`RESOURCE_LIMIT_EXCEEDED`（结果过大）。

### openView

```typescript
openView(viewId: string): Promise<void>;
```

仅限 `onAction` 阶段调用，无需额外 manifest 权限，由宿主按当前贡献的 `allowedViews` 校验目标页面。调用成功时返回 `null` 并记录目标页面（多次成功调用以最后记录的目标为准）；当前动作仍须返回有效的 `PluginResult`，随后宿主再以独立实例和初始 `state: null` 打开新页面。

常见错误包括 `PERMISSION_DENIED`、`PLUGIN_DISABLED`、`CONTRIBUTION_HIDDEN`、`PLUGIN_NOT_FOUND`。

### log

```typescript
log(level: 'debug' | 'info' | 'warn' | 'error', message: string): void;
```

当前实现保留此方法但直接丢弃传入内容，调用 `log` 无日志输出也无回执。调试需结合插件侧自检与宿主已有测试。

宿主能力实现见[plugin_session.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_session.dart)、[plugin_http.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_http.dart)及[plugin_school_timetable.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_school_timetable.dart)。

## 执行与资源配额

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

达到并发或引擎配额上限时会立即拒绝本次请求。卸载后保留的数据仍占命名空间名额。停用、卸载、更新插件或隐藏入口会使相应旧实例失效，旧请求的结果会被丢弃。

上表数值为实现中设定的配额预算，设备表现与资源释放的实测记录请查阅对应验证材料。引擎与 JSON 桥实现见 [plugin_engine.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_engine.dart)。

## 错误处理

在`onAction`中捕获宿主错误并返回带提示的正常视图，可以保留用户输入。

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

上例展示捕获方式，完整可运行示例见[school-timetable/main.js](../../src/samples/plugins/school-timetable/main.js)。宿主返回的`Error`在`message`中给出错误码；作者自行抛出的异常或未捕获的Promise拒绝会在入口边界统一报告为`SCRIPT_ERROR`，`throw new Error('INVALID_INPUT')`也遵循这一规则。需向用户提示业务校验错误时，直接返回`text`节点更合适。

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

时长计算与保留输入的写法见[study-time/main.js](../../src/samples/plugins/study-time/main.js)；在`state`中保存页面状态的写法见[内置library/main.js](../../src/samples/bundled-plugins/library/main.js)。
