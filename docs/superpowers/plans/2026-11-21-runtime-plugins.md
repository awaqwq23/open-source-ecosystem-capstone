# Runtime Plugins Implementation Plan

> 本插件重构计划制定于 2026 年 11 月，具体实现情况参见[插件实现与验收说明](../../plugins/IMPLEMENTATION.md)。

**Goal:** 在保留现有功能与视觉美术的基础上，将三个入口统一改造为插件化架构，并支持在同一安装包内直接导入及运行外部 JS 插件。

**Architecture:** 受信内置插件直接适配原有页面；外部 ZIP 包经校验后注册，并在独立且受预算限制的 JS 上下文中执行，由宿主使用原生组件渲染通过验证的 JSON 界面。统一管理器负责保存插件状态、入口顺序及配置，并强制执行核心保护。

**Tech Stack:** 采用 Flutter 3.38.5、Riverpod 2、go_router 16 及现有 shadcn_flutter 0.0.52；运行时与 ZIP 相关依赖需先审查实际源码并完成验证。

**Spec:** `../specs/2026-11-21-system-plugin-design.md`、`../../plugins/SPI-v1.md`。

## Global Constraints

- 保留原有的 Flutter 业务、路由、账户权限、数据及视觉组件，不以现有占位功能冒充新增实现。
- 三个入口分别为 navigation、campusCard 与 settingsRow；其中主页首位及校园、设置末尾保持锁定，整体维持默认布局。
- 外部 .luoplugin 文件支持导入后直接运行，无需重新打包；同时不加载 Dart、原生库或任意 HTML。
- 核心保护、权限控制、ID 及输入验证均在管理层与桥接层强制执行，而非仅在 UI 层面隐藏按钮。
- 包、JS、JSON、HTTP 与并发预算，以及 allowedViews、原子保存及数据恢复均遵循 SPI 规范；当实际依赖无法支持时应更换执行后端，不虚报能力。
- 验收过程采用本地构建与独立 Android 模拟器进行验证。

## Review Focus

- 为防止导航隐藏后旧深链接及后台结果继续访问已移除能力，已开展管理器及路由测试。
- 为防止损坏包与升级失败覆盖旧包或数据，已开展真实临时目录事务测试。
- 针对同步死循环、无限微任务及宿主请求洪泛拖垮应用的问题，已开展实际引擎中断及预算测试。
- 为防止旧默认导航或备份恢复导致核心入口丢失，已开展迁移及恢复测试。
- 为防止修改显示名或拖动后点击打开错误业务，已开展稳定ID组件测试及默认截图比对。

## 执行结果（2026-11-21）

目前已实现协议、包校验、内置目录、管理器、三个入口、Android执行器、能力桥、SDK、样例、备份迁移及CI配置。实际代码路径以 [实现与验收说明](../../plugins/IMPLEMENTATION.md) 为准，下文保留原计划，不将计划中的每个复合步骤视为单独的设备验证结论。

- Flutter全套83项测试通过，全App静态分析无问题；Android真实native后端4项测试通过。
- SDK Python 8项、Node样例及实际桥接、TypeScript接口与样例检查均已通过；独立副本按预期在故意引错时失败，恢复后通过。
- 原版与当前版44对受控截图比对显示：导航和设置完全一致，校园最大通道差异为1/255。
- x64与arm64主程序release构建及签名检查均已通过；最终x64 APK可实际导入外部包、使用三个入口并正常重启，导入前后已安装APK摘要一致。
- 针对独立代码复核中发现的容量、恢复、网络、分组、视觉选择及文件读取问题，目前均已完成修复。
- arm64 真机、登录校园服务、断电恢复，以及针对恶意或不合作文件提供方的验证尚未执行。

## 原计划 Tasks

### 1. 运行环境与基线
- [ ] 搭建可用的 Flutter/Android 开发环境并记录准确版本；当前 feature 分支继续沿用现有 checkout。
- [ ] 运行原有测试并记录初始的静态分析与构建状态；固定动态数据以捕获默认界面基线。
- [ ] 审查 JS 候选依赖的实际源码，编写涵盖硬中断、内存及异步失败的测试用例，确认其可在目标发行环境中正常使用。

### 2. 公共协议与包校验
Files: `lib/features/plugins/domain/plugin_manifest.dart`、`plugin_error.dart`、`plugin_view.dart`；`data/plugin_package.dart`；`test/features/plugins/*`。
Interfaces: `PluginManifest.fromJson(Map<String,dynamic>)`；`PluginPackage.decode(Uint8List)`；`PluginView.fromJson`；统一`PluginException(code,message)`。
- [ ] 先行编写测试，覆盖保留 ID、错误版本或字段、allowedViews、ZIP 超限/路径穿越/重复项以及非法 UI 等场景。
- [ ] 实现不可变类型、逐字段校验及带有实际流量限制的解包逻辑，确保同一合法包可产出三个贡献。
- [ ] 编写 SDK 类型、独立样例及打包命令，内容需同时覆盖正常与失败用例。

### 3. 内置目录、状态与事务管理
Files: `lib/app/plugins/builtin_plugins.dart`；`lib/features/plugins/application/plugin_manager.dart`、`plugin_providers.dart`；`data/plugin_store.dart`。
Interfaces：管理方法遵循 SPI 规范，UI 从 provider 订阅变更；内置贡献通过稳定 ID 定位现有路由或 native builder。
- [ ] 先行编写测试，覆盖核心锁、隐藏与停用的区别、显示修改、严格排序、旧导航迁移以及默认页回退等行为。
- [ ] 实现安装预览与授权、事务性安装及更新、原子保存与恢复、数据保留以及备份接口。
- [ ] 通过真实文件故障测试验证：安装或更新失败时不会覆盖旧版本，重启后不会重置用户配置。

### 4. JS执行器与能力桥
Files: `application/plugin_runtime.dart`、`data/plugin_http.dart`、`data/plugin_storage.dart`。
Interfaces: `render`/`onAction`按对象绑定进行调用，并通过宿主绑定plugin/contribution/view/instance/generation完成授权。
- [ ] 编写实际JS样例测试，覆盖输入30,45=75、异常、错误UI以及同步循环/微任务/内存限制场景。
- [ ] 完成生命周期管理、后台执行、硬预算控制、请求取消及generation校验。
- [ ] 实现隔离存储、HTTPS目标验证/重定向/限流，以及仅限作用于当前贡献的openView。
- [ ] 执行洪泛与跨插件访问测试；对于不支持运行时的平台，应明确报错而非静默降级。

### 5. 三个宿主入口与管理界面
Files: 包含原`app_shell.dart`、`app_router.dart`、`campus_page.dart`、`settings_page.dart`、`settings_navigation_page.dart`及新增的插件页面与渲染组件。
- [ ] 先行编写widget测试，以保护原有默认导航、稳定ID点击、核心锁、空态及表单结果。
- [ ] 内置插件复用原有native页面与卡片；动态导航按稳定ID进行选择，不因布局编辑而重建整个路由。
- [ ] 支持校园小卡与全宽卡的长按排序及边缘滚动，提供取消或保存失败时的回退机制，并配备无障碍替代操作。
- [ ] 设置页保留核心功能并管理可选行及原分组；插件管理保持固定可达，提供完整的导入、配置、更新与删除流程。

### 6. 迁移、备份与回归
涉及文件：`app_bootstrap.dart`、`main.dart`、`settings_data_updates_page.dart`、`local_database_backup_service.dart` 以及对应的测试文件。
- [ ] 备份内容包含隔离插件数据；恢复时先进行封存，重新导入同 ID 插件并经确认后方可使用，且原有授权不自动继承。
- [ ] 执行全量测试、静态分析与 Android 构建，修复本次新增的问题，并列明既有的失败项。
- [ ] 对比原布局与迁移后默认布局的截图，测试宽窄屏、深浅色主题、论坛与 AI 切换、卡片拖动及返回路径。

### 7. 发行模式导入验证与交付
- [ ] 在独立测试 Android 环境中安装一次 APK，执行包摘要核对、导入真实外部包、验证三个入口及计算功能，并测试停用、更新、卸载与恢复流程。
- [ ] 验证“故意引错→测试失败→恢复通过”的闭环流程，并保存真实的验证记录。
- [ ] 同步更新 README、SDK/SPI 实现限制及课程设计材料，将构建产物与验证记录存放于本地 release 目录。
- [ ] 完成最终独立代码审阅并修复重要发现，在最终完整检查后报告真实的完成范围。

该计划的进度与证据保存在本地 `.tmp/plugin-refactor/progress.md` 中，不能将计划的勾选状态视为运行验证。
