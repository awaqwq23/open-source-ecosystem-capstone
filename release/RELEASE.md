# 课程版本交付记录

## 源码与版本

本项目以 `v1.1.0` 作为程序基线，官方源码基线及 `v1.1.0` 标签对应目标为 `5043073a52378968e5f67327cb3752b515d5faa9`。项目的公开访问入口包括 [仓库](https://github.com/awaqwq23/open-source-ecosystem-capstone) 与 [v1.1.0](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/tag/v1.1.0)。

第二组基于上述基线完成课程文档的更新。最终文档的提交记录与标签信息见提交 ZIP 包外层的 `release/RELEASE.md` 文件，程序版本基线保持 `v1.1.0` 不变。

## 直接实测的验收制品

课程包依据模拟器直接实测结果选用该验收制品。制品文件为 `已验证交付物/luotopia.apk`，大小 101866215 字节，SHA-256 校验值为 `1866e55cd93e03752bc47fec9f4de33180be516a1300c814d7c617ca36fd2c24`。该制品来源于 [成功构建47538021733](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47538021733)，对应 artifact 为 `15939859839`，名称为 `signed-apk-5043073a52378968e5f67327cb3752b515d5faa9-1`，内部版本为 1.0.0（versionCode 22），与官方 v1.1.0 对应同一源码提交。

在第三台 MuMu Android 15 模拟器上完成了五卡测试，具体结果如下：
- 图书借阅：保存后重新打开可正常读取。
- 课程给分：保存 87.5 后计算均值为 87.50。
- 学习资料：支持检索与分享。
- 蹭课：支持往返翻页。
- 校园新闻：支持刷新并打开原文链接。

测试过程中，前两次借阅用例失败，最后一次五项测试全部通过（记录文件：`20261206012243-results.json`）。测试完成后已清理相关样例数据。

## 正式 v1.1.0 的关系

[正式 APK](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/download/v1.1.0/luotopia.apk) 与 [摘要文件](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/download/v1.1.0/luotopia.apk.sha256) 目前均支持公开下载，正式 APK 实测计算的 SHA-256 摘要为 `5a99d42a1ce50f0a9c37bffa63a533ed19b7107f4d6ea2c4b2723ab821602d4c`。构建任务 [47545989092](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47545989092) 已成功运行；标签发布运行 [47547545741](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47547545741) 的状态记录为 failure，尽管公开 Release 中的资产已另行核实可用，但该工作流仍不能记为成功。

经比对，两份 APK 各自包含 2254 个 ZIP 条目，其中 2253 项的未压缩内容摘要完全一致，唯一差异在于 `AndroidManifest.xml` 中的版本号配置（`versionName` 由 1.0.0 变更为 1.1.0，`versionCode` 由 22 变更为 23）。其余内容如 `classes.dex`、15 项原生 `lib`、842 项 `assets`、1292 项 `res` 以及 `resources.arsc` 均相同。两者的 v2 签名块存在差异，但使用的签名证书一致（SHA-256 为 `1ccebf4e8128dc91c56b15310b1a65abcb37fcbb6f7421d4b9e259ffc5f90780`，`CN=Luotopia`）。由于正式 APK 未另行安装并重测五卡，上节中模拟器测试通过的结论仅对应当时的验收制品。

## 使用与检查

在 Windows PowerShell 中切换至交付物目录：

```powershell
Get-FileHash .\luotopia.apk -Algorithm SHA256
adb install -r .\luotopia.apk
```

运行应用需具备可安装并执行 APK 的 Android 环境，本次实测证据对应 MuMu 模拟器第三台。构建环境配置与源码测试入口见根目录 README。本次整理未重跑全套 Flutter 测试，CI 结果以链接记录为准；五卡测试完成后，已清理借阅、给分及收藏样例。

本轮已按四个模块完成 Gemini 建议、Codex 执行的 AI 技术审查；成员本人开发阶段 AI 记录及 Enchograph 审查他人的凭据仍缺。分工称呼与封面名单尚有对应关系待核对。

针对验收 APK 运行的仓库内插件包一致性检查已通过。Python SDK 的 8 项测试、课程工具的 11 项测试，以及学习统计、模拟课表、随包插件和桥接检查均已通过。

## 综合发布包

交付包位于提交根目录下的 `release/已验证交付物/Luotopia-1.0.0.zip`，内含签名 APK、独立插件、离线 Node 样例及 README；发布包 SHA256 为 `524b2408d8427e278fd79e12470d963f5ac597e8051484e526019ce5363fa882`。解压后执行 `node study-time/run.mjs 30,45`，实测输出合计 75 分钟。

## 课程验收决定

验收决定仍为 RELEASE。设备直接验收结论仅针对原记录中的签名 APK，离线 Node 样例另有 `node study-time/run.mjs 30,45` 命令实测；本轮课程文档更新不涉及程序源码改动。