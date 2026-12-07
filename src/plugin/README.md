# 插件SDK与运行后端

当前 App 开放了 navigation、campusCard 和 settingsRow 三个插件贡献位置。外部 JavaScript 包基于公开 JSON 协议返回原生界面，在 Android 端完成导入预览、授权与试运行后即可直接接入，无需重新构建宿主；其余平台保留内置功能及管理界面，执行外部插件时会返回 UNSUPPORTED_RUNTIME。

- [luotopia-plugin-sdk](luotopia-plugin-sdk/README.md) 包含 index.d.ts、基于 Python 标准库编写的 pack.py、开发说明以及 CLI/桥接测试。
- [学习时长示例](../samples/plugins/study-time/README.md) 提供三个独立的载荷文件，涵盖三个贡献位置及 preferences 配置。
- [flutter_qjs_next](flutter_qjs_next) 为 1.5.1 仓库的补丁后端，通过 App path 依赖进行装配，并非外部包可携带的原生库。
- [实现与验收说明](../../docs/plugins/IMPLEMENTATION.md) 与 [SPI](../../docs/plugins/SPI-v1.md) 记录了实际使用情况、边界条件、测试过程及 Android 模拟器的验证结果。

旧日期 CSV 扩展与 `packages/timetable_date_export/` 属于历史方案，本轮未将其作为插件实现接入。当前扩展的接入方式可参见[系统设计文档](../../docs/Luotopia.docx)，独立插件的实现细节与代码审查见[成员贡献记录](../../README.md)。
