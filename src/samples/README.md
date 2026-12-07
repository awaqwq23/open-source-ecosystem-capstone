# 课程样例

目前的独立插件示例为 [plugins/study-time](plugins/study-time/README.md)：在同一 JavaScript 包中声明了 navigation、campusCard 和 settingsRow 三个贡献项，其中 main 用于计算逗号分隔的学习分钟数，preferences 用于展示宿主配置目标。输入 30,45 时应显示 75，而非法输入则应明确拒绝。

按照 [SDK说明](../plugin/luotopia-plugin-sdk/README.md) 将 manifest.json、main.js 和 LICENSE.txt 三个文件单独暂存后打包为 `.luoplugin`。业务行为通过 Node 脚本进行测试；实际 Android 导入、同一 APK 及设备验收结果则以 [实现与验收说明](../../docs/plugins/IMPLEMENTATION.md) 的最终记录为准。

[timetable-date-export.json](timetable-date-export.json) 保留了旧日期 CSV 方案的离线合成输入及预期结果（第 1、3 周的周一分别对应 2026-09-07、2026-09-21），该方案尚未接入当前 App 插件机制；当前扩展的设计请参见 [系统设计文档](../../docs/Luotopia.docx)。
