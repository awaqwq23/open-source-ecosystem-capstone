# 核心源码

原项目中的校园、课表、账户及其他业务继续沿用既有工程目录。新增的统一插件机制由管理器统筹调度 navigation、campusCard 与 settingsRow 三类入口：受保护的核心项维持可达状态，可选内置项复用原有页面，外部 JS 插件则通过公开协议完成接入。

- [Flutter App 源码](../Luotopia-app/lib)
- [插件域、管理、运行时与UI](../Luotopia-app/lib/features/plugins)
- [内置受信贡献目录](../Luotopia-app/lib/features/plugins/domain/builtin_plugins.dart)
- [全校课表核心模块](../Luotopia-app/lib/features/pages/campus/sub_apps/all_school_timetable)
- [Go 服务端源码](../Luotopia-server)
- [Astro 展示站源码](../Luotopia-website)

外部插件运行于 Android 平台，其余平台仍保留内置功能与管理界面。当前架构可参阅[系统设计](../../docs/Luotopia.docx)，开发阶段的设备测试情况见[实现与验收说明](../../docs/plugins/IMPLEMENTATION.md)。
