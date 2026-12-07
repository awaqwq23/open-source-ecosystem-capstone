# 核心源码

原项目的校园、课表、账户和其他业务仍沿用原工程目录。新增的统一插件机制将 navigation、campusCard、settingsRow 三处入口交由管理器调度；受保护的核心项保持可达，可选内置项复用原页面，外部 JS 插件经公开协议接入。

- [Flutter App 源码](../Luotopia-app/lib)
- [插件域、管理、运行时与UI](../Luotopia-app/lib/features/plugins)
- [内置受信贡献目录](../Luotopia-app/lib/features/plugins/domain/builtin_plugins.dart)
- [全校课表核心模块](../Luotopia-app/lib/features/pages/campus/sub_apps/all_school_timetable)
- [Go 服务端源码](../Luotopia-server)
- [Astro 展示站源码](../Luotopia-website)

外部插件运行于 Android。其他平台保留内置功能和管理界面。当前架构见[系统设计](../../docs/Luotopia.docx)，开发阶段的设备测试见[实现与验收说明](../../docs/plugins/IMPLEMENTATION.md)。
