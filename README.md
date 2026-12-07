# Luotopia 课程大作业

**开发外部插件**：从[插件开发指南](docs/plugins/DEVELOPMENT.md)入手，参照示例在 Android 端打开第一张自定义校园卡片。如需查阅字段定义、权限说明及调用时机，请参见[SPI v1 接口手册](docs/plugins/API-REFERENCE.md)。

## 用户、场景与范围

学生可在校园页按需选用工具。例如，导入学习统计插件并输入两段学习时长 30 与 45 后，页面将计算并显示合计 75 分钟；若输入不合法，则会展示校验提示。安装该插件前，校园页仅保留原有工具；安装后则会新增学习统计入口。

本次迭代在原有 Flutter App 中实现了统一插件机制，涵盖导航大模块（navigation）、校园卡片（campusCard）与设置功能行（settingsRow）。内置功能继续复用原生页面及业务服务；Android 端支持导入独立 JavaScript 插件包，经预览、授权与试运行后即可生效，无需因导入、启用或停用而重新打包宿主应用。其他平台仍保留原有内置功能与插件管理，但外部插件执行会返回 UNSUPPORTED_RUNTIME。

本仓库为 [Enchograph/Luotopia](https://github.com/Enchograph/Luotopia) 的课程 fork，基于基线 `e40a726` 构建，访问地址为[课程仓库](https://github.com/awaqwq23/open-source-ecosystem-capstone)。具体实现位置、使用步骤及验收记录详见[插件实现与验收说明](docs/plugins/IMPLEMENTATION.md)，目前已于 Android 35 独立模拟器上完成同一 APK 导入并运行外部插件的验证。

当前设计方案请见[系统设计文档](docs/Luotopia.docx)、[系统插件设计](docs/superpowers/specs/2026-11-21-system-plugin-design.md) 与 [SPI](docs/plugins/SPI-v1.md)；历史 CSV 样例仅作为旧方案资料留存。

```text
project/                        仓库根目录
├─ .git/
├─ README.md
├─ LICENSE
├─ .gitignore
├─ docs/Luotopia.docx
├─ src/
│  ├─ Luotopia-app/             Flutter 客户端、测试与依赖
│  ├─ Luotopia-data/            课表和校历数据
│  ├─ Luotopia-docs/            原项目开发文档
│  ├─ Luotopia-server/          Go 服务端和部署配置
│  ├─ Luotopia-tools/           课表抓取、转换和打包工具
│  ├─ Luotopia-website/         Astro 展示站
│  ├─ main/                    核心源码入口说明
│  ├─ plugin/                  独立JS SDK、打包工具与QuickJS仓库补丁
│  ├─ test/                    测试入口与验收说明
│  └─ samples/                 学习时长插件示例；另保留旧CSV资料
├─ 独立扩展示例/               可独立运行的插件源码、测试和样例
├─ 依赖声明与锁文件/           各模块依赖快照
├─ 基础检查配置/               静态检查配置快照
├─ .github/workflows/           CI
└─ release/
   ├─ 已验证交付物/              验收制品索引
   └─ RELEASE.md
```

课程提交包中，`project/src` 存放实际工程源码；`project/独立扩展示例/` 为可独立运行的源码、测试与样例，可在 `project` 目录执行 `node 独立扩展示例/test.mjs`；`project/依赖声明与锁文件/` 收录应用、服务端、展示站和采集工具的实际依赖及锁文件副本，构建时仍使用各模块原文件；`project/.github/workflows/` 为实际持续集成入口；`project/基础检查配置/` 汇集各模块实际静态检查配置。

读者可从外层包 `release/已验证交付物/Luotopia-1.0.0.zip` 解压至新目录并打开其中 `README.md`，使用 Node 执行 `node study-time/test.mjs` 与 `node study-time/run.mjs 30,45`（正常显示合计 75 分钟）；Android 用户可从同一包安装带签名的 `luotopia.apk`，并在插件管理中导入 `study-time-1.0.0.luoplugin`。

## 快速开始

课程开发环境要求为 Flutter 3.38.5（Dart 3.10.4）、JDK 17 及 Android SDK。请在仓库根目录下使用 PowerShell 执行以下命令：

```powershell
Set-Location src/Luotopia-app
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
flutter pub get
flutter test
flutter analyze
flutter build apk --debug
```

在干净目录中准备 `.env`，其中仅填写环境地址等公开示例配置。构建记录与设备验收结果详见[课程发布记录](release/RELEASE.md)。 [原项目开发说明](docs/UPSTREAM-DEVELOPMENT.md)

独立[学习时长示例](src/samples/plugins/study-time/README.md)同时提供了三个入口：输入 30,45 可计算得出 75 分钟，并可通过 preferences 展示目标配置。打包命令见 [SDK 说明](src/plugin/luotopia-plugin-sdk/README.md)。旧 [CSV 合成样例](src/samples/timetable-date-export.json) 仅作为历史资料留存，未接入 App。开发阶段的本地测试 APK、插件包及摘要见[实现与验收说明](docs/plugins/IMPLEMENTATION.md)；源码、实际验收 APK 与公开 v1.1.0 制品的对应关系记录于[课程发布记录](release/RELEASE.md)。

## 首页课表和教务文件

首页按原作息单独展示 12:15–14:05 的午休时段，第 6 节从 14:05 开始。在首页长按左侧节次，可编辑点按前后的文字或移除该行；如需恢复已移除的行，可前往「设置 → 通用」。长按课程格会弹出编辑、删除或复制选项；长按空白格则可新建课程，或将已复制的内容粘贴至选中的日期与时段。

新建或编辑课程时，需先填写课程名、老师、地点与备注。若需批量排课，先设置开学日期，再选择周次、星期与节次。系统以开学日期所在周的周一作为第一周起点，相邻节次会合并为一次上课，跳开的节次则分别排课。

在「课程方格模式设置 → 课程表管理」中，可导入教务 JSON 文件，或点击课程表右侧的导出按钮分享课表文件。该文件沿用武大教务个人课表的 `kbList` 格式，每条记录可包含课程名 `kcmc`、教师 `xm`、地点 `cdmc`、备注 `bz`、周次 `zcd`、星期 `xqj`、节次 `jcs` 以及精确起止时间 `kssj`、`jssj`。导出文件附带第一周周一日期 `weekOneMonday`；导入时可确认该日期并保留原有课表。所有文件交换均在本地完成。

## 核心与扩展

主页、校园和设置属于受保护的核心导航，账户、通用设置、备份与插件管理始终保持可达；清单、论坛、AI 及其他可选扩展可在允许范围内进行调整。页面身份与路由由稳定 ID 决定，修改显示名称不会影响原有功能；隐藏单个入口与停用或卸载整个插件分别独立处理。

外部插件包固定包含 manifest.json、main.js 和 LICENSE.txt 三个文件，可通过 SDK 提供的 Python 标准库工具生成 `.luoplugin`。宿主会校验 JSON 界面与权限，并限制脚本执行及资源占用；备份不包含脚本与执行授权，恢复的数据会先处于封存状态，同 ID 插件重新导入时仍需用户确认后方可复用。SQLite 与插件文件的失败补偿机制不等同于真实断电下的原子提交。[扩展入口](src/plugin/README.md) · [实现与限制](docs/plugins/IMPLEMENTATION.md)

## 测试与检查

请在 `src/Luotopia-app/` 目录下运行 `flutter test`、`flutter analyze` 和 `flutter build apk --debug`，并在仓库根目录执行工具测试，具体命令见 [测试说明](src/test/README.md)。相关测试覆盖声明、管理、包校验、表单及故障处理；需注意，单元测试或工具检查不能替代 Android 端的实际导入、资源释放与原页面截图验收。

在插件机制早期验收记录中，Flutter 全套 83 项测试、全 App 静态分析以及 Android 原生运行时 4 项测试均已通过；实际 UI 验证及 44 对受控视觉比对的范围和限制见 [实现与验收说明](docs/plugins/IMPLEMENTATION.md)。

可通过 [课程 CI 配置](.github/workflows/course-check.yml) 和 [GitHub 运行记录](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/workflows/course-check.yml) 核对对应的提交。历史运行记录不代表本轮提交状态；核验远程 CI 与最终制品时，需记录对应的实际提交和日志。

代码推送或合并到 `main` 后，[构建工作流](.github/workflows/release-apk.yml) 会执行全套 CI，并将签名 APK 与 SHA-256 保存至 Actions 的 Artifacts 供验收。为该提交推送版本标签后，[发布工作流](.github/workflows/publish-tagged-apk.yml) 才会将同一份文件公开至 Releases。签名配置、打标签示例与重试说明见[发布说明](release/RELEASE.md)。

## 协作与贡献入口

需在 GitHub Issues 或 PR 中说明问题与验收条件，并在个人分支提交改动。改动由另一位组员审查，作者回应或修改后交由审查人复核，最后由小组确认合并。过程中需保存作者、审查人、所审提交、审查意见及处理结果；若平台不可用，则将上述信息写入 README。

本项目由第二组完成。下表依据公开 PR、审查意见及 Git 提交记录整理。

## 成员贡献与 AI 核验

公开版本中的成员分工以公开账号列示，实名与学号信息在课程提交版封面中登记。

| 公开账号 | 可核对实质贡献 | 公开审查记录 | 开发时本人 AI 核验 |
| --- | --- | --- | --- |
| awaqwq23（Git 提交亦见 awaqwq233） | [#2](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/2) 插件机制；[#15](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/15) 开发指南；[#16](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/16) SPI 示例与预检测试；[#25](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/25) 校园五卡补全 | 由 [#19 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/19#pullrequestreview-6185026729) 指出旧版备份的兼容性问题；[#18 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6185345910) 复核了 TLS 实现并登记了后续读端修复事项。 | 开发时本人核验记录暂无 |
| xiaoxiaolanfeng（PR 发起账号） | 功能涵盖 [#7](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/7) 图书、[#8](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/8) 蹭课、[#9](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/9) 给分、[#10](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/10) 资料，以及 [#11–14](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/11) 返回栈和记账、作业、空档插件。 | 原有校园插件成员在 #18 审查中指出 TLS 握手取消及超时后需释放资源；#20 审查指出默认排序及拖动相关的三项测试失败，作者已作出回复。 [#18](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6166408852) [#20](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20#pullrequestreview-6166408268) [作者回复](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20#issuecomment-7398273900) | 开发时本人核验记录暂无 |
| Enchograph | 涉及 [#18](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18) TLS/SNI、[#19](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/19) 内置插件备份以及 [#20](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20) 核心导航默认顺序。 | [#18 回复](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#issuecomment-7398273360) 说明了 RawSecureSocket 的修复情况及 149 passed / 1 skipped 的测试结果；独立审查他人的公开证据目前尚未确认。 | 开发时本人核验记录暂无 |
| Mushayuki | 包含 [#4](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/4) 与 [#5](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/5) 的 CI/签名发布流程、[#17](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/17) 许可说明，以及提交 `1a7f51c` 对应的项目版本构建。 | [#8 班号归并审查](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/8#pullrequestreview-6103531040) 指出 662 条排课记录中共包含 513 个教学班，并要求将共同授课教师纳入搜索范围。作者已在提交 `b37fbc4` 中完成修复，两项改动均已通过 [后续 CI](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47060468966)。 | 开发时本人核验记录暂无 |

评审处理结果：已依据评审意见补全 TLS 取消与超时处理，后续读端关闭修复提交于 `9ae40c7` 并已合入 `3d92805`；备份兼容修复提交于 `5f6dc0f` 并已合入 `dd0cc10`。核对状态时 #22 与 #24 仍显示未合并，但对应修复已随集成提交合入当前基线，核验时需结合提交记录确认。

### 本轮 AI 审查与验证

本轮由 Gemini 提出四条建议，Codex 运行测试并核查 CI，以下四条记录均属交付复核；五张校园卡实测对应的原 APK 已入包，公开版 v1.1.0 另行列出。

| 审查范围 | 已采用建议、核对方法与结果 |
| --- | --- |
| 插件机制与 SDK | 接受了在 SDK 测试目录核对宿主及 SDK 打包要求与异常校验边界的建议。在项目根目录运行 `python -B -m unittest discover -v -s src/plugin/luotopia-plugin-sdk/tests`，共 8 项全部通过，其中打包内容、无效 manifest 及重复 JSON 键用例均通过。 |
| 独立校园插件 | 接受了核对图书借阅校园卡在借阅变更、历史记录、数据恢复与输入限制场景测试覆盖的建议。在项目根目录运行 `node src/samples/bundled-plugins/test.mjs`，10 个内置插件首次渲染及借阅卡旧记录保留、归还历史、读取失败、历史删除与容量限制用例均通过。 |
| 备份兼容 | 采用 Gemini 的建议，核对 plugin_backup_test.dart 的两项断言：仅含外部插件的导出保留 schema 1 原字段，schema 2 缺少 system 数据时返回 INVALID_INPUT。当前复核依据 GitHub Actions 47683026476 的 Run app tests 成功结果，并比对提交 086ee145 与 553e691 的 src Git 树一致。 [CI 记录](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47683026476) |
| 构建与发行 | 接受了在 `src/test` 下运行签名配置与标签发布测试、核对缺少签名输入及多候选制品显式选择边界的建议。从 `src/test` 执行 `python -B -m unittest -v test_signing_config test_tag_release`，共 7 项全部通过；该检查未执行新的签名发布。 |

## 许可与已知限制

项目自有代码遵循 [MIT License](LICENSE)，允许使用、修改及分发，但须保留版权与许可声明。第三方代码、字体、图标及照片仍沿用各自原有许可，不会因根许可证而变更为 MIT。具体选择依据、适用范围及 APK 声明见 [许可与第三方声明](docs/LICENSES.md)。

外部执行目前仅开放 Android 平台，已完成 Android 35 模拟器上同一 APK 导入、三个入口、重启及受控视觉回归的验证；arm64 真机与登录校园服务尚未验证。需注意进程内引擎并非系统级沙箱。最终课程发布验收标准见 [发布记录](release/RELEASE.md)。
