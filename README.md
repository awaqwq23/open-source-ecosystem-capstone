# Luotopia

Luotopia 是面向高校学生的校园工具应用，本次课程项目在开源仓库 [Enchograph/Luotopia](https://github.com/Enchograph/Luotopia)（基线提交 `e40a726`）之上构建了完整的插件扩展体系。如需开发外部插件，可查阅[插件开发指南](docs/plugins/DEVELOPMENT.md)与 [SPI v1 接口手册](docs/plugins/API-REFERENCE.md)。

## 用户、场景与范围

**目标用户与核心流程**：高校学生日常使用课表、校园卡片、设置项与插件广场管理校园工具。以离线学习统计插件为例，学生在插件广场导入 `study-time-1.0.0.luoplugin`，经宿主校验、权限确认与试运行后，校园页随即出现“学习统计”入口；输入 `30,45`，插件计算并显示 `合计 75 分钟；目标 120 分钟`，输入负数或非法字符时直接弹出范围校验提示。

**基础能力与扩展能力**：
- **已有起点与基础能力**：继承自 `Enchograph/Luotopia`（`e40a726`），保留课表查询、日程清单、校园论坛、天气展示、账户与数据备份等原生功能。
- **本次新增扩展能力**：新增统一插件管理体系与插件广场（发现、已安装、系统功能），开放导航栏（`navigation`）、校园卡片（`campusCard`）、设置行（`settingsRow`）三处贡献点，提供独立 SDK 与 Android 端 QuickJS 运行时，并交付餐品选择、番茄钟、校园记账、作业清单、课表空档、学习统计等插件。
- **本次边界**：非 Android 平台暂不开放外部脚本执行（调用时返回 `UNSUPPORTED_RUNTIME`）；不改动原有账号、教务、AI 与 SQLite 核心业务表结构；备份文件不包含外部插件脚本与执行授权。

**仓库与文档入口**：
- 源码仓库：[awaqwq23/open-source-ecosystem-capstone](https://github.com/awaqwq23/open-source-ecosystem-capstone)（公开完整版 `main` 源码提交 `eca9a3398c3decef768c52bea00856208d64fc20`；课程包采用独立的精简快照与本地标签 `course-group2-app-slim`）。
- 系统设计文档：[docs/Luotopia.docx](docs/Luotopia.docx)（补充协议与实现记录见 [SPI v1 规范](docs/plugins/SPI-v1.md)与[插件实现与验收说明](docs/plugins/IMPLEMENTATION.md)）。

## 课程精简包范围

本课程精简包仅保留 `src/Luotopia-app` 以及 `src/main`、`src/plugin`、`src/samples`、`src/test` 目录；其余五个 Luotopia 模块未包含在精简包内，如需查看或使用，可通过公开 `main` 分支的完整提交 `eca9a3398c3decef768c52bea00856208d64fc20` 获取。

完整模块永久链接：[Luotopia-data](https://github.com/awaqwq23/open-source-ecosystem-capstone/tree/eca9a3398c3decef768c52bea00856208d64fc20/src/Luotopia-data)、[Luotopia-docs](https://github.com/awaqwq23/open-source-ecosystem-capstone/tree/eca9a3398c3decef768c52bea00856208d64fc20/src/Luotopia-docs)、[Luotopia-server](https://github.com/awaqwq23/open-source-ecosystem-capstone/tree/eca9a3398c3decef768c52bea00856208d64fc20/src/Luotopia-server)、[Luotopia-tools](https://github.com/awaqwq23/open-source-ecosystem-capstone/tree/eca9a3398c3decef768c52bea00856208d64fc20/src/Luotopia-tools)、[Luotopia-website](https://github.com/awaqwq23/open-source-ecosystem-capstone/tree/eca9a3398c3decef768c52bea00856208d64fc20/src/Luotopia-website)。

随包提供的 Git 历史仅保留上海时间 2026-11-01 起的记录，此前历史已截断，但公开仓库中的既有提交与 PR 记录保持不变。历史 CI 检查结果均对应完整版源码，不代表本次精简包已通过相同检查。

## 快速开始

### 环境要求
- Flutter `3.38.5`（Dart `3.10.4`）、JDK `17`、Android SDK（构建和运行 App）
- Node.js `18+` 与 Python `3.10+`（运行独立扩展示例、SDK 打包与校验脚本）

### 本地构建与运行（App）
在仓库根目录（`project/`）打开 PowerShell，切换至 `src/Luotopia-app` 执行：

```powershell
Set-Location src/Luotopia-app
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
flutter pub get
flutter test
flutter analyze
flutter build apk --debug
```

`.env.example` 仅包含公开示例服务地址，不包含任何真实密钥；如需联调服务端，可参考[原项目开发说明](docs/UPSTREAM-DEVELOPMENT.md)。

### 离线复现核心扩展样例（桌面端）
无需搭建 Android 环境，在仓库根目录（`project/`）直接运行独立扩展示例：

```powershell
node 独立扩展示例/test.mjs
node 独立扩展示例/run.mjs 30,45
node 独立扩展示例/run.mjs -1
```

预期结果：
- `test.mjs` 全部断言通过；
- `run.mjs 30,45` 输出 `合计 75 分钟；目标 120 分钟`；
- `run.mjs -1` 输出 `每项必须是0到1440的整数，最多100项、500字符。`。

已验证的签名 APK（内部版本 `1.2.0` / 版本码 `34`，复用原件）见 [GitHub Release v1.2.0](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/tag/v1.2.0)，发行包运行方式与 SHA-256 核对命令见并列发布的 [../release/RELEASE.md](../release/RELEASE.md)。

## 核心与扩展

宿主应用固定保留“课表、校园、插件广场、我的”四个底部核心入口，页面身份和路由由稳定 ID 绑定，修改显示名称、隐藏单个入口与停用/卸载插件互不干扰。系统分层、依赖方向与 SPI 接口细节见[系统设计文档](docs/Luotopia.docx)第 3–5 章。

**独立扩展打包与接入**：
- 外部插件包（`.luoplugin`）为标准 ZIP 文件，固定包含 `manifest.json`、`main.js` 和 `LICENSE.txt` 三个 UTF-8 文件。
- 在仓库根目录使用 Python 标准库即可打包，无需 Flutter 环境：

```powershell
python src/plugin/luotopia-plugin-sdk/pack.py 独立扩展示例 build/study-time-1.0.0.luoplugin
```

- 在 Android 端进入“插件广场 -> 导入插件文件”选择 `.luoplugin`，确认权限并通过逐入口试运行后，新入口立即出现在声明位置；在“已安装”页可随时停用或卸载，全程**无需重启或重新打包宿主应用**。
- 备份恢复时，缺失对应插件包的数据会处于封存状态，重新导入同 ID 插件并经用户确认后可恢复使用。

**核心源码零改动核验方法**：
仅在独立目录维护插件的三个文件并运行 `pack.py` 生成 `.luoplugin`，导入宿主使用后，在仓库根目录执行 `git status` 与 `git diff src/Luotopia-app`，宿主源码树保持零改动。同理，使用公开 SDK 对校园记账插件打包后，其三项载荷与 APK 内置市场插件完全一致，接入过程未修改宿主核心代码。

## 测试与检查

### 测试命令与覆盖范围
在 `src/Luotopia-app/` 目录执行 App 测试与静态检查，在仓库根目录（`project/`）执行 SDK、插件与工具测试（完整列表见[测试入口说明](src/test/README.md)）：

```powershell
# 1. App 端（执行目录：src/Luotopia-app）
flutter analyze
flutter test

# 2. 插件与工具端（执行目录：project 根目录）
python -B -m unittest discover -v -s src/plugin/luotopia-plugin-sdk/tests
python -B -m unittest discover -v -s src/test
node 独立扩展示例/test.mjs
node src/samples/plugins/school-timetable/test.mjs
node src/samples/bundled-plugins/test.mjs
node src/plugin/luotopia-plugin-sdk/tests/bridge-security.mjs
```

| 测试类别 | 验证内容与关键断言 |
| :--- | :--- |
| 正常路径 | 插件清单解析、三处贡献点注册与排序、`study-time` 输入 `30,45` 返回 `75` 分钟、v3/v4 备份导入导出、全校课表增量同步与详情查询 |
| 边界与失败 | 负数/超长/超项输入拦截、ZIP 路径穿越与超限（5 MiB / 10 MiB）拒绝、JSON 重复键拦截、非 443 端口及内网地址屏蔽、单次调用 15 秒超时隔离与原型污染拦截 |
| 扩展集成 | 5 个随包真实校园插件及借阅卡边界用例、SDK 打包契约校验、`check_plugin_apk.py` 校验 APK 内置资源与对应发布源码一致、Android 设备 QuickJS 运行时集成测试手动入口（`integration_test/plugin_runtime_test.dart`） |

### 故障注入与恢复演示
可在本地快速演示测试捕获缺陷的过程：
1. 在临时副本中打开 `独立扩展示例/main.js`，将第 25 行的 `sum + Number(value)` 改为 `sum - Number(value)`；
2. 在仓库根目录运行 `node 独立扩展示例/test.mjs`，用例因 `30,45` 计算出 `-75` 而断言失败；
3. 将运算符改回 `+` 后再次运行 `node 独立扩展示例/test.mjs`，测试恢复通过。

### 基础检查与 CI 状态
- **基础检查**：Flutter 端执行 `flutter analyze` 与 Dart 格式检查；Go 服务端检查须从上述完整版永久链接取得源码后执行；插件端执行 SDK 单元测试与 `bridge-security.mjs` 安全检查。
- **CI 配置与结果**：流水线位于 [.github/workflows/course-check.yml](.github/workflows/course-check.yml)、[.github/workflows/release-apk.yml](.github/workflows/release-apk.yml) 和 [.github/workflows/publish-tagged-apk.yml](.github/workflows/publish-tagged-apk.yml)；公开完整版的 PR 与 `main` 自动仅运行服务端与应用源码测试（相关 PR 检查见 [GitHub Actions Run 47858177091](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47858177091)），签名构建与 Android 设备验收改为手动触发。

## 协作与贡献入口

日常开发通过 GitHub Issues 登记需求与缺陷，成员从主分支拉取个人分支提交代码并发起 PR，由至少一名其他组员 Review 提出具体意见，作者修改回应并经审查人复核、CI 通过后合并至 `main`。

**代表性 PR 与 Review 记录**：

- **PR #18（插件 HTTPS TLS/SNI 支持）**：李颜铭与曾楚豪分别在 [Review 1](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6185345910)、[Review 2](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6166408852) 中指出读端处理与资源释放问题，作者于提交 `9ae40c7` 修复并通过复核。
- **PR #20（核心导航默认顺序）**：曾楚豪在 [Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20#pullrequestreview-6166408268) 中指出排序测试问题，作者修复并通过复核后合并。

## 成员贡献与AI核验

- **陈宏宇**：主责核心系统（路由导航、基础数据、备份兼容、受控网络）。
- **李颜铭**：主责插件接口与宿主扩展（SPI v1、SDK、三处贡献点、生命周期管理）。
- **曾楚豪**：主责独立插件与校园市场示例（需求到打包验证的完整链路）。
- **李锡浩**：主责 CI/CD、测试体系、签名发布与许可证合规管理。

| 姓名/学号 | 本人实质改动及Commit/PR | 审查他人的改动及结果 | 关键决策与AI核验 |
| :--- | :--- | :--- | :--- |
| 陈宏宇<br>2024302111368 | [#18](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18) TLS/SNI 支持<br>[#19](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/19) 内置插件备份<br>[#20](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20) 核心导航默认顺序 | [PR #18 修复与测试复核回复](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#issuecomment-7398273360)。 | 采纳AI建议核对 `plugin_backup_test.dart` 核心断言，依据同源码树 [CI 47683026476](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47683026476) 复核 schema 1/2 导出与校验行为，确认通过。 |
| 李颜铭<br>2024302111400 | [#2](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/2) 插件机制；[#15](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/15) 开发指南<br>[#16](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/16) SPI 示例与预检<br>[#25](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/25) 校园五卡补全 | [#19 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/19#pullrequestreview-6185026729) 指出旧版备份兼容问题（`5f6dc0f` 修复）<br>[#18 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6185345910) 复核 TLS 并登记读端修复（`9ae40c7` 修复）。 | 采纳AI建议补查 SDK 测试套件；在根目录执行 `python -B -m unittest discover -v -s src/plugin/luotopia-plugin-sdk/tests`，8 项全部通过。 |
| 曾楚豪<br>2024302111378 | [#7](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/7) 图书、[#8](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/8) 蹭课、[#9](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/9) 给分、[#10](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/10) 资料<br>[#12](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/12) 独立校园记账插件 | 在 [#18](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/18#pullrequestreview-6166408852) 与 [#20](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/20#pullrequestreview-6166408268) 中指出资源释放与排序测试问题，作者修复后合并。 | 采纳AI建议核对内置插件覆盖；运行 `node src/samples/bundled-plugins/test.mjs`，10 个内置插件及借阅卡边界用例全部通过。 |
| 李锡浩<br>2024302111070 | [#4](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/4) 与 [#5](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/5) CI 与签名发布流程<br>[#17](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/17) 许可说明；`1a7f51c` 版本构建 | [#8 Review](https://github.com/awaqwq23/open-source-ecosystem-capstone/pull/8#pullrequestreview-6103531040) 指出教学班归并与共同授课教师搜索范围问题，作者于 `b37fbc4` 修复并通过 [CI 47060468966](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47060468966)。 | 采纳AI建议核对签名与标签发布边界；在 `src/test` 执行 `python -B -m unittest -v test_signing_config test_tag_release`，7 项全部通过。 |

## 许可与已知限制

- **许可证与选择理由**：项目自有代码采用 [MIT License](LICENSE)。沿用上游协议有助于保持兼容，且 MIT 条款简洁宽松，便于校园工具二次开发和第三方插件自由分发，只需保留版权与许可声明。
- **第三方依赖与合规声明**：依赖的开源库、字体、图标及图片遵循各自原有许可，完整清单与 APK 第三方声明见 [docs/LICENSES.md](docs/LICENSES.md)。
- **已知限制**：外部插件脚本运行目前只支持 Android 平台，桌面端和 iOS 端保留原生页面与插件管理界面；图书借阅等五张校园卡的模拟器界面实测记录对应历史提交 `5043073`。最终版本交付状态见 [../release/RELEASE.md](../release/RELEASE.md)。
