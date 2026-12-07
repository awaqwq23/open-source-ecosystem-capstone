# 独立 SDK 测试记录（2026-11-21）

测试在实现之前编写，未采用源文本grep断言。运行环境为Windows，使用Python 3.12（Codex bundled runtime）与Node v24.22.3。

于仓库根目录执行以下命令：

```text
python -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests
node src/samples/plugins/study-time/test.mjs
```

RED阶段：首次执行时manifest.json与main.js尚未创建，Python抛出FileNotFoundError，Node抛出ENOENT。补齐样例后再次执行，Python正向包内容测试因pack.py缺失返回2而失败，Node VM脚本行为测试通过，由此确认全拒绝实现无法通过打包成功路径。因Windows下大小写等价的文件名会覆盖同一文件，曾导致该无效fixture报出非预期错误；现已移除该不适用fixture并改测多余子目录，不作为产品缺陷记录。

GREEN阶段：完成pack.py后，首轮3个unittest测试方法全部通过，其中invalid_manifest包含11项独立CLI负例，bad_files_and_limits包含4项独立CLI负例；后续新增重复JSON键与禁止覆盖发行物两项验证，最终5个测试方法全部通过，Node VM行为测试亦通过。unittest基于临时真实目录通过subprocess启动实际CLI，并使用zipfile校验产物内容；VM加载实际main.js调用provider，断言其返回值与异常。覆盖范围如下：

- 标准三文件压缩包及解压后的manifest身份校验。
- 保留或非法ID、未知API、布尔类型schema版本、含前导零的版本号、非法entry、宿主字段、未知权限、越权allowedViews、重复贡献及越界配置默认值。
- 多余文件或目录、超过2MiB的脚本以及非UTF-8编码的许可文件。
- 明确拒绝重复JSON键，并确保已有输出包内容不被覆盖。
- `30,45→75`、0与1440边界值，空项、负数、小数、科学计数法、十六进制、超额、NaN及非字符串输入，超过100项或500字符，未知action或view，以及preferences配置展示。

本次未执行真机导入、宿主集成、Flutter构建、引擎硬限额或中断测试及设备视觉检查。打包预检不等同于安全认证或发布验收。

随后将校验规则与宿主 manifest 配置对齐：配置 key 仅限字母开头且仅含字母、数字或下划线，长度上限为48个字符；choice 选项最多100项。为此补充了非法配置 key 与包含101项 choice 的 CLI 实际负例，当前 invalid_manifest 共覆盖13项负例，5个测试方法及 Node 行为测试均全部通过。

## 完整预检边界与桥接回归补充

接着先行补充 CLI 测试：涉及 metadata、count、icon、color、DNS 顶级域名、UTF16 文本、选项及 1MiB 许可的18项负例在运行时均意外成功，出现18项 RED，而边界合法值测试通过。随后补齐对应的打包校验逻辑，7个测试方法全部转为 GREEN。此外，针对仅含 BOM 或 Unicode 空白的脚本与许可新增两项 CLI 负例，最初得到2项 RED；调整为按 Dart trim 字符集判空后，已将其纳入最终测试集。

最终执行的验证命令为：`python -B -m unittest discover -s src/plugin/luotopia-plugin-sdk/tests`（涵盖8个测试方法）；`node src/samples/plugins/study-time/test.mjs`；`node src/plugin/luotopia-plugin-sdk/tests/bridge-security.mjs`。

桥接测试直接执行 App 实际提取的 _bridgeSource，并验证以下边界：Object 与 Array 原型的 toJSON 无法向队列注入消息；1000次 storage.get 调用最多生成16个 pending 记录，其余984个 Promise 拒绝均被捕获；消息回复不会重置调用额度；已绑定的 pluginId、contributionId、viewId 及 host 方法不可替换；插件自定义的 toJSON 返回值会作为 INVALID_VIEW 被拒绝。此前在只读漏洞复现中曾实际产生1000条伪造 host 消息，在宿主侧通过 freeze 原型等方式修复后，该回归检查已通过。需注意，该 Node 测试未运行 Dart worker，也不涉及 native 引擎资源释放的验证。
