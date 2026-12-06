# 课程版本交付记录

## 源码与版本

官方源码基线及 `v1.1.0` 标签目标：`5043073a52378968e5f67327cb3752b515d5faa9`。公开入口：[仓库](https://github.com/awaqwq23/open-source-ecosystem-capstone)、[v1.1.0](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/tag/v1.1.0)。第二组在这一基线上更新课程文档。提交 ZIP 中的外层 release/RELEASE.md 记录最终文档提交和标签；程序基线仍为 v1.1.0。

## 直接实测的验收制品

- 文件：`已验证交付物/luotopia.apk`，101866215 字节。
- SHA-256：`1866e55cd93e03752bc47fec9f4de33180be516a1300c814d7c617ca36fd2c24`。
- 来源：[成功构建47538021733](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47538021733)，artifact `15939859839`，名称 `signed-apk-5043073a52378968e5f67327cb3752b515d5faa9-1`。
- 内部版本：1.0.0 / versionCode 22。该制品与官方 v1.1.0 对应同一源码提交，课程包按模拟器直接实测结果选用此制品。
- 第三台 MuMu Android 15 模拟器完成五卡测试。图书借阅保存后重开可读，课程给分保存 87.5 后均值为 87.50，学习资料可检索和分享，蹭课可往返翻页，校园新闻可刷新并打开原文链接。前两次借阅用例失败，最后一次五项全部通过（20261206012243-results.json）。测试后已清理样例。

## 正式 v1.1.0 的关系

[正式 APK](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/download/v1.1.0/luotopia.apk) 与[摘要文件](https://github.com/awaqwq23/open-source-ecosystem-capstone/releases/download/v1.1.0/luotopia.apk.sha256)均可公开下载；正式 APK 实算 SHA-256 为 `5a99d42a1ce50f0a9c37bffa63a533ed19b7107f4d6ea2c4b2723ab821602d4c`。构建 [47545989092](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47545989092) 运行成功；标签发布运行 [47547545741](https://github.com/awaqwq23/open-source-ecosystem-capstone/actions/runs/47547545741) 记录为 failure，公开 Release 资产虽已另行核实可用，但不能将该工作流记为成功。

两份 APK 各含 2254 个 ZIP 条目，其中 2253 项未压缩内容摘要一致。唯一差异在于 AndroidManifest.xml 的 versionName 1.0.0→1.1.0、versionCode 22→23；classes.dex、15 项原生 lib、842 项 assets、1292 项 res 与 resources.arsc 均相同。v2 签名块不同，但签名证书相同（SHA-256 `1ccebf4e8128dc91c56b15310b1a65abcb37fcbb6f7421d4b9e259ffc5f90780`，CN=Luotopia）。正式 APK 未另行安装重测五卡，模拟器通过结论仅对应上节的验收制品。

## 使用与检查

在 Windows PowerShell 中进入交付物目录：

```powershell
Get-FileHash .\luotopia.apk -Algorithm SHA256
adb install -r .\luotopia.apk
```

需使用可运行 APK 的 Android 环境；本次模拟器实测证据对应 MuMu 模拟器第三台。构建环境与源码测试入口见根目录 README；本次整理未重跑全套 Flutter 测试，CI 结果以链接记录为准。五卡测试结束后，已清理借阅、给分及收藏样例。

交付范围包括源码、完整可达的 Git 协作历史、文档、依赖声明、许可证、样例，以及唯一经模拟器直接实测的 APK。根目录 README 已登记实质贡献与交叉审查证据；目前尚缺成员个人身份信息、部分独立审查记录及个人 AI 使用说明。

本次对验收 APK 运行仓库内的插件包一致性检查并通过；Python SDK 的 8 项测试与课程工具的 11 项测试均通过，学习统计、模拟课表、随包插件及桥接检查也已通过。

## 课程验收决定

RELEASE。提交包选用直接完成设备验收的签名 APK，配套提供学习统计插件及运行说明。课程文档更新不涉及程序源码。个人 AI 核验和部分成员互审的证据情况见项目 README。
