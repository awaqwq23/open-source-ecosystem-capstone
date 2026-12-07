# Luotopia 外部插件开发指南

Luotopia Android 客户端支持直接导入 JavaScript 插件。开发者编写脚本并声明插件的显示位置后，客户端负责渲染界面，并将用户的交互操作交回脚本处理。

开发插件需要准备文本编辑器以及 Python 3.12 或更高版本；若要运行仓库中的示例测试，还需安装 Node.js；若要实际安装体验，则需要一台已安装 Luotopia 的 Android 手机或模拟器。

初次开发可以先从下文的「自习计数」卡片开始。需要查询具体方法的参数、返回值或权限时，直接查阅 [SPI v1 接口手册](API-REFERENCE.md) 即可。

## 先认识仓库

| 目录或位置 | 在插件开发中的用途 |
| --- | --- |
| [插件 SDK](../../src/plugin/luotopia-plugin-sdk/) | 用于开发辅助与打包：`index.d.ts` 为编辑器提供类型提示，`pack.py` 负责校验并生成安装包。 |
| [外部插件示例](../../src/samples/plugins/) | 提供插件示例：`study-time` 演示表单、按钮与三个入口，`school-timetable` 演示经授权后读取本地教务课表。 |
| [Flutter 客户端](../../src/Luotopia-app/) | Android 宿主所在目录，其 [插件模块](../../src/Luotopia-app/lib/features/plugins/) 包含协议与数据类型（`domain`）、数据访问（`data`）、安装管理（`application`）、脚本运行（`runtime`）及界面（`presentation`）。 |
| [QuickJS 绑定](../../src/plugin/flutter_qjs_next/) | Android 客户端通过该模块运行插件脚本，开发插件时只需调用 SDK 公开接口。 |
| [Go 服务端](../../src/Luotopia-server/) · [课表与校历数据](../../src/Luotopia-data/) · [项目工具](../../src/Luotopia-tools/) | 支撑 App 其他功能的目录；插件读取用户教务课表时，直接调用宿主提供的 `context.host.schoolTimetable`。 |

```mermaid
flowchart LR
    A["作者准备清单、脚本和许可证"] --> B["pack.py 打成 .luoplugin"]
    B --> C["用户在 Android 插件管理中确认导入"]
    C --> D["打开清单声明的入口"]
    D --> E["QuickJS 调用 render"]
    E --> F["Flutter 按节点绘制界面"]
    F -->|"用户点击按钮"| G["QuickJS 调用 onAction"]
    G -->|"返回新状态和完整界面"| F
```

## 1. 写出第一张校园卡片

在仓库外部新建 `study-counter` 目录，并在其中创建以下三个采用 UTF-8 编码的文件（清单文件需保存为无 BOM 的 UTF-8 格式）。

**`manifest.json`** 用于向 App 声明插件名称为「自习计数」，并配置用户通过校园页卡片进入 `main` 页面。示例中采用了独立 ID，正式发布时需替换为个人长期使用的 ID。

```json
{
  "schemaVersion": 1,
  "apiVersion": 1,
  "id": "org.example.study-counter",
  "name": "自习计数",
  "version": "1.0.0",
  "entry": "main.js",
  "description": "记录本次打开卡片后完成的自习次数",
  "author": "示例作者",
  "license": "MIT",
  "permissions": [],
  "networkHosts": [],
  "views": ["main"],
  "contributions": [
    {
      "id": "counter",
      "slot": "campusCard",
      "title": "自习计数",
      "icon": "book",
      "viewId": "main",
      "allowedViews": ["main"]
    }
  ],
  "config": []
}
```

**`main.js`** 通过 `render` 返回首屏内容，并通过 `onAction` 响应点击事件；这两个函数均返回下一次需要展示的完整页面。页面中的按钮节点为 `add`，触发点击时传入的动作名称为 `increment`。

```javascript
function showCount(count) {
  return {
    state: count,
    view: {
      title: "自习计数",
      nodes: [
        { type: "text", id: "total", text: "已完成 " + count + " 次" },
        { type: "button", id: "add", label: "记一次", actionId: "increment" }
      ]
    }
  };
}

globalThis.luotopiaPlugin = {
  apiVersion: 1,
  render({ state }) {
    return showCount(state ?? 0);
  },
  onAction({ actionId, state }) {
    const count = state ?? 0;
    return showCount(actionId === "increment" ? count + 1 : count);
  }
};
```

**`LICENSE.txt`** 用于存放所选开源许可证的完整文本。若沿用清单中的 MIT 许可证，可参照[示例许可证](../../src/samples/plugins/study-time/LICENSE.txt)为原创插件补充对应的版权信息。

## 2. 打包并装进 Android

在 PowerShell 中进入仓库根目录执行打包命令。以下命令默认插件目录与仓库目录位于同一父目录下，如果实际路径不同，修改第一行的目录路径即可。

```powershell
$pluginDir = (Resolve-Path ..\study-counter).Path
$package = Join-Path (Split-Path $pluginDir) 'study-counter-1.0.0.luoplugin'
python src/plugin/luotopia-plugin-sdk/pack.py $pluginDir $package
```

终端输出 `Created` 后，把生成的 `.luoplugin` 复制到 Android 设备的「下载」目录。打开 Luotopia，依次进入 **设置 → 插件管理 → 导入外部插件** 并选中该文件，确认插件名称、入口和申请权限无误后点击 **确认**。随后进入 **校园 → 自习计数**，初始页面应显示「已完成 0 次」，连续点击两次「记一次」按钮后，页面应更新为「已完成 2 次」。

上述计数值仅保存在当前打开的页面实例中。如果需要跨次打开保留计数，可以声明 `storage.self`，在 `render` 阶段读取已存数据，并在按钮的 `onAction` 回调中写入更新后的数值。具体的函数签名与存储空间上限可查阅[接口手册](API-REFERENCE.md)。

### 对照真实界面

以下两张截图来自仓库已有的 Android 验收记录，用于演示[学习时长统计插件](../../src/samples/plugins/study-time/)：左侧为导入时显示的三个入口与权限信息，右侧为输入 `30,45` 并点击「计算」后的界面结果。

| 导入时核对入口和权限 | 打开插件后验证输入和结果 |
| :---: | :---: |
| <img src="images/study-time-import.png" width="260" alt="学习时长统计的导入确认框，权限为无，列出导航栏、校园卡片和设置行三个入口"> | <img src="images/study-time-result.png" width="260" alt="学习时长统计页面输入 30,45，计算后显示合计 75 分钟，目标 120 分钟"> |

## 3. 给插件添加功能

在插件开发过程中，可以按以下常见需求定位对应的配置项与接口：

| 常见需求 | 修改位置与实现方式 |
| --- | --- |
| 增加一个入口 | 在 `contributions` 中新增独立 ID。底部导航对应 `navigation`，校园页卡片对应 `campusCard`，设置页功能行对应 `settingsRow`；不同入口支持共用同一 `viewId`。 |
| 让用户填写内容 | 在 `view.nodes` 中加入 `input` 等表单节点。按钮点击时通过 `request.actionId` 区分具体动作，并根据节点 ID 获取输入值（例如学习统计通过读取 `request.input.minutes` 获取数据）。 |
| 保存用户偏好 | 在清单的 `config` 中声明配置字段，由用户在插件管理界面修改设置，脚本再从 `context.config` 读取当前值（例如学习统计的每日目标即对应 `targetMinutes`）。 |
| 从列表进入详情 | 将详情页 ID 同时写入清单的 `views` 和当前入口的 `allowedViews`，随后在 `onAction` 中调用 `await context.host.openView(viewId)` 完成跳转。 |
| 读取武大教务课表 | 具体做法可参考[我的教务课表示例](../../src/samples/plugins/school-timetable/)。声明 `schoolTimetable.read` 后，由用户点击按钮触发读取；使用前，用户需先在当前武大登录会话中完成 App 的教务课表导入流程。 |
| 请求自己的服务 | 声明 `network.https` 并将目标域名添加到 `networkHosts`，之后在 `onAction` 中调用 `context.host.http.request` 发起请求。 |

## 4. 测试、排错和发布

在仓库根目录执行以下两条命令，可在本地验证示例插件：学习统计用例覆盖正常输入与错误输入，课表示例则通过模拟数据检查登录提示和课程展示。编写自定义插件时，可参考同目录下的 `test.mjs` 补充测试，随后在 Android 客户端核对实际入口与授权情况。

```powershell
node src/samples/plugins/study-time/test.mjs
node src/samples/plugins/school-timetable/test.mjs
```

| 遇到的问题 | 检查方法 |
| --- | --- |
| 打包时提示文件数量不对 | 暂存目录内仅保留 `manifest.json`、`main.js`、`LICENSE.txt` 这三个普通文件，将 README、测试及生成的安装包移至目录外，并确保输出路径使用尚未存在的文件名。 |
| 打包成功，导入时试运行失败 | 导入阶段宿主会实际执行脚本，需检查 `globalThis.luotopiaPlugin`、两个必填方法，以及各入口首次渲染返回的节点与状态；网络请求、写入存储和页面跳转应放在用户动作中触发。 |
| 已安装却找不到入口 | 前往插件管理确认插件已启用且指定入口处于可见状态；若底部导航栏空间不足，可横向滑动查看。 |
| 安装新版本时被拒绝 | 保持插件 ID 和已有配置字段定义不变，将版本号从 `1.0.0` 升至 `1.0.1` 后，再次点击「导入外部插件」选择新文件。App 识别到相同 ID 后会显示「更新插件与授权」。 |

发布分发时，向用户提供经过设备验证的 `.luoplugin` 即可。如需让用户通过 App 的插件市场按 GitHub 仓库查找该插件，可将文件作为附件上传至对应仓库的正式 Release。具体设备验证步骤见 [宿主实现与既有验收记录](IMPLEMENTATION.md)。

若需逐项核对类型定义，可查阅 [SDK 类型声明](../../src/plugin/luotopia-plugin-sdk/index.d.ts)、[接口手册](API-REFERENCE.md) 或 [完整 SPI v1 规范](SPI-v1.md)。
