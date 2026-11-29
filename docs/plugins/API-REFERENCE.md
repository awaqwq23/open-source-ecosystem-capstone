# 插件 API 参考（SPI v1）

这份手册对应 Luotopia 的 Android 外部 JavaScript 插件。写第一个插件可先跟着[插件开发指南](DEVELOPMENT.md)完成打包和导入。检查字段时可对照 [SDK 类型声明](../../src/plugin/luotopia-plugin-sdk/index.d.ts)和 [SPI v1 规范](SPI-v1.md)。

### 按用途查接口

| 想做什么 | 调用入口 | 清单权限 |
| --- | --- | --- |
| 保存或读取插件自己的数据 | [`storage.get / set / remove`](#storage) | `storage.self` |
| 访问指定网站的 HTTPS 接口 | [`http.request`](#httprequest) | `network.https`，并填写 `networkHosts` |
| 读取用户已经导入的教务课表 | [`schoolTimetable.listTimetables / getCourses`](#schooltimetable) | `schoolTimetable.read` |
| 打开当前插件入口内的另一个页面 | [`openView`](#openview) | 目标页需列入该入口的 `allowedViews` |
| 查看日志接口的行为 | [`log`](#log) | 无 |

## 包与身份

`.luoplugin`是ZIP文件，根目录恰好包含UTF-8编码的`manifest.json`、`main.js`和`LICENSE.txt`。脚本与许可须有实际内容。使用普通存储或Deflate压缩。脚本应提前打包为自包含文件，通过`globalThis.luotopiaPlugin`提供入口。运行环境为QuickJS，Web API关闭。依赖随脚本打包，网络使用`context.host.http`。

| 文件或资源 | 上限 |
| --- | --- |
| 压缩包 | 5 MiB |
| 解压合计 | 10 MiB |
| `manifest.json` | 64 KiB |
| `main.js` | 2 MiB |
| `LICENSE.txt` | 1 MiB |

包内文件名精确匹配，manifest字段和JSON键须符合协议。未知字段、重复JSON键、额外文件、目录、链接、加密ZIP和非UTF-8文本会被拒绝。包校验实现见[plugin_package.dart](../../src/Luotopia-app/lib/features/plugins/data/plugin_package.dart)。

## manifest.json

以下字段均需提供，可为空的列表也写成`[]`。

| 字段 | 类型和规则 |
| --- | --- |
| `schemaVersion`、`apiVersion` | 均为数字`1` |
| `id` | 1～96字符，匹配`^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`，例如`org.example.study-time`。`luotopia.`前缀由应用保留 |
| `name`、`author`、`license` | 各1～128个UTF-16代码单元 |
| `description` | 1～2000个UTF-16代码单元 |
| `version` | 最长32字符，`major.minor.patch`三个非负整数，无前导零、预发布或构建标记。更新版本须更高 |
| `entry` | 固定为`"main.js"` |
| `permissions` | 从`storage.self`、`network.https`、`schoolTimetable.read`中选择，值唯一 |
| `networkHosts` | 最多16个唯一的精确DNS主机名。非空时须声明`network.https` |
| `views` | 1～32个唯一局部页面ID |
| `contributions` | 1～32个贡献对象，见下表 |
| `config` | 最多32个配置字段，见后文 |

`networkHosts`使用小写域名，例如`api.example.com`。整名最长253字符，每段1～63字符，顶级域名为2～63个英文字母。填写主机名本身，省去协议、路径和端口。子域名和重定向目标都需要各自声明。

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

宿主生成贡献唯一键`pluginId/contributionId`，页面路由为`/plugins/pluginId/contributionId/viewId`。同一页面可供多个贡献使用，各贡献分别声明`allowedViews`。页面跳转始终保留当前贡献身份。隐藏入口后，该入口打开的旧页面也会失效。校园卡片显示宿主绘制的封面，点击后打开插件页面。

### 配置字段

配置由宿主管理界面编辑，校验后放入`context.config`。

```typescript
type ConfigField =
  | { key: string; type: 'text'; label: string; default: string; maxLength: number }
  | { key: string; type: 'number'; label: string; default: number; min: number; max: number }
  | { key: string; type: 'boolean'; label: string; default: boolean }
  | { key: string; type: 'choice'; label: string; default: string;
      options: { value: string; label: string }[] };
```

`key`唯一且匹配`^[a-zA-Z][a-zA-Z0-9_]{0,47}$`。`label`为1～128个UTF-16代码单元。文本`maxLength`为1～4096的整数，默认文本可为空。数值的`min`、`max`和`default`须有限，且`min <= default <= max`。选项1～100项，`value`唯一，选项的`value`和`label`均为1～128个UTF-16代码单元，默认值须属于选项。普通配置会随偏好和备份保存，v1没有秘密字段类型。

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

在`main.js`赋值`globalThis.luotopiaPlugin = { ... }`。`render`和`onAction`必需，宿主以对象方法方式调用，保留`this`。

| 阶段 | 调用与可用能力 |
| --- | --- |
| `activate(context)` | 每个页面实例首次打开时执行一次，获 `storage.self` 授权后可读取本插件存储 |
| `render({ state }, context)` | 初始`state`为`null`。随后接收最后一次有效结果的状态，可读取本插件存储 |
| `onAction({ actionId, input, state }, context)` | 按钮点击后执行。可使用已授权的存储写入、HTTP、教务课表和页面跳转 |
| `deactivate()` | 空闲实例关闭时尽力调用，约100 ms清理时间。清理阶段宿主能力不可用 |

`context`的身份、语言、主题和配置由宿主提供。当前页面环境在创建实例时生成。中文语言码映射为`zh`，其余映射为`en`。每个页面实例有独立引擎和`state`，需要跨入口共享的业务数据存入`host.storage`。

每次返回完整的`{ state, view }`。宿主验证成功后替换上一结果，并按新节点的`value`重建表单。因此，计算后想保留输入，应把输入值放回返回的节点中。需要长期保留的数据应在用户操作时主动保存。应用退出或繁忙实例关闭时可能直接结束引擎。

安装试运行使用独立引擎，以默认配置渲染每个贡献的根页面，`storage.get`返回`null`。作者应让空存储的首次渲染可用。其他子页面也应在正式运行中逐一检查。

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
| `select` | 下拉选择。1～100项，选项`value`唯一，当前值属于选项。选项value/label各1～128个UTF-16代码单元 |
| `button` | 触发`actionId`，默认`primary`，可选`secondary` |
| `list` | 最多200行，行ID在本列表内唯一。title/subtitle各最多4096个UTF-16代码单元，可为空。列表行用于展示 |

`view.title`、节点ID、动作ID和列表行ID均为1～128个UTF-16代码单元。节点ID在整个页面内唯一。字段和按钮的`label`为1～128个UTF-16代码单元。可选节点属性省略即可。显式`null`会违反对应的字符串或布尔类型规则。

节点按数组顺序纵向排列，每页最多100个节点。文字、控件、按钮和列表由宿主Flutter组件绘制，沿用应用主题。

点击任意按钮时，`input`包含当前页面所有`input`、`number`、`toggle`、`select`节点，以节点ID为键。宿主校验字段完整、无额外字段、值符合各字段规则，且`actionId`来自当前有效页面中的按钮。修改输入本身只更新表单，点击按钮才调用插件。超长文本在提交时提示，保留原输入。

结果支持的 JSON 数据类型有有限数值、字符串、布尔、null、普通对象和数组。结果总UTF-8 JSON最多256 KiB，`state`最多64 KiB，嵌套深度最多16。表单输入JSON最多64 KiB。函数、undefined成员、BigInt、循环引用、自定义原型或`toJSON`结果会被拒绝。宿主校验返回数据，并保存当时的值供下次操作使用。

实现见[plugin_view.dart](../../src/Luotopia-app/lib/features/plugins/domain/plugin_view.dart)及[plugin_view_content.dart](../../src/Luotopia-app/lib/features/plugins/presentation/plugin_view_content.dart)。

## 宿主 API

以下方法位于`context.host`。异步宿主调用失败时Promise以`Error`拒绝，`error.message`为错误码。能力参数JSON最多256 KiB，并受后文的调用配额限制。需要结果或错误处理的调用应使用`await`。

### storage

```typescript
storage.get(key: string): Promise<Json>;
storage.set(key: string, value: Json): Promise<void>;
storage.remove(key: string): Promise<void>;
```

需要`storage.self`。`get`可在激活、渲染和动作阶段调用。写入和删除限`onAction`。键匹配`^[a-zA-Z0-9._-]{1,128}$`。命名空间由宿主绑定到当前插件，多个入口共享同一份存储。

`get`在键不存在时返回`null`。`set`保存JSON值，`remove`删除键。SDK以`Promise<void>`表示无业务返回值，目前调用成功时，返回值为`null`。单插件全部存储JSON最多1 MiB，单次写入还受256 KiB调用参数限制。保存失败时保留旧数据。卸载默认保留数据，用户可在管理界面永久删除。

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

需要`network.https`，限`onAction`。URL长1～4096个UTF-16代码单元，使用HTTPS、443端口及`networkHosts`中的精确主机，省去用户信息和片段。目标解析后须为公网地址，重定向逐次检查。

请求头最多16项，仅接受`Accept`、`Content-Type`、`Accept-Language`，名称大小写均可。值最长1024个UTF-16代码单元，且无换行。`body`为字符串，省略时为空，UTF-8最多256 KiB。整个请求对象仍受能力参数总量限制。

返回`status`为HTTP状态码，HTTP错误状态也返回结果供作者判断。返回头只包含存在的`content-type`、`content-language`、`etag`、`last-modified`。响应体按UTF-8解码，非法字节替换为替代字符。客户端使用独立连接，直接联网，请求`identity`编码，自动解压关闭。重定向沿用原方法和请求体。

每次请求最多10秒，最多3次重定向，响应体最多1 MiB。页面关闭、插件失效或动作结束时取消在途请求。

参数格式错误为`INVALID_INPUT`。权限、目标或请求头问题为`PERMISSION_DENIED`。连接、超时或重定向失败为`NETWORK_ERROR`。响应或资源超额为`RESOURCE_LIMIT_EXCEEDED`。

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

需要`schoolTimetable.read`，限`onAction`，并需用户已登录武大教务账户。读取应用已导入的本地教务课表快照。当前归属记录保存在登录会话内，重新启动应用或切换登录状态后，通常需要在应用中重新导入课表，才能重新进入可读集合。

`listTimetables`最多返回100个有归属的教务课表，可为空。`getCourses`的`timetableId`为1～128个UTF-16代码单元，须属于可读集合。`offset`默认0，为0～100000整数。`limit`默认50，为1～100整数。结果按宿主当前事项顺序分页，`total`为该课表的课程总数。时间为宿主输出的ISO 8601字符串，可为`null`。按字段原值处理时区。单次课表结果JSON最多256 KiB。

常见错误包括 `PERMISSION_DENIED`（权限或服务不可用）、`AUTH_REQUIRED`（未登录）、`INVALID_INPUT`（参数或课表ID无效）、`RESOURCE_LIMIT_EXCEEDED`（结果过大）。

### openView

```typescript
openView(viewId: string): Promise<void>;
```

限`onAction`，使用当前贡献的`allowedViews`校验目标。无需额外manifest权限。成功时记录目标页面，待当前动作返回有效`PluginResult`后，宿主再打开新页面。新页面有自己的实例和初始`state: null`。因此调用后仍须返回有效结果。多个成功调用会以最后记录的目标为准。目前调用成功时，返回值为`null`。

常见错误包括 `PERMISSION_DENIED`、`PLUGIN_DISABLED`、`CONTRIBUTION_HIDDEN`、`PLUGIN_NOT_FOUND`。

### log

```typescript
log(level: 'debug' | 'info' | 'warn' | 'error', message: string): void;
```

当前实现保留此方法并丢弃内容。调试需要使用作者侧检查和宿主已有测试。调用`log`没有日志输出回执。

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
| 执行时间 | 单次native执行窗口100 ms。每请求累计JS工作500 ms。含异步等待总15秒 |
| 插件命名空间 | 外部活动包、保留包和活动/封存数据按ID去重合计最多16个 |
| 宿主持久化状态 | 最多64 MiB |

达到并发或引擎配额时立即拒绝本次申请。保留的卸载数据仍占命名空间名额。停用、卸载、更新或隐藏入口会使相应旧实例失效，旧请求的结果会被丢弃。

这些数值是实现中的预算。设备表现和资源释放的实测记录应查对应验证材料。引擎与JSON桥实现见[plugin_engine.dart](../../src/Luotopia-app/lib/features/plugins/runtime/plugin_engine.dart)。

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

上例展示捕获方式，完整可运行示例见[school-timetable/main.js](../../src/samples/plugins/school-timetable/main.js)。宿主返回的`Error`提供`message`错误码。作者自己抛出的异常或未捕获的Promise拒绝在入口边界统一报告为`SCRIPT_ERROR`。`throw new Error('INVALID_INPUT')`也遵循这一规则。需要向用户说明业务校验错误时，返回`text`节点更合适。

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

学习计算与保留输入写法见[study-time/main.js](../../src/samples/plugins/study-time/main.js)。在`state`中保存页面状态的写法见[内置library/main.js](../../src/samples/bundled-plugins/library/main.js)。
