# 测试入口与验收

App 端保留 [Flutter测试](../Luotopia-app/test)，插件测试位于 [test/features/plugins](../Luotopia-app/test/features/plugins)，服务端原有测试参见 [Go课表包测试](../Luotopia-server/internal/modules/sub_apps/school_timetable/app/package_test.go)。

从 `src/Luotopia-app/` 运行：

```text
flutter test
flutter analyze
flutter build apk --debug
```

在仓库根目录执行独立工具检查：

```text
python -B -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests
node src/samples/plugins/study-time/test.mjs
node src/samples/plugins/school-timetable/test.mjs
node src/samples/bundled-plugins/test.mjs
node src/plugin/luotopia-plugin-sdk/tests/bridge-security.mjs
```

可选的真实网络检查为 `dart run src/test/plugin_https_smoke.dart`，通过实际宿主网络实现连接公开 HTTPS 站点以验证 TLS 连接与响应；该项依赖联网，不纳入离线 CI。Android 原生执行检查需在 App 目录运行 `flutter test integration_test/plugin_runtime_test.dart -d <测试设备ID>`，且仅在隔离测试设备上执行。

| 范围 | 核查内容 |
| --- | --- |
| manifest与包 | 涵盖三个贡献、allowedViews、权限与边界校验，以及重复 JSON 键、ZIP 路径/大小/CRC 等非法包测试 |
| 管理与持久化 | 涵盖核心保护、可选移除与恢复、顺序、revision、安装/更新失败及备份封存与容量控制 |
| 表单与桥接 | 涵盖实际输入 30,45 计算 75、错误输入处理、动作绑定、防重复、原型篡改及 pending 限制 |
| 真实Android后端 | 涵盖导入同一 APK、死循环/内存/Promise/取消异常、native 释放及其他核心功能可用性 |
| 原业务和外观 | 涵盖原导航、校园、设置、主题/尺寸及认证/返回流程的实际操作与截图对比 |

本轮的执行数量、构建、实际 UI 及设备结果已记录于 [实现与验收说明](../../docs/plugins/IMPLEMENTATION.md)。本节证据仅覆盖实际执行通过的项目，受资源或设备限制未验证的项目不计入已通过范围。A12 故障注入采用独立临时副本，不在产品源码中保留错误逻辑。

旧版 [CSV合成样例](../samples/timetable-date-export.json) 仅作为历史资料留存，未接入本轮插件，也不作为当前扩展的验收依据；[课程CI配置](../../.github/workflows/course-check.yml) 的实际远程结果需按具体提交进行核对。

在发布构建阶段，系统会校验各 Flutter ABI 对应的 QuickJS 动态库，以及预置与市场插件资源是否与当前提交逐字节匹配；在仓库根目录执行 `python src/test/check_plugin_apk.py <APK路径>` 即可完成复核。

## 课表业务回归与历史 CSV 样例

在仓库根目录执行以下 PowerShell 命令即可。Go 版本以服务端 go.mod 为准，课程使用的 Flutter 版本为 3.38.5。

```powershell
$env:TIMETABLE_CONTRACT_BUNDLE = Join-Path ([System.IO.Path]::GetTempPath()) ("luotopia-" + [guid]::NewGuid() + ".sqlite.gz")
Push-Location src/Luotopia-server
go mod download
go mod verify
go vet ./...
go test -count=1 -mod=readonly ./...
Pop-Location
Push-Location src/Luotopia-app
if (!(Test-Path .env)) { Copy-Item .env.example .env }
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
Pop-Location
python -B -m unittest discover -s src/test -v
```

| 覆盖范围 | 输入和断言 |
| --- | --- |
| Go 与 Flutter 的全量包契约 | Go 端读取合成 SQLite 源包并调用生产代码生成压缩数据包，随后 Flutter 端导入该文件并搜索“软件工程”，核对教学班的周五、第 1 和 2 周及教室 3区1-101；CI 会将 Go 作业产出传递给 Flutter 作业。 |
| 增量同步与详情 | 测试读取课程 JSON 样例，经由真实 Drift 数据库、Riverpod 查询与详情逻辑，核对首周周一、星期、周次、节次和地点，并覆盖无匹配课程与无效教学班 ID 场景；页面测试则从真实全校课表页输入关键词，点击课程与教学班并核对详情中的地点。 |
| CSV 日期及行数 | 验收工具会比对课程 JSON 中的两个预期日期，示例测试覆盖正常结果、将第三周错写成第二周、缺行、重复行以及空结果。 |

在 App 目录单独运行 Flutter 测试时，仅跨语言用例依赖上述环境变量；若已设置路径但对应文件缺失，测试将失败。如需检查实际导出的 UTF-8 CSV，可运行：

```powershell
python src/test/check_export.py export.csv --date-column 日期
```

请将最后一个参数替换为实际表头。正确样例的退出码为 0；若将 2026-09-21 改为 2026-09-14，工具会输出实际与预期值并返回 1，恢复后可重新通过。该校验器仅验收样例的日期列与行数，本轮运行时插件的验收见上文插件测试。

[课程 CI](../../.github/workflows/course-check.yml) 会对变更的 Dart 文件执行格式检查，并对 App 全量执行静态分析与测试；依赖检查则涵盖 Flutter 锁文件与 Go 模块的完整性。
