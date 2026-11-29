# 许可证选择与第三方声明

维护者于 2026-11-29 确认上游为团队自有代码并授权选择开源许可。本仓库自有代码采用 MIT，便于课程复用、修改和分发，要求保留版权与许可声明；不要求衍生代码公开。版权归各贡献者所有，第三方作品不改授权。原文见 ../LICENSE；选择依据：https://opensource.org/license/mit 。独立上游仓库不由本次改动自动更新。

| 组件 | 来源和版本依据 | 声明与用途 |
| --- | --- | --- |
| Luotopia | 本仓库 Git 提交 | 根 LICENSE；自有代码 MIT |
| flutter_qjs_next | 本地 path 依赖，包 pubspec.yaml | 包根 LICENSE，保留包装库作者；JavaScript FFI |
| QuickJS | 仓内 cxx/quickjs/VERSION.txt 和源码快照 | 各 C/H 文件头 MIT 及版权，包含 dtoa、正则、Unicode 组件；编译入 APK |
| QWeather Icons | 仓内素材快照及 Git 历史 | assets/qweather_icons/LICENSE；天气 SVG 图标 |

App 根 LICENSE 汇集自有代码、QuickJS 和天气图标原文，Flutter 自动生成 NOTICES.Z。发布检查 src/test/check_plugin_apk.py 拒绝缺失或截断声明，test_apk_licenses.py 比对源码原文。

其他 Flutter 包版本依据 pubspec.lock，Go 依据 go.mod/go.sum，网站依据 package.json 及锁文件，各自保留原许可。本次不是所有传递依赖的完整审计。网站照片继续使用网站 ATTRIBUTION.md 和 public/ATTRIBUTION.md 的逐图 CC 署名，独立插件包携带自身 LICENSE.txt。
