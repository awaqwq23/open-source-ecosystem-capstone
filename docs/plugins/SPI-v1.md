# Luotopia 插件 SPI v1 接口设计

**状态**：本文件为 2026-11-21 实现契约，已与当前 App 及独立 SDK 对齐，但尚未完成全部验收。

**平台能力边界**：外部 JavaScript 执行目前仅对 Android 平台开放；其余平台继续保留原有内置功能与插件管理能力，若尝试进行外部导入或执行，接口将返回 `UNSUPPORTED_RUNTIME`。

**待验收项**：真机测试、资源故障处理、发行包导入及视觉检查等内容，仍须依据第 9 节的要求逐项完成取证。

**相关文档**：项目需求与默认模块清单见 [系统插件重构设计](../superpowers/specs/2026-11-21-system-plugin-design.md)。

## 1. 契约边界

系统将插件的贡献位置统一为三类：`navigation`、`campusCard` 和 `settingsRow`。内置原生插件与外部 JavaScript 插件使用统一的身份标识、贡献声明、管理状态和错误语义。两者在内部实现上存在明确边界：原生插件可直接复用现有的 Flutter Widget，外部插件包则只能通过 JSON 协议与宿主能力通信。

宿主启动时依次完成三项初始化操作：注册受信任的内置目录、读取已校验的外部插件包索引，并根据用户配置生成上述三个入口集合。外部插件采用按需激活机制，宿主在启动阶段不会无条件执行所有插件包；用户导入新插件后，系统直接更新注册表与界面，无需重新编译 App。

在生命周期管理上，插件的发现、校验、启用、渲染与交互五个阶段相互独立，各自单独报告失败状态。导航项注册完成仅代表入口已加载，不能等同于插件业务逻辑运行成功。

## 2. 包格式与 manifest

插件包采用 ZIP 压缩格式，文件扩展名为 `.luoplugin`，内部文本统一使用 UTF-8 编码。首版包内仅允许包含以下 3 个文件：

```text
study-time.luoplugin
├─ manifest.json
├─ main.js                 # 自包含JavaScript，导出约定全局对象
└─ LICENSE.txt             # 作者提供的许可说明
```

图标目前仅支持宿主公开的图标名，不支持加载外部字体、HTML、SVG 或原生库。脚本可由作者通过构建工具预先打包，但 App 不会执行 npm 安装，也不会在运行时下载模块；同时只接受源码，不接受与引擎版本绑定的 JS 字节码。

```json
{
  "schemaVersion": 1,
  "id": "org.example.study-time",
  "name": "学习时长统计",
  "version": "1.0.0",
  "apiVersion": 1,
  "entry": "main.js",
  "description": "统计输入的学习时长",
  "author": "示例作者",
  "license": "MIT",
  "permissions": ["storage.self"],
  "networkHosts": [],
  "views": ["main", "preferences"],
  "contributions": [
    {"id":"tab", "slot":"navigation", "title":"学习统计", "icon":"timer", "viewId":"main", "allowedViews":["main"]},
    {"id":"card", "slot":"campusCard", "title":"学习统计", "icon":"timer", "viewId":"main", "allowedViews":["main"], "size":"small", "color":"sky"},
    {"id":"settings", "slot":"settingsRow", "title":"学习统计设置", "icon":"tune", "viewId":"preferences", "allowedViews":["preferences"], "group":"extensions"}
  ],
  "config": [
    {"key":"targetMinutes", "type":"number", "label":"目标分钟数", "default":120, "min":1, "max":1440}
  ]
}
```

### 核心规范与约束

- **标识与唯一键**：`id` 须采用小写反向域名形式，最长 96 字符并符合 `^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`，禁止使用 `luotopia.` 保留前缀；显示名与作者字段不作为身份凭据。贡献 ID 与 viewId 须符合 `^[a-z][a-z0-9_-]{0,47}$`，唯一键由宿主按 `pluginId/contributionId` 计算生成，插件包不可指定其他插件的键。
- **版本与严格匹配**：首版 `schemaVersion=1` 与 `apiVersion=1` 必须精确匹配，遇到未知能力或节点类型直接拒绝，不作猜测执行。`version` 采用发布版 `major.minor.patch` 三个非负整数格式（最长 32 字符），不接受前导零或预发布标识，更新时必须提供更高版本号；该规则仅用于首版确定性版本比较，不作为完整 SemVer 解析器。
- **包结构与安全限制**：`entry` 固定为 `main.js`。包内条目不得包含路径穿越、绝对路径、盘符、反斜杠或符号链接，也不允许重复或大小写等价的条目。
- **体积与数量上限**：首版包必须恰好包含上述 3 个文件，其中压缩包不超过 5MiB，解压总量不超过 10MiB，manifest 不超过 64KiB，脚本不超过 2MiB，LICENSE.txt 不超过 1MiB；脚本与许可文件不能仅含空白字符或 BOM。解压时按实际读取字节数统计，不信任 ZIP 头声称的大小；manifest 拒绝重复 JSON 键。按 pluginId 去重后，活动包、保留包元信息、活动数据与封存数据合计最多占用 16 个命名空间（卸载后保留的数据仍占名额），整个插件状态文件上限为 64MiB；可在插件管理的“待重新导入”行永久删除不再需要的保留数据以释放名额。
- **宿主字段与贡献隔离**：外部包不能提供 `core`、`nativeBuilder`、`route`、`protected` 等宿主字段，外部贡献只能指向本包声明的 viewId。每个贡献必须声明 `allowedViews`，包含自身的根 viewId 且仅引用包内 views；子页面导航继承当前贡献身份，共享页面须由多个贡献分别显式允许，隐藏其中某个入口不会关闭其他合法共享入口。
- **设置组与卡片支持**：外部插件的 `group` 仅允许使用 `extensions`，内置设置组由宿主定义。卡片 `size` 仅支持 `small` 和 `wide`，新增贡献的默认值在安装预览阶段确认。
- **列表容量与字符串长度**：views 为 1..32 项，单包贡献为 1..32 项，每个 allowedViews 最多 32 项，config 最多 32 项，networkHosts 最多 16 项，且各 ID 列表不可重复。name、author、license 长度为 1..128 个 UTF-16 代码单元，description 为 1..2000，贡献 title 为 1..64，配置 label 及选项 value/label 为 1..128；Dart、JavaScript 与 SDK 的 Python 工具均按 UTF-16 计数。
- **图标、颜色与配置项**：公开图标范围为 `timer,tune,home,list,forum,school,settings,book,calendar,star,code,cloud,chart,info`，颜色范围为 `sky,blue,green,amber,purple,pink,slate`，可选字段 size、color、group 缺省或为 null 时使用默认值。配置字段支持 `text`、`number`、`boolean`、`choice`，共同字段为 key、type、label、default，其中 key 须符合 `^[a-zA-Z][a-zA-Z0-9_]{0,47}$` 且唯一。各类型约束如下：text 须提供 1..4096 的 maxLength（default 允许空串）；number 须提供有限 min/max 且 default 位于闭区间内；boolean 的 default 必须为布尔值；choice 须包含 1..100 个 `{value,label}` 选项，value 唯一且 default 属于其中。v1 不支持秘密配置字段，避免插件将 Token 写入普通偏好或备份。
- **网络主机白名单**：`networkHosts` 仅在声明 `network.https` 时生效，须填写规范小写的精确 DNS 主机名，不接受通配符、IP、URL、端口或尾点；整名最长 253 字符，每段 1..63 字符，当前顶级域名仅接受 2..63 个英文字母。

## 3. 外部 provider 方法

`main.js` 需要定义 `globalThis.luotopiaPlugin` 对象。宿主既不通过反射查找任意函数名，也不执行插件包自带的初始化 Shell 命令。

```typescript
type Json = null | boolean | number | string | Json[] | { [key: string]: Json };

interface PluginContext {
  pluginId: string;                // 宿主绑定，插件不能变更身份
  contributionId: string;          // 当前入口的局部ID
  viewId: string;
  locale: "zh" | "en";
  theme: "light" | "dark";
  config: { [key: string]: Json };  // 宿主按schema校验后的配置
  host: HostApi;
}

interface RenderRequest {
  state: Json;                    // 当前view实例内状态，初始null
}

interface ActionRequest {
  actionId: string;                // 来自最后一次有效view中的按钮
  input: { [fieldId: string]: Json }; // 当前表单已校验输入
  state: Json;
}

interface PluginResult {
  state: Json;                    // 新view状态，仅接受JSON兼容值
  view: PluginView;
}

interface LuotopiaPlugin {
  apiVersion: 1;
  activate?(context: PluginContext): void | Promise<void>;
  render(request: RenderRequest, context: PluginContext): PluginResult | Promise<PluginResult>;
  onAction(request: ActionRequest, context: PluginContext): PluginResult | Promise<PluginResult>;
  deactivate?(): void | Promise<void>;
}
```

### 生命周期与方法约束

- `activate`：每次打开入口时，宿主会在该页面的新引擎中调用一次此方法，随后调用 `render`。在安装和更新阶段，宿主也会为每个贡献入口单独加载脚本，使用该入口的 `contributionId` 和根 `viewId` 依次试运行这两个方法。试运行期间，仅允许已获得存储权限的插件读取空存储。宿主会在释放当前引擎后再检查下一个入口；只要任一入口试运行失败，安装或更新就会立即终止，已安装的旧版本保持可用。
- `render`：以只读方式生成当前声明的 view。该方法允许读取插件自身数据，但禁止发起网络请求、写入存储或执行导航。界面不会在每次 Flutter build 时重复执行脚本，仅在进入页面、显式刷新或配置变更时调用。
- `onAction`：由明确的用户操作触发，可使用已授权的能力，并返回新状态与完整的新 view。宿主会重新校验输入、actionId、插件状态及授权情况，不信任脚本传回的身份信息。
- `deactivate`：用于尽力清理资源，并设有独立的清理时限，宿主关闭引擎不依赖插件主动配合。进程退出时不保证一定会调用该方法，因此需要保留的业务状态应通过 `host.storage` 主动保存。

### 状态隔离与异常处理

- 同一 view 实例会串行处理动作并防止重复提交。引擎使用宿主请求序号，`PluginSession` 对象绑定贡献身份与 generation，不向插件开放自报身份的参数。插件卸载、停用或更新后，旧 generation 产生的结果一律丢弃，不会写回新实例。
- 同一插件包的多个入口可以拥有多个 view 实例，state 按 instance 隔离，实例之间仅通过该插件自身的 storage 共享信息。渲染器生成的输入不包含其他表单或账户字段。
- 初始化、方法调用或 Promise 抛出的异常都会被转换为统一错误，不向普通用户直接展示堆栈信息或用户输入内容。

## 4. 原生界面协议

宿主负责绘制导航、卡片与设置行的外层外观，外部脚本仅描述内容与交互，不提供任意 CSS、Flutter 构造器或 HTML。

```typescript
interface PluginView {
  title: string;
  nodes: ViewNode[];
}

type ViewNode =
  | {type:"text"; id:string; text:string; tone?:"normal"|"muted"|"error"}
  | {type:"input"; id:string; label:string; value:string; maxLength:number; multiline?:boolean}
  | {type:"number"; id:string; label:string; value:number; min:number; max:number}
  | {type:"toggle"; id:string; label:string; value:boolean}
  | {type:"select"; id:string; label:string; value:string; options:{value:string;label:string}[]}
  | {type:"button"; id:string; label:string; actionId:string; style?:"primary"|"secondary"}
  | {type:"list"; id:string; items:{id:string;title:string;subtitle?:string}[]};
```

`view` 由宿主复用现有的设置、卡片与表单组件进行渲染，颜色引用宿主主题。校园卡片封面采用 manifest 声明与用户覆盖配置，短按后再打开插件 `view`，避免列表中的每张卡片直接运行脚本或抢占手势；原内置天气卡作为例外，继续使用原生实时组件。

协议对返回数据与界面结构设置了严格边界：

- **容量与深度**：单个 `view` 最多包含 100 个节点，`list` 最多包含 200 行；总返回 JSON 不超过 256KiB，嵌套深度不超过 16。
- **类型与唯一性**：所有数值必须为有限数，所有节点 ID 全局唯一，列表行 ID 在所属列表内唯一，字段 ID 与动作 ID 均不得为空。解析时拒绝未知字段、未知节点、函数、循环对象、`BigInt`、`NaN`、`Infinity` 以及带有自定义原型或 `toJSON` 的结果。
- **表单与输入**：`input` 的 `maxLength` 须为 1..4096 个 UTF-16 代码单元，表单总量为 64KiB。提交时必须完整提供当前 `view` 的所有表单字段，不得夹带其他字段；超限输入应给出提示，禁止截断业务输入后静默执行。
- **字段长度与取值**：`view.title`、节点 ID、动作 ID、列表行 ID、表单/按钮 `label` 以及 `select` 选项的 `value` 和 `label` 长度均为 1..128 个 UTF-16 代码单元；`text` 与列表 `title`/`subtitle` 最多 4096 个 UTF-16 代码单元。`select` 选项为 1..100 项且 `value` 唯一。`number` 的 `min`、`max`、`value` 须为有限数且 `value` 位于 `[min, max]` 闭区间内；`toggle` 的 `value` 必须为布尔值，`select` 的 `value` 必须属于 `options`。

`state`仅限 JSON 且不超过 64KiB，禁止脚本注入 Widget 引用。v1 版本不支持递归任意组件树、任意布局脚本或自定义手势。宿主在校验通过后保存不可变快照，解析完成后无法再通过原始 `Map` 或 `List` 修改已校验的界面。

## 5. 宿主能力 HostApi

```typescript
interface HostApi {
  storage: {
    get(key: string): Promise<Json>;
    set(key: string, value: Json): Promise<void>;
    remove(key: string): Promise<void>;
  };
  http: {
    request(request: {
      url: string;
      method: "GET" | "POST";
      headers?: { [key: string]: string };
      body?: string;
    }): Promise<{status:number; headers:{[key:string]:string}; body:string}>;
  };
  openView(viewId: string): Promise<void>;
  log(level: "debug" | "info" | "warn" | "error", message: string): void;
}
```

| 方法 | 权限/规则 | 失败 |
| --- | --- | --- |
| `storage.get` | `storage.self`；本插件命名空间；不存在返回null | 越权/键非法/读取失败 |
| `storage.set/remove` | `storage.self`；仅用户动作阶段；每插件最多1MiB；原子写入 | 超额/保存失败；原值保留 |
| `schoolTimetable.listTimetables/getCourses` | `schoolTimetable.read`，限用户操作，读取本次登录会话下本人已导入的教务课表。字段与分页见 SDK 的 index.d.ts | 未授权、未登录、无归属记录 |
| `http.request` | `network.https`；仅用户动作阶段；精确域名授权 | 拒绝域名/超时/取消/响应超限 |
| `openView` | 仅用户动作阶段；继承当前贡献，只进入其allowedViews | view不属于当前贡献/贡献隐藏/插件已停用 |
| `log` | 当前桥接保留方法但直接丢弃插件提供的日志内容，不转交应用日志 | 无日志交付保证 |

### 存储与网络约定

- **存储键与命名空间**：存储 key 仅允许 `[a-zA-Z0-9._-]`，长度限制为 1—128 字符，不可用作文件路径。宿主通过当前活动插件绑定命名空间，不采信请求中自报的 `pluginId`。
- **HTTP 请求限制**：默认超时 10 秒，最多跟随 3 次重定向；请求体上限 256KiB，响应上限 1MiB。HTTPS 仅开放 443 端口。请求中禁止携带用户信息字段、任意 `Host`/`Cookie`/`Authorization` 头、代理参数或调用方指定的 IP 地址。
- **DNS 与重定向校验**：请求前解析目标主机的全部 IP 并拒绝非公网地址；建立连接时使用已校验的 IP，并在 TLS 握手中继续核对原主机名，以防 DNS 重绑定。每次重定向均重新执行域名、地址与权限检查，返回头会过滤 `Set-Cookie` 等凭据字段。
- **网络隔离与生命周期**：不复用应用带登录态的 HTTP 客户端或 WebView Cookie，也不向插件暴露未受控的 `fetch`、`XMLHttpRequest` 或网络模块，所有网络访问必须经由 `host.http`。当 view 停用、超时或销毁时，宿主会取消其在途请求；完成回调中会再次核对 `generation`，防止已取消请求的结果写回。

### 资源配额与能力边界

- **调用与并发上限**：单次请求最多触发 32 次能力调用，其中 HTTP 请求最多 4 次。HTTP 并发数限制为单插件最多 2 个、全局最多 8 个；待处理桥接请求限制为单插件最多 16 个、全局最多 64 个。超出上述上限时立即返回 `RESOURCE_LIMIT_EXCEEDED`，不作无限排队。
- **流量与缓冲限额**：单次动作累计网络收发最多 2MiB；在途网络缓冲上限为单插件 4MiB、全局 16MiB。流量按流式实际字节计费，并在读取完整响应前执行限额检查。
- **引擎与实例上限**：系统同时最多运行 4 个外部引擎，每个引擎一次仅处理一个请求，单个插件最多创建 3 个 view 实例。达到上限时直接拒绝新激活并提示用户关闭一个插件，不自动驱逐已有实例或丢弃输入。总额度覆盖所有插件，不仅依赖单引擎 32MiB 的限制。
- **配额管理与首版说明**：配额由宿主持有的 `pluginId` 和 `requestId` 计数，脚本无法重置；请求完成、取消或发生异常时，必须释放对应缓冲、并发名额与句柄。以上上限均为首版默认值，后续在真实设备校准时需同步更新测试与文档。
- **v1 不提供的能力**：v1 版本暂不开放应用账户、教务 Cookie、AI 密钥、完整数据库、文件系统、任意 URL 跳转及共享事项写入等能力。后续若需新增能力，必须单独定义最小数据模型、授权方式与兼容策略，禁止通过通用的“执行命令”接口绕过契约。

## 6. 宿主侧 Dart SPI 与管理方法

当前实现未定义 `PluginProvider` 抽象类，也没有 `ImportApproval` 或 `ImportPreview` 数据类。内置功能由 `domain/builtin_plugins.dart` 中的 `BuiltinPlugin` 受信目录以及 `PluginContribution` 引用原路由和原生组件实现；外部 provider 对象则通过 `runtime/PluginSession` 进行调用。以下为实际公开签名（省略方法体）：

```dart
// data/plugin_package.dart
factory PluginPackage.decode(List<int> bytes);

// application/plugin_manager.dart — PluginManager
Future<void> load();
List<PluginSummary> list();
PluginSummary details(String id);
PluginContribution contribution(String key);
List<PluginContribution> entries(ContributionSlot slot);
bool isVisible(String key);
Map<String, dynamic> configuration(String id);
int generation(String id);
void checkAccess(String key, String viewId, [int? expectedGeneration]);
Future<void> install(PluginPackage package, {
  required Set<String> approvedPermissions,
  required Future<void> Function(PluginPackage) validate,
  bool reuseData = false,
  bool update = false,
});
Future<void> setEnabled(String id, bool enabled);
Future<void> uninstall(String id, {bool deleteData = false});
Future<void> forgetRetainedData(String id);
Future<void> restoreBuiltin(String id);
Future<void> setContributionVisible(String key, bool visible);
Future<void> updatePresentation(String key, Map<String, dynamic> patch);
Future<void> updateConfig(String id, Map<String, dynamic> config);
Future<void> reorder(ContributionSlot slot, List<String> keys, {
  int? expectedRevision,
});
Future<void> restoreDefaultLayout();
Map<String, dynamic> exportBackup();
static void validateBackup(Map<String, dynamic> backup);
Future<void> restoreBackup(Map<String, dynamic> backup);
Future<void> restoreBackupWithDatabase(Map<String, dynamic> backup,
  Future<void> Function(Future<void> Function() writePlugins) transaction);

// runtime/plugin_session.dart — PluginSession
Future<PluginResult> open();
Future<PluginResult> render();
Future<PluginResult> action(String id, Map<String, dynamic> input);
void dispose();
static Future<void> validatePackage(PluginPackage package);
```

导入预览阶段直接使用 `PluginPackage.decode` 返回的结果（包含 manifest、script、license 与 SHA-256 digest），管理页会保留该对象并展示权限、贡献及摘要信息。用户确认后，系统将该对象、明确授权集合以及 `PluginSession.validatePackage` 一同传入 install 方法。插件更新复用同一方法中的 `update:true`，未单独提供 update 方法。install 会在试运行前记录当前 revision，并在提交阶段再次核对；一旦试运行失败或 revision 发生变化，均不会覆盖当前活动状态。管理层仅供受信宿主调用，外部 JS 无法提供自定义的 validate 回调，也不能直接调用管理 API。

实际使用的数据类型包括 PluginSummary、PluginManifest、PluginContribution 和 PluginView/PluginResult 等，其中 source 与 protected 字段由内置目录或安装路径负责赋值。跨越 JSON 边界的数据均采用 Map/List 结构，并由解析器执行完整校验与快照冻结，不能仅凭 Map 类型就认定数据可信。

公开 SDK 存放在 `src/plugin/luotopia-plugin-sdk/`（内含 README、index.d.ts、基于 Python 标准库的 pack.py 及相关测试），独立的“学习统计”示例位于 `src/samples/plugins/study-time/`。App 端实现位于 `lib/features/plugins/{domain,data,application,presentation,runtime}/`，QuickJS 绑定的 1.5.1 仓库补丁位于 `src/plugin/flutter_qjs_next/` 并通过 path 依赖装配。外部作者只需获取 SDK 与自身的三个载荷文件即可完成打包，无需导入宿主的私有 Dart 包。

### 方法的关键保证

- 所有变更方法均采用串行方式复制当前状态、执行校验并持久化，仅在持久化成功后才发布到内存；涉及核心插件的管理操作由 manager 直接拒绝。reorder 支持传入 expectedRevision，install 则自动捕获并核对 revision。
- `reorder` 必须传入对应 slot 当前有效且可见的完整 ID 排列，任何重复、遗漏或未知 ID 都会被拒绝。核心入口允许参与排序，但仍受禁止隐藏、停用或删除的规则保护。在没有自定义排序时，导航栏以“首页”开头，“校园”和“设置”置于末尾，其余可见入口按注册顺序排列；若存在已保存的自定义排序则优先使用，恢复默认布局会清除该自定义排序。
- `updatePresentation` 仅合并 title、icon 和 color 字段，禁止修改 id、source、protected、route 或 viewId。当前接口不接受通过传入 null 恢复单个字段，恢复默认布局时会统一清除覆盖值。
- `setEnabled(false)` 会拒绝针对核心插件的操作，执行后解除全部贡献并终止其运行；将可选入口设为隐藏仅影响该贡献对应的公共入口，原有的必要共享服务保持运行。
- `restoreBuiltin` 仅面向内置可选目录生效，外部插件无法伪装调用该接口。
- `uninstall` 会拒绝操作核心插件；执行后，内置可选插件转为停用状态，外部插件则从活动索引中移除。默认情况下会封存本插件的数据与包元信息，传入 deleteData 时仅删除本插件数据。`restoreDefaultLayout` 会恢复内置项并清除覆盖值与自定义顺序，同时隐藏所有外部贡献但保留其包与数据，外部插件的停用状态不会因自动授权而恢复。
- `forgetRetainedData(id)` 用于清除指定 ID 的封存数据，同时保留包元信息与待恢复配置；若插件未安装，也会清除其旧配置，使其不再占用命名空间名额。该方法不会影响其他插件，也不能用于清理已安装插件的活动数据。
- 更新试运行严格限制副作用。v1 版本的更新不支持任意插件数据迁移钩子，配置变更仅接受兼容的新增可选字段，破坏性 schema 变更会被明确拒绝并给出说明。借此机制，更新失败时能够完整保留旧数据，而不能仅靠替换包文件来替代完整回滚。

数据库备份导出格式为 v4，同时兼容读取 v3。插件备份区记录包 ID、名称、版本、摘要、布局、非敏感配置及业务数据，不包含脚本代码或运行权限。当备份中不含内置插件数据时，沿用 schema 1 并省略 systemData；若包含内置插件数据，则采用 schema 2 并通过 systemData 保存该部分数据，旧版应用无法导入此类备份。当前版本可同时读取两种 schema，也支持读取历史 schema 1 中在 data 字段混存内置与外部插件数据的情况。

恢复备份时，内置插件可直接读取对应的备份数据；若备份重新启用了某个内置插件但未提供其数据，则恢复本机保留的数据；仍处于移除状态的内置插件，其数据继续保持封存。对于备份包元信息或数据涉及的 ID，系统会撤下同 ID 的外部插件及其运行权限，并将备份数据封存；备份未涉及的外部插件则予以保留，受影响的旧会话随 generation 递增而失效。后续重新导入同 ID 插件时，可选择沿用原版本，但需重新授权并确认 reuseData，若包摘要发生变化则会单独提示。

容量限制方面，单插件数据上限为 1MiB，活动与保留命名空间合计最多 16 个，布局上限 1MiB，整个插件备份上限为 18MiB；恢复合并后同样会校验总容量。SQLite 导入通过 restoreBackupWithDatabase 协调执行：在 SQLite 导入行校验通过后、事务 commit 之前写入插件快照，待 commit 成功后才发布 manager 内存状态。若捕获到数据库异常，系统会补偿恢复旧的插件快照；若补偿也失败，则会阻止继续覆盖并提示恢复。真实断电或进程中断场景下的恢复能力仍须单独验收，不能将该补偿机制直接视作跨文件数据库原子提交的证明。

## 7. 生命周期、路由与失败

```mermaid
sequenceDiagram
  actor User as 用户
  participant UI as 插件管理
  participant Install as 安装器
  participant Runtime as JS执行器
  participant Registry as 注册表
  User->>UI: 选择.luoplugin
  UI->>Install: PluginPackage.decode(bytes)
  Install-->>UI: 包信息、摘要、权限、贡献
  User->>UI: 确认导入与授权
  UI->>Install: install(package, approvedPermissions, validate)
  Install->>Runtime: 受限校验/试运行
  alt 检查成功
    Install->>Registry: 提交包与索引事务
    Registry-->>UI: 三个位置刷新
  else 校验或执行失败
    Install-->>UI: 明确错误，旧状态保持
  end
```

系统持久化层仅记录插件的“已安装”与“停用”状态，隐藏属于贡献（contribution）级别的状态。未安装的插件不会进入活动目录，试运行未通过的插件也不会对外暴露其贡献。执行失败时，错误仅在当前 session 内展示；若发生超时等异常，引擎会被直接终止。由于系统目前未持久化 `installed.faulted` 状态枚举，管理页上显示的“已启用”状态仅代表配置如此，不能据此推断运行引擎当前仍在存活。

每次通过入口访问插件功能时，系统按固定顺序执行校验：插件已安装 → 插件已启用 → 目标贡献可见 → 所请求的 view 属于该贡献的 allowedViews → 具备相应权限 → 执行逻辑。外部页面采用统一路由机制，防止通过旧链接或伪造贡献与 view 的组合来绕过隐藏、停用或卸载限制。`openView` 无权更改当前的贡献身份，任何贡献切换操作均须由宿主提供的合法入口触发。对于内部受信业务链接，若复用了同一套功能，必须显式登记其为公开入口或核心内部服务，不允许依赖未登记的路由来规避校验规则。

宿主侧实际的 Dart 错误类型为 `PluginException(code,message)`，面向普通用户的界面只展示可读的错误说明，不透传原始堆栈信息。当插件调用宿主能力时，桥接层的 Promise 会以 `Error` 形式拒绝，其中 `error.message` 为对应的错误码，且返回对象中不包含 `phase`、`retryable` 或 `requestId` 字段：

```typescript
type PluginError = Error;
```

| 错误码 | 行为 |
| --- | --- |
| `INVALID_PACKAGE` / `PACKAGE_LIMIT_EXCEEDED` | 拒绝导入，清理本次暂存，不动现有包 |
| `RESERVED_ID` / `DUPLICATE_CONTRIBUTION` | 拒绝注册 |
| `UNSUPPORTED_API` / `UNSUPPORTED_RUNTIME` | 不执行；明确宿主版本/平台限制 |
| `CORE_PLUGIN_LOCKED` | 拒绝管理操作 |
| `PLUGIN_DISABLED` / `PLUGIN_NOT_FOUND` / `CONTRIBUTION_HIDDEN` | 显示不可用并提供返回管理或主页 |
| `PERMISSION_DENIED` | 拒绝能力调用，不返回部分敏感数据 |
| `INVALID_INPUT` | 表单或脚本输入错误，保留用户输入供修正 |
| `SCRIPT_ERROR` | 当前操作失败；保留最后有效界面和可返回入口 |
| `EXECUTION_TIMEOUT` / `MEMORY_LIMIT_EXCEEDED` / `INVALID_VIEW` | 关闭失败的执行实例/显示局部错误；不自动无限重试，实际资源释放与其他功能可用性须由故障测试验证 |
| `NETWORK_ERROR` | 当前动作失败，允许用户重试，无自动无限重试 |
| `RESOURCE_LIMIT_EXCEEDED` | 拒绝超额能力调用/激活，释放本次申请，不拖累其他插件 |
| `PERSISTENCE_FAILED` / `REVISION_CONFLICT` | 不报保存成功；保留旧状态或重新读取后提示 |
| `UPDATE_FAILED` | 保留旧版本、配置与数据 |

当前运行时后端采用仓库补丁版的 QuickJS 绑定（1.5.1）。其资源与时间预算限制为：单次 native 调用中断窗口 100ms，单次请求累计 JS 执行时间 500ms，含异步等待在内的总时长上限 15 秒；单引擎分配内存上限 32MiB、栈上限 1MiB。函数调用、Promise 微任务以及结果序列化均计入上述预算，且全部在独立的 Dart isolate 中运行。关闭空闲 session 时，系统会尽量为 `deactivate` 预留 100ms；若关闭时任务仍在执行，则直接中止，并通过补丁确保 native 层关闭时不再继续执行 pending jobs。worker 须在 native dispose 完成后才回报 `closed`，宿主仅在确认释放完毕后才回收引擎名额。若 1 秒看门狗未收到释放确认，系统将强制结束 isolate，并将该部分容量隔离保留同时提示重启，避免仅凭 `Isolate.kill` 就认定 native 堆已释放。目前外部后端仅在 Android 平台开放，其余平台均返回 `UNSUPPORTED_RUNTIME`。上述各项上限仍需在真机环境下针对死循环、无限微任务、巨大 getter、内存分配及资源释放进行实测校准，当前不视为已通过验收。

## 8. 最小行为示例

以下示例用于说明协议本身的交互行为，不依赖宿主应用内的私有业务类。配合第2节中的 manifest 使用时，`preferences` 也能得到明确的执行结果。

```javascript
globalThis.luotopiaPlugin = {
  apiVersion: 1,
  render(request, context) {
    if (context.viewId === 'preferences') {
      return {state: null, view: {title: '学习统计设置', nodes: [
        {type: 'text', id: 'target', text: '目标：' + context.config.targetMinutes + ' 分钟'},
        {type: 'text', id: 'hint', text: '在插件管理的配置中修改目标。'}
      ]}};
    }
    if (context.viewId !== 'main') throw new Error('INVALID_INPUT');
    return this.makeView('', '请输入用逗号分隔的分钟数，例如30,45');
  },
  onAction(request, context) {
    if (context.viewId !== 'main' || request.actionId !== 'sum') {
      throw new Error('INVALID_INPUT');
    }
    const raw = request.input.minutes;
    if (typeof raw !== 'string' || raw.length > 500) {
      return this.makeView(typeof raw === 'string' ? raw : '', '每项必须是0到1440的整数，最多100项、500字符。');
    }
    const parts = raw.split(',').map(value => value.trim());
    const valid = parts.length <= 100 && parts.every(value => /^\d{1,4}$/.test(value));
    const values = parts.map(Number);
    if (!valid || values.some(value => value > 1440)) {
      return this.makeView(raw, '每项必须是0到1440的整数，最多100项。');
    }
    const total = values.reduce((sum, value) => sum + value, 0);
    return this.makeView(raw, '合计 ' + total + ' 分钟；目标 ' + context.config.targetMinutes + ' 分钟');
  },
  makeView(value, message) {
    return {state: null, view: {title: '学习时长统计', nodes: [
      {type: 'input', id: 'minutes', label: '分钟数', value, maxLength: 500},
      {type: 'button', id: 'calculate', label: '计算', actionId: 'sum'},
      {type: 'text', id: 'result', text: message}
    ]}};
  }
};
```

宿主在调用 provider 方法时，必须按对象方法的方式绑定 `this`（或通过 SDK 包装保留原有绑定）。参数传递仅允许通过引擎函数调用和 JSON 数据桥完成，禁止将未转义的 `input` 直接拼接进 JS 源码。

独立作者只需将三个载荷文件放入干净的暂存目录，即可通过 SDK 的 `python pack.py <目录> <新包.luoplugin>` 完成预检并生成 ZIP 包，过程中无需获取 App 源码或安装 Flutter。该打包工具仅依赖 Python 标准库，公开类型由 `index.d.ts` 提供；源目录中的 README 和测试文件不得打入包内，且不会覆盖已有的构建产物。打包完成仅代表产物生成，不等同于 Android 宿主执行验收已通过。

## 9. 契约测试矩阵

为验证插件系统的功能边界、隔离性与生命周期行为，需按以下项目逐一开展契约测试：

- **安装包导入与基础计算**：同一安装包在前后两次计算中的摘要应保持一致。新包导入后，其包含的三个贡献立即可用；输入 `30` 和 `45` 时返回 `75`，输入空项、负数或超大值时返回错误反馈。
- **标识与路由稳定性**：仅修改显示名称和图标时，`pluginId`、`contributionId`、`viewId` 及原有路由均保持不变。
- **停用与入口隐藏隔离**：仅隐藏 `card` 入口时，`tab` 与 `settings` 入口仍可正常使用；停用插件包后，所有入口请求均被拒绝，且旧页面、在途请求及旧 `generation` 的结果均不能继续提交。
- **入口权限与共享页面边界**：隐藏 `settings` 入口后，其原有链接访问将被拒绝；伪造的 `tab` 或 `preferences` 请求将被拒绝；`tab/main` 与 `card/main` 的共享页面仅在各自对应入口处于可见状态时方可使用。
- **安全沙箱与能力限制**：针对 v1 未知字段中的宿主专属能力、未知 API、未声明的 `view`/`action`、越权存储访问以及外部网络直接调用，系统均应予以拒绝。
- **核心配置与恢复机制**：验证核心锁定状态、默认页回退逻辑、论坛与 AI 旧配置迁移、排序持久化、恢复默认设置，以及备份后在缺包情况下的恢复流程。
- **版本更新与数据清理**：插件更新失败时需保留旧版本；若新版本包含新增权限，必须经用户重新确认。卸载插件时默认保留其数据；执行清除插件数据操作时，不得影响课程、账户及事项等核心数据。
- **命名空间数据备份与复用**：备份内容需包含 `host.storage` 的命名空间数据；在缺包状态下恢复备份后，相关数据先予封存。当重新导入匹配插件包并经用户确认复用数据后，原有统计数据恢复，且其他插件 ID 无法读取该数据。
- **异常负载与资源释放**：分别针对同步死循环、无限微任务、巨大对象序列化、异常内存分配及网络超时场景进行测试，验证任务是否真实停止且资源得到释放，不能仅以界面弹出“超时”提示作为判定依据。
- **配额控制与并发响应**：在快速发起大量宿主调用、连续激活多个插件以及关闭仍有在途请求的页面等场景下，验证插件级与全局配额限制、请求取消机制及核心界面的响应能力。
- **视觉回归与真机运行**：检查设置、校园及导航模块在既有主题与组件下的视觉回归表现，并完成真实 Android 发行模式下的脚本运行检查。

所有“通过”结论均须基于实际执行结果。本实现契约保留完整的验收要求，不以源码存在、单元测试或文档更新替代发行包、真实设备、视觉检查及资源释放的实证；具体测试结果应记录于对应的验证报告中，本文不登记任何未经实际执行的成功状态。
