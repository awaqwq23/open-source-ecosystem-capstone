# 学习时长统计：独立 SPI v1 示例

该示例仅依赖公开 JSON 协议，由 main.js 执行业务逻辑。其包含 tab/navigation、card/campusCard 和 settings/settingsRow 三个贡献项：前两者共用 main，且各自 allowedViews 仅包含 main；settings 仅允许 preferences。运行无需网络或存储权限。

输入以逗号分隔的整数分钟数（单项范围 0..1440，上限为 100 项、500 字符），经 `30,45` 处理后输出 75；若输入有误，将保留原始文本并显示错误提示。preferences 界面展示宿主 config.targetMinutes（默认值为 120，范围 1..1440），如需调整请通过宿主插件配置进行修改。

在当前目录执行 `node test.mjs` 可验证真实脚本行为。打包发布时，需将 manifest.json、main.js 与 LICENSE.txt 复制到干净的暂存目录，并按 `src/plugin/luotopia-plugin-sdk/README.md` 调用 pack.py 生成安装包；test.mjs 与 README.md 严禁打入包内。本示例采用 MIT 许可。

本示例仅用于 SPI 接入验收，并不代表其他成员已完成真实业务插件开发，也不代表 App 已完成导入验收。
