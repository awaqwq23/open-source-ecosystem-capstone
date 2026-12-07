# 插件机制实现与使用说明

> 本文按开发阶段记录插件行为与验收结果，11 月测试基于当时构建。课程制品的提交、版本及五卡测试结果见[发布记录](../../release/RELEASE.md)。文中早期截图的编号与名称均来自小组设备测试归档。

本轮在现有 Flutter App 中统一管理导航、校园卡片和设置行，同时提供 Android 外部 JavaScript 插件执行路径；原有业务仍沿用原生页面与服务。完整协议见 [SPI-v1.md](SPI-v1.md)，需求与验收清单见 [系统插件设计](../superpowers/specs/2026-11-21-system-plugin-design.md)。下文介绍具体实现方案与操作方式，测试结果以文末记录为准。

## 2026-11-23 第一批预览

在底部「设置」进入「插件管理」后，界面会列出各插件的来源与当前状态，并支持在权限允许范围内执行启用、停用、移除或重新安装。市场中的两个示例插件既支持离线安装，也可通过输入 GitHub 的“作者/仓库名”检索正式发布中的 `.luoplugin` 文件；下载并选定安装包后，用户仍需核对权限并确认安装。

Android 宿主扫描 `assets/system_plugins` 目录下的插件包，并依据 manifest 定位对应的 JavaScript provider。本批次共包含五个原英文设置示例，以及图书借阅、蹭课、课程给分、学习资料共享四个原占位入口。这些插件的页面与交互逻辑均封装在各自包内，源码位于 `src/samples/bundled-plugins`。上述校园入口延续原项目的开发中状态；清单、论坛、AI 及其他原生业务将安排在后续批次迁移。

五个可选功能示例在设置首页默认处于隐藏状态，如需显示，可在「插件管理 → 设置行」中逐项开启。导入备份时系统会保留本机对这些示例的显示设置，而执行恢复默认布局则会将其重新隐藏。

市场中的两个示例分别用于演示不同的宿主能力：
- 「个人教务课表」用于演示宿主服务：经用户授权后，插件仅能读取当前登录会话内由教务导入的本人课表；应用重启后需重新导入，以确认数据归属。
- 「学习时长统计」无需绑定校园账户，即可直接在设备上演示三个入口。

下文的发行产物摘要与截图记录均对应 11 月 21 日版本。

## 入口排序与内存

底部导航栏支持整条横向滑动。用户长按导航入口即可拖动调整位置，拖动至两端边缘时导航栏会自动继续滚动。在「通用设置 → 导航栏显示数量」中可设置显示数量，范围为 4～8 项，默认为 5 项。核心入口不可删除或停用。

校园卡片和设置行均在各自原页面内通过长按进行排序。其中，校园卡片支持拖入两张卡片之间的间隙，相邻卡片会提前让位并显示空位；松手后保存当前预览顺序，若取消手势或在网格区域外松手，则恢复原有顺序。设置页顶端的账户信息位置保持固定。

插件管理页面支持按导航、校园卡片和设置行进行筛选，同一插件可同时归属于多个分类。在内存统计方面，脚本内存数据采集自运行中的 QuickJS 引擎堆用量，并按插件维度合计；关闭脚本页面后，仍可查看上次单页面释放前的 JS 堆大小采样值。由于原生功能与宿主共享同一进程，无法精确拆分统计每项原生功能的内存占用。

## 三个入口与管理边界

插件与内置模块通过以下三类位置向界面贡献入口：

| 贡献位置 | 用途 | 示例 |
| --- | --- | --- |
| navigation | 导航大模块 | 清单、论坛、AI、学习统计 |
| campusCard | 校园卡片 | 天气与通知、课程表、外部学习统计卡片 |
| settingsRow | 设置功能行 | 可选设置、外部插件 preferences 入口 |

在导航布局上，首页、校园、设置属于受保护的核心导航。默认导航以首页开头，校园与设置固定在末尾，其余可见入口按注册顺序居中排列，默认五项依次为首页、清单、论坛、校园、设置。用户可通过长按自定义入口顺序；账户、通用设置、数据更新与备份及插件管理始终保持可达。核心保护规则由宿主管理层统一实施，外部包既不能声明为核心，也不能覆盖 `luotopia.` 命名空间。

对于清单、论坛、AI 以及校园和设置中的可选入口，系统允许在权限范围内执行停用、隐藏、恢复、排序或修改显示信息等操作。操作粒度与数据保留规则如下：

- **隐藏与停用**：隐藏单个贡献仅影响该入口本身；停用整个插件则会同步影响其全部贡献。
- **移除与卸载**：移除内置可选项时，随 App 发布的代码与原有业务数据均会保留；卸载外部插件时，默认封存该插件的数据。
- **恢复默认布局**：恢复默认布局会重新启用并还原内置项、清除显示覆盖与自定义排序，并隐藏外部贡献，同时保留已安装的外部包及其数据。

在内部标识与路由校验方面，入口身份通过 `pluginId/contributionId` 进行识别，不依赖显示名称或数组位置。外部页面的访问路径为 `/plugins/:pluginId/:contributionId/:viewId`，每次访问时都会重新校验启用状态、可见性以及 allowedViews 配置。

## 打包与导入示例

独立示例位于 `src/samples/plugins/study-time/`，同一个插件包提供三个入口，其中 `main` 负责计算时长，`preferences` 负责展示目标分钟数。输入 `30,45` 时应返回 75；负数、空项、小数、超限值以及非字符串输入均应被拒绝。配置项由宿主插件管理模块校验后传入，该示例不申请网络权限或存储权限。

在仓库根目录执行以下命令完成打包（环境需安装 Python 3.12+，打包脚本仅依赖 Python 标准库；运行行为测试需使用 Node）：

```powershell
node src/samples/plugins/study-time/test.mjs
python -B -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests
New-Item -ItemType Directory -Path study-time-payload
Copy-Item src/samples/plugins/study-time/manifest.json,src/samples/plugins/study-time/main.js,src/samples/plugins/study-time/LICENSE.txt study-time-payload
python src/plugin/luotopia-plugin-sdk/pack.py study-time-payload study-time-1.0.0.luoplugin
```

打包时，暂存目录必须恰好包含 `manifest.json`、`main.js` 和 `LICENSE.txt` 这三个普通 UTF-8 文件，不得包含 README、测试文件、第三方依赖或密钥；输出文件路径必须尚不存在。SDK 的 `README` 与 `index.d.ts` 位于 `src/plugin/luotopia-plugin-sdk/`，插件作者无需依赖 Flutter 或宿主私有 Dart 包。

在 Android 客户端中进入“设置 → 插件管理”，选择 `.luoplugin` 文件后，界面会展示来源、版本号、SHA-256 摘要、申请权限及三个贡献入口，核对无误后确认导入。宿主会先调用 `PluginPackage.decode` 生成预览，再进行受限试运行，试运行通过并提交后刷新入口列表。需要注意，SHA-256 摘要仅用于校验文件一致性，不代表对作者身份的认证。同一 ID 的更高版本可通过相同导入流程完成更新，若更新失败则保留原有状态；如需复用此前封存的数据，需单独确认。

Android 端导入采用专用的原生文件选择与读取通道 `src/Luotopia-app/lib/features/plugins/data/plugin_package_picker.dart` 和 `src/Luotopia-app/android/app/src/main/kotlin/org/openwhu/luotopia/PluginPackagePicker.kt`，未沿用通用的 `file_selector` 路径。这是因为部分文档提供方可能会改写文件后缀，且通用路径在校验前就可能将整个文件分配到内存中。当前实现改为按包内容进行验证，通过大小元数据与实际读取流双重限制 5MiB 上限；读取操作设有 15 秒时间预算并配合取消信号，若超时仍未安全退出，系统会隔离导入通道并提示重启。对于恶意且不配合取消信号的文档提供方场景，目前尚未进行实测，不能将普通文件超限测试的结果视作该场景已通过验证。

## 课堂演示的五个阶段

1. **发现**：打开 `src/Luotopia-app/lib/features/plugins/domain/builtin_plugins.dart` 查看受信内置目录，再查看示例 manifest 中的三个贡献项，借此说明来源分类与展示位置是两套独立概念。
2. **注册**：从 `src/Luotopia-app/lib/features/plugins/data/plugin_package.dart` 的 decode 流程进入 `src/Luotopia-app/lib/features/plugins/application/plugin_manager.dart` 的 install 流程，依次展示包校验、权限预览、试运行和持久化提交；更新插件时直接调用 install 的 update 参数，宿主无需重新构建。
3. **激活**：查看 `src/Luotopia-app/lib/features/plugins/runtime/plugin_session.dart`。每个外部 view/session 会按需启动独立引擎并调用 activate，插件能力始终绑定到宿主掌握的插件实例、贡献项及 generation 上。
4. **渲染**：输入 `30,45` 触发 onAction，外部脚本返回完整 JSON 结果。该结果经 `src/Luotopia-app/lib/features/plugins/domain/plugin_view.dart` 校验后，由 `src/Luotopia-app/lib/features/plugins/presentation/plugin_view_content.dart` 使用原生表单、文本、按钮和列表完成绘制；脚本无法提供 HTML、CSS 或任意 Flutter 组件。
5. **失败**：现场演示非法输入、隐藏入口及错误包场景，并结合 `src/Luotopia-app/test/features/plugins/` 中的测试用例，说明旧状态保留、深链接检查、持久化失败与资源限制的处理逻辑。涉及死循环、内存及 native 释放的情况，须以对应真实后端测试证据为准，不能用错误弹窗代替。

## 执行、安全与备份限制

外部插件执行目前仅在 Android 平台开放；其余平台继续提供原有的内置功能与插件管理，导入或运行外部插件时会返回 `UNSUPPORTED_RUNTIME`。内置目录直接复用原有业务逻辑，不通过外部 JS 重写认证、数据库、教务或 AI 会话功能。

外部运行后端基于 `src/plugin/flutter_qjs_next/` 的 1.5.1 仓库补丁。运行时资源与时间限制如下：单次 native 调用窗口为 100ms，单次请求累计 JS 执行上限为 500ms、总请求时长上限为 15 秒；单引擎限制为 32MiB 堆与 1MiB 栈；系统最多同时运行 4 个引擎，每个插件最多对应 3 个 view。引擎空闲关闭时会尽力执行 `deactivate`（限时 100ms），关闭阶段不运行 pending jobs，且必须确认 native 资源释放后才归还并发容量。若 1 秒看门狗超时仍未确认释放，系统将结束 isolate、隔离该运行名额并提示重启，不能仅凭 kill 操作推断 native 堆已释放。

Host API 仅开放本插件存储、显式授权的 HTTPS 请求、当前贡献 `allowedViews` 范围内的页面导航，以及当前不交付内容的日志方法。初始化与 render 阶段均为只读，数据写入、网络请求和页面导航均须由用户动作触发。网络请求受精确域名、公网地址、重定向、取消、并发和流量限制；宿主不向插件提供账户 Cookie、AI 密钥、宿主文件系统、任意路由或其他插件数据。完整数值与接口定义以 SPI 为准。进程内引擎仍需持续维护与校准。

插件包固定包含三个文件，大小上限分别为 manifest ≤ 64KiB、脚本 ≤ 2MiB、许可 ≤ 1MiB、ZIP ≤ 5MiB。活动包、保留包元信息、活动数据与封存数据按 ID 去重后，合计最多占用 16 个命名空间，整个插件状态文件不超过 64MiB。卸载后保留的数据仍占用名额，可在“待重新导入”行永久删除保留数据以释放名额。

数据库备份导出格式为 v4，兼容读取 v3。v4 保存插件元信息、布局、非敏感配置与业务数据，不包含脚本或执行授权。当不含内置插件数据时，插件备份区沿用 schema 1（省略 `systemData`），旧版应用仍可导入；包含内置插件数据时使用 schema 2，旧版应用无法导入。当前版本可读取这两种格式，也兼容历史 schema 1 在 `data` 中混存的数据。

恢复数据时，已移除的内置插件数据保持封存，直到重新安装或恢复默认布局；若备份重新启用内置插件，优先恢复备份中该插件的数据，备份中无该数据时则恢复本机保留数据。备份涉及的同 ID 外部插件会被撤下并封存数据，待重新导入插件、重新授权并确认复用数据后再恢复使用；备份未涉及的外部插件予以保留。

PluginStore 维护 pending 文件、活动快照和上一份快照。数据库恢复时，系统在 SQLite 行校验通过后、commit 前写入插件快照；若捕获到数据库失败则回滚旧插件快照，commit 成功后才更新 manager 内存状态。该机制仅协调已捕获异常，不能保证 SQLite 与独立 JSON 文件在真实断电时的原子提交，断电与进程中断恢复仍需专项验证。

## 测试记录

以下为实际执行的自动化验证结果：

| 项目 | 结果与范围 |
| --- | --- |
| Flutter全套测试 | 执行 `flutter test --no-pub`，83项全部通过 |
| 全App静态分析 | 执行 `flutter analyze --no-pub`，结果为 No issues found |
| SDK类型检查 | 使用 tsc 检查 index.d.ts 与实际示例 main.js，均通过 |
| Android原生集成 | 在 Android 35 模拟器 emulator-5580 上运行 `src/Luotopia-app/integration_test/plugin_runtime_test.dart`，4项测试全部通过，覆盖加载/调用死循环、无限 Promise、堆超限、恶意 getter、generation 撤销、启动取消及 native 释放确认 |
| 实际HTTPS | 在 Windows 下执行 `src/test/plugin_https_smoke.dart`，受控 HTTPS GET 返回 200；该项依赖真实公网环境，不作为离线测试保证 |

独立工具与故障注入验证情况如下：

- `python -B -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests`：8个测试方法全部通过，断言基于真实 CLI 与 ZIP 产物。
- `node src/samples/plugins/study-time/test.mjs`：测试通过，覆盖 75 分钟计算结果与非法输入处理。
- `node src/plugin/luotopia-plugin-sdk/tests/bridge-security.mjs`：测试通过，直接执行从 App 提取的实际桥接源码，检查原型篡改、pending 预算及绑定身份；该测试不执行 Dart worker 或 native 引擎。
- A12独立副本：仅在 `.tmp/plugin-refactor/a12-study-time/` 中修改累加器制造错误，测试检出期望值 75、实际值 0，并以退出码 1 失败；恢复代码后退出码回归 0。主产品代码未进行故障注入。

### Android系统选择器与实际页面

在 Android 35 模拟器 emulator-5580 上，通过 release 主 APK 的系统文件选择器导入 2370 字节的学习时长包（SHA-256 为 `a7e50c09c997c33e94bdb1e317d9079c1f3fd6d8731c9e7ef517f8cdacbca343`）。分别从导航入口和校园卡片入口输入 30,45，页面均显示 75 分钟；设置页 preferences 显示目标 120，在插件管理中将配置修改为 240 后，导航页结果同步显示目标 240。此外，原生 picker 拒绝了 6MiB 文件。在核心清单中创建 `PluginSmokeTask` 并重启 App 后，该任务依然可见。

相关截图证据存放在 `release/plugin-refactor/screenshots/device-*.png`，包含：导入预览（device-import-preview.png）、导航75分钟（device-plugin-nav-75.png）、卡片75分钟（device-plugin-card-75.png）、preferences（device-plugin-settings-open.png）、配置240（device-plugin-config-240.png）、超限拒绝（device-oversize-rejected.png）以及重启后清单（device-restart-core-task.png）。

### 受控视觉回归

本次共对比 44 对原版与当前版 Widget 截图，其中导航 20 对、设置 16 对的逐像素差异均为 0，校园 8 对的最大通道差异为 1/255，详细数据见 视觉比较报告（VISUAL-COMPARISON.md）。上述截图均在受控 Widget 测试字体、固定未登录账户/天气/通知、无网络及固定壁纸条件下生成，且导航内容使用固定 stub。因此，该结果仅证明宿主控件和布局的视觉一致性，不能代表真实设备字体、登录后的校园服务或全部业务已完成验证。

### 最终制品记录

2026-11-21 完成了最终主程序 `lib/main.dart` 的 release 构建，纳入了原生文件读取取消、超时和隔离处理。以下产物保存在本地 `release/plugin-refactor/`，均使用 Android Debug 测试证书签名，尚未发布：

| 文件 | SHA-256 |
| --- | --- |
| luotopia-plugins-android-x64.apk | `a12901456d505d0eee749c17a9bca59aace1e1a3f527ad6fd536ca2d2cac7fc5` |
| luotopia-plugins-android-arm64.apk | `185de027b4e9005d34f16810253f185277e8a02e5ebed34f2a485d901b2e9052` |
| study-time-1.0.0.luoplugin | `a7e50c09c997c33e94bdb1e317d9079c1f3fd6d8731c9e7ef517f8cdacbca343` |

使用最终版 x64 APK 在模拟器上重复执行了系统文件选择器导入流程，依次验证了 6MiB 超限拒绝（device-final-oversize-rejected.png）、合法包预览（device-final-import-preview.png）、导航计算 75（device-final-nav-75.png）、校园卡片打开（device-final-card-open.png）、设置目标 120（device-final-settings-open.png），以及强制停止并重启后打开插件（device-final-restart-nav.png）。在导入前、导入后与重启后三个节点，已安装的 base.apk 摘要均与上表 x64 摘要一致，安装路径也未发生变化，期间没有重新安装或构建 App。原生运行时的 4 项测试在最终 picker 改动前完成，此后引擎与桥接代码未再修改。

配置修改、单入口隐藏、停用、卸载、保留数据删除及默认布局恢复等操作，已在前一轮 release 主 APK 中实操通过，所涉 Dart 代码与最终版本保持一致。最终版本的复测仅覆盖上述导入与基础链路，未将前一轮操作全部重跑。安装方法与产物索引见 本地测试交付（README.md）。

当前产物仍使用测试签名。arm64 真机、登录态校园服务、真实断电场景以及恶意或不配合的文档提供方均尚未验证，远程 CI 与上架结果也未登记。现有测试证据不能替代团队成员的 Code Review，也不代表已满足全部课程评分要求或生产安全认证。
