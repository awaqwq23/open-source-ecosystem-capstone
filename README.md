# Luotopia 课程大作业

**开发外部插件**　从[插件开发指南](docs/plugins/DEVELOPMENT.md)开始，跟着示例在 Android 中打开自己的第一张校园卡片。查字段、权限和调用时机，请看 [SPI v1 接口手册](docs/plugins/API-REFERENCE.md)。

## 用户、场景与范围

学生在校园页选择需要的工具，例如导入学习统计插件后，输入两段学习时间 30 和 45，可查看合计 75 分钟。安装前，校园页保留原有工具；安装后新增学习统计入口。输入非法时，页面显示校验提示。

本轮在原 Flutter App 中实现统一插件机制，覆盖导航大模块（navigation）、校园卡片（campusCard）、设置功能行（settingsRow）。内置功能继续复用原生页面和业务服务；Android 可导入独立 JavaScript 插件包，经预览、授权、试运行后生效，无需因导入、启用或停用重新打包宿主。其他平台保留原内置功能和插件管理，外部执行返回 UNSUPPORTED_RUNTIME。

本仓库是 [Enchograph/Luotopia](https://github.com/Enchograph/Luotopia) 的课程 fork，基线为 `e40a726`，可通过[课程仓库](https://github.com/awaqwq23/open-source-ecosystem-capstone)访问。实现位置、使用步骤和验收记录见[插件实现与验收说明](docs/plugins/IMPLEMENTATION.md)，已在 Android 35 独立模拟器上验证同一 APK 导入并运行外部插件。

当前设计见[系统设计文档](docs/Luotopia.docx)和 [SPI](docs/plugins/SPI-v1.md)。历史 CSV 样例保留为旧方案资料。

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
└─ .github/workflows/           CI 与手动发布
```

## 快速开始

课程环境为 Flutter 3.38.5（Dart 3.10.4）、JDK 17 和 Android SDK。以下命令从仓库根目录开始执行，使用 PowerShell：

```powershell
Set-Location src/Luotopia-app
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
flutter pub get
flutter test
flutter analyze
flutter build apk --debug
```

在干净目录准备 `.env`，其中只填环境地址等公开示例配置。当前课程制品见 [GitHub v1.2.0 Release](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/tag/v1.2.0)。 [原项目开发说明](docs/UPSTREAM-DEVELOPMENT.md)

独立[学习时长示例](src/samples/plugins/study-time/README.md)同时贡献三个入口，输入 30,45 计算 75 分钟，并通过 preferences 展示目标配置。打包命令见 [SDK 说明](src/plugin/luotopia-plugin-sdk/README.md)。旧 [CSV 合成样例](src/samples/timetable-date-export.json) 只保留为历史资料，未接入 App。开发阶段的本地测试 APK、插件包及摘要见[实现与验收说明](docs/plugins/IMPLEMENTATION.md)。

## 首页课表和教务文件

首页按原作息单独显示 12:15–14:05 的午休，第 6 节从 14:05 开始。在首页长按左侧节次，可以编辑点按前后的文字或移除这一行。在「设置 → 通用」可以恢复移除的行。课程格长按显示编辑、删除或复制；在空格长按可新建课程，或把复制的内容粘贴到选中的日期和时段。

新建或编辑课程时，先填课程名、老师、地点和备注。需要批量排课时，设置开学日期，再选择周次、星期和节次。开学日期所在周的周一是第一周的起点，相邻节次合为一次上课，跳开的节次分别排课。

通过「课程方格模式设置 → 课程表管理」导入教务 JSON 文件，或点击课程表右侧的导出按钮分享文件。文件沿用武大教务个人课表的 `kbList`，一条记录可包含课程名 `kcmc`、教师 `xm`、地点 `cdmc`、备注 `bz`、周次 `zcd`、星期 `xqj`、节次 `jcs` 及精确起止时间 `kssj`、`jssj`。导出文件附带第一周周一 `weekOneMonday`；导入时可确认日期并保留原课表。文件交换均在本机完成。

## 核心与扩展

主页、校园和设置属于受保护的核心导航，账户、通用设置、备份和插件管理始终可达；清单、论坛、AI 及其他可选扩展可在允许范围内调整。身份与路由由稳定 ID 决定，修改显示名不影响原有功能；隐藏单个入口与停用/卸载整个插件分别处理。

外部插件包固定包含 manifest.json、main.js、LICENSE.txt 三个文件，通过 SDK 的 Python 标准库工具生成 `.luoplugin`。宿主校验 JSON 界面与权限，并限制脚本执行和资源占用；备份不包含脚本与执行授权，恢复的数据先封存，同 ID 插件重新导入时仍需确认才可复用。SQLite 与插件文件的失败补偿不等于真实断电下的原子提交。[扩展入口](src/plugin/README.md) · [实现与限制](docs/plugins/IMPLEMENTATION.md)

## 测试与检查

在 `src/Luotopia-app/` 下运行 `flutter test`、`flutter analyze` 和 `flutter build apk --debug`；在仓库根目录运行工具测试，命令见 [测试说明](src/test/README.md)。测试覆盖声明、管理、包校验、表单和故障处理；单元测试或工具检查不能替代 Android 端的实际导入、资源释放与原页面截图验收。

插件机制早期验收记录中，Flutter 全套 83 项测试、全 App 静态分析及 Android 原生运行时 4 项测试通过；实际 UI 验证与 44 对受控视觉比对的范围和限制见 [实现与验收说明](docs/plugins/IMPLEMENTATION.md)。

可通过 [课程 CI 配置](.github/workflows/course-check.yml) 和 [GitHub 运行记录](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/workflows/course-check.yml) 核对对应提交。历史运行记录不代表本轮提交状态；核验远程 CI 与最终制品时，需记录对应的实际提交和日志。

PR 与 `main` 分支的自动 CI 仅保留基础检查，不自动构建 APK；签名打包与真机/设备集成测试仅支持手动触发执行；打 tag 发布时直接复用已构建完成的制品，不重复打包。工作流配置见[签名构建](.github/workflows/release-apk.yml)、[设备集成](.github/workflows/android-campus-cards.yml)和[tag 发布](.github/workflows/publish-tagged-apk.yml)。

课程当前选用 GitHub v1.2.0 Release APK（[下载页面](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/tag/v1.2.0)），对应源码提交为 `45c5856`，GitHub Actions 构建运行编号为 `47840754213`，APK 文件 SHA256 校验值为 `24893c8960696e6af72f339663cd3a84f222ad36acb49c7d401e8f599b97ef80`。历史上基于五张校园卡片的验收结论针对的是旧制品，不等于本次仓库清理后源码的验收结果。

## 协作与贡献入口

在 GitHub Issues 或 PR 中说明问题与验收条件，并在个人分支提交改动。由另一位组员审查，作者回应或修改后交审查人复核，再由小组确认合并。需保存作者、审查人、所审提交、审查意见及处理结果；平台不可用时将上述信息写入 README。

本项目由第二组完成。下表依据公开 PR、审查意见和 Git 提交整理。

## 成员贡献与 AI 核验

| 姓名 | 学号 | 公开账号 | 可核对实质贡献 | 公开审查记录 | 本人 AI 核验记录 |
| --- | --- | --- | --- | --- | --- |
|  |  | awaqwq23（Git 提交亦见 awaqwq233） | [#2](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/2) 插件机制；[#15](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/15) 开发指南；[#16](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/16) SPI 示例与预检测试；[#25](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/25) 校园五卡补全 | [#19 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/19#pullrequestreview-6185026729) 指出旧版备份兼容问题；[#18 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6185345910) 复核 TLS 并登记后续读端修复 | 尚未提供 |
|  |  | xiaoxiaolanfeng（PR 发起账号） | [#7](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/7) 图书；[#8](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/8) 蹭课；[#9](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/9) 给分；[#10](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/10) 资料；[#11–14](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/11) 返回栈与记账、作业、空档插件 | [#18 请求修改](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6166408852) 指出 TLS 握手取消和超时资源释放问题 | 尚未提供 |
|  |  | Enchograph | [#18](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18) TLS/SNI；[#19](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/19) 内置插件备份；[#20](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20) 核心导航默认顺序 | [#18 回复](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#issuecomment-7398273360) 解释 RawSecureSocket 修复及149 passed / 1 skipped；独立审查他人的公开证据尚未确认 | 尚未提供 |
|  |  | Mushayuki | [#4](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/4)、[#5](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/5) CI/签名发布；[#17](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/17) 许可；提交 `1a7f51c` 项目版本构建 | [#8 班号归并审查](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/8#pullrequestreview-6103531040) 指出 662 条排课记录包含 513 个教学班，并要求将共同授课教师纳入搜索。作者在提交 `b37fbc4` 修复，两项改动通过[后续 CI](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47060468966)。 | 尚未提供 |

Review 处理结果：已按评审意见补齐 TLS 取消/超时处理，后续读端关闭修复提交于 `9ae40c7` 并合入 `3d92805`；备份兼容修复提交于 `5f6dc0f` 并合入 `dd0cc10`。核对时 #22、#24 仍显示未合并，但对应修复已通过集成提交合入当前基线，核验时需结合提交记录查看。

AI 辅助核验的已知记录：本次交付整理使用 AI 比对公开 PR/Actions、Git 提交和 APK 摘要，曾发现同一源码的两份 APK 版本字段不同，历史五卡实测与正式发行物分别登记；当前课程制品采用上文列明的 v1.2.0 Release APK。测试记录保留早期失败和后续通过结果。各成员开发阶段采用或拒绝 AI 建议的个人记录尚未取得，需由本人补充；不据此登记“未使用”。

## 许可与已知限制

项目自有代码采用 [MIT License](LICENSE)，允许使用、修改和分发，须保留版权及许可声明。第三方代码、字体、图标和照片沿用各自许可，不因根许可证而改为 MIT。选择依据、范围及 APK 声明见 [许可与第三方声明](docs/LICENSES.md)。

外部执行仅开放Android，已验证Android 35模拟器同一APK导入、三个入口、重启及受控视觉回归；arm64真机和登录校园服务尚未验证。进程内引擎不是系统级沙箱。课程制品来源与摘要见上文发布说明。
