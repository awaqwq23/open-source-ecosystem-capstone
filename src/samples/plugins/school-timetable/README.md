# 我的教务课表

该插件为独立校园卡片插件，仅声明 `schoolTimetable.read`；安装后点击“读取课表”即可使用。
若未登录，系统会提示前往应用账户页登录；若尚未导入课表，则提示在原课程表页面完成导入。
用于展示应用内已导入的武大课表，支持切换不同课表，每次显示前 50 次课程。
该数据为本地快照，不包含任何凭据，也不会代为登录、刷新教务数据或修改课程。

通过 `node test.mjs` 验证了初始视图、未登录提示以及模拟快照的显示效果；发布包为 `release/school-timetable-1.0.0.luoplugin`。
本节证据覆盖上述已测范围，未包含真实 Android 设备上的安装与账号读取。

Privacy boundary: only timetables imported in the current unchanged WHU login session are accessible. Account/status changes revoke session provenance and clear open plugin results. Legacy or synced snapshots and snapshots from before restart fail closed; reimport to enable access. No owner identifiers reach the plugin.
