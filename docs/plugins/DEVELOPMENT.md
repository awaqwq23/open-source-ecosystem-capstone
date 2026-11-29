# Luotopia 外部插件开发指南

Luotopia 的 Android 客户端可以直接导入 JavaScript 插件。你写一个脚本，声明它应该出现在哪里，App 负责画出界面并把用户操作交回脚本。开发插件需要文本编辑器和 Python 3.12 或更高版本。运行仓库的示例测试还需要 Node.js，体验安装则需要一台已安装 Luotopia 的 Android 手机或模拟器。

第一次开发可以先做下面的「自习计数」卡片。要查某个方法的参数、返回值或权限，直接翻 [SPI v1 接口手册](API-REFERENCE.md)。

## 先认识仓库

| 位置 | 开发插件时用来做什么 |
| --- | --- |
| [插件 SDK](../../src/plugin/luotopia-plugin-sdk/) | `index.d.ts` 给编辑器提供类型提示，`pack.py` 校验并生成安装包。 |
| [外部插件示例](../../src/samples/plugins/) | `study-time` 演示表单、按钮和三个入口，`school-timetable` 演示经过授权读取本地教务课表。 |
| [Flutter 客户端](../../src/Luotopia-app/) | Android 宿主在这里。其[插件模块](../../src/Luotopia-app/lib/features/plugins/)包含协议与数据类型（`domain`）、数据访问（`data`）、安装管理（`application`）、脚本运行（`runtime`）和界面（`presentation`）。 |
| [QuickJS 绑定](../../src/plugin/flutter_qjs_next/) | Android 客户端通过它运行插件脚本。写插件只需使用 SDK 公开的接口。 |
| [Go 服务端](../../src/Luotopia-server/) · [课表与校历数据](../../src/Luotopia-data/) · [项目工具](../../src/Luotopia-tools/) | 这些目录支撑 App 的其他功能。插件需要读取用户的教务课表时，调用宿主提供的 `context.host.schoolTimetable`。 |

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

在仓库外建一个名为 `study-counter` 的文件夹。里面放下面三个文件，使用 UTF-8 编码，清单请保存为无 BOM 的 UTF-8。

**`manifest.json`** 告诉 App，插件的名字是「自习计数」，用户从校园页的一张卡片进入 `main` 页面。示例使用独立 ID，正式发布时换成自己持续使用的 ID。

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

**`main.js`** 用 `render` 提供首屏，用 `onAction` 处理点击。两个函数都返回下一次要显示的完整页面。这里的按钮节点叫 `add`，点击它时收到的动作名是 `increment`。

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

**`LICENSE.txt`** 放所选许可证的完整正文。采用上面清单中的 MIT 时，可以参考[示例许可证](../../src/samples/plugins/study-time/LICENSE.txt)，为自己的原创插件填写相应的版权信息。

## 2. 打包并装进 Android

用 PowerShell 进入仓库根目录。下面假设插件文件夹和仓库文件夹并排放置，目录不同就改第一行。

```powershell
$pluginDir = (Resolve-Path ..\study-counter).Path
$package = Join-Path (Split-Path $pluginDir) 'study-counter-1.0.0.luoplugin'
python src/plugin/luotopia-plugin-sdk/pack.py $pluginDir $package
```

看到 `Created` 后，将生成的 `.luoplugin` 文件放到 Android 的「下载」目录。在 Luotopia 中打开 **设置 → 插件管理 → 导入外部插件**，选择该文件，核对名称、入口和申请权限，点 **确认**。回到 **校园 → 自习计数**，页面应先显示「已完成 0 次」。连点两次「记一次」，应变成「已完成 2 次」。

这个计数只属于当前打开的页面。若希望重新打开后还能继续计数，可声明 `storage.self`，在 `render` 时读取，在按钮的 `onAction` 中保存。函数签名和存储限额见[接口手册](API-REFERENCE.md)。

### 对照真实界面

下面两张图来自仓库已有的 Android 验收记录，演示的是功能更完整的[学习时长统计插件](../../src/samples/plugins/study-time/)。左图能看到它声明的三个入口和权限，右图是输入 `30,45` 后点击「计算」的结果。

| 导入时核对入口和权限 | 打开插件后验证输入和结果 |
| :---: | :---: |
| <img src="images/study-time-import.png" width="260" alt="学习时长统计的导入确认框，权限为无，列出导航栏、校园卡片和设置行三个入口"> | <img src="images/study-time-result.png" width="260" alt="学习时长统计页面输入 30,45，计算后显示合计 75 分钟，目标 120 分钟"> |

## 3. 给插件添加功能

| 想实现的功能 | 从哪里改 |
| --- | --- |
| 增加一个入口 | 在 `contributions` 中新增一个独立 ID。`navigation` 对应底部导航，`campusCard` 对应校园页卡片，`settingsRow` 对应设置页功能行。多个入口可以共用同一 `viewId`。 |
| 让用户填写内容 | 在 `view.nodes` 中添加 `input` 等表单节点。点击按钮时用 `request.actionId` 区分动作，用节点 ID 取值。例如学习统计读取 `request.input.minutes`。 |
| 保存用户偏好 | 在清单的 `config` 中声明字段，用户在插件管理中修改设置。脚本从 `context.config` 读取当前值。学习统计的每日目标就是 `targetMinutes`。 |
| 从列表进入详情 | 把详情页 ID 加入清单的 `views` 和当前入口的 `allowedViews`，在 `onAction` 中调用 `await context.host.openView(viewId)`。 |
| 读取武大教务课表 | 参考[我的教务课表示例](../../src/samples/plugins/school-timetable/)。声明 `schoolTimetable.read` 后，由用户点按钮触发读取。用户需要在当前武大登录会话里通过 App 的教务导入流程导入课表。 |
| 请求自己的服务 | 声明 `network.https`，把目标域名加入 `networkHosts`，在 `onAction` 中调用 `context.host.http.request`。 |

## 4. 测试、排错和发布

从仓库根目录运行这两条命令，可以看到现成插件如何在本地验证行为。学习统计覆盖了正常输入和错误输入，课表示例用模拟数据验证登录提示与课程显示。自己的插件可以参照同目录的 `test.mjs` 写测试，再用 Android 核对真实入口和授权。

```powershell
node src/samples/plugins/study-time/test.mjs
node src/samples/plugins/school-timetable/test.mjs
```

| 遇到的问题 | 检查方法 |
| --- | --- |
| 打包时提示文件数量不对 | 暂存目录只放 `manifest.json`、`main.js`、`LICENSE.txt` 三个普通文件。README、测试和生成的安装包都放在外面。输出路径应使用尚未存在的文件名。 |
| 打包成功，导入时试运行失败 | 宿主会实际执行脚本。检查 `globalThis.luotopiaPlugin`、两个必填方法，以及每个入口首次渲染的节点和状态。网络请求、写存储和跳转应放在用户动作中。 |
| 已安装却找不到入口 | 在插件管理中检查插件是否启用、指定入口是否可见。底部导航放不下时可横向滑动。 |
| 安装新版本时被拒绝 | 保留插件 ID 和已有配置字段的定义，把版本从 `1.0.0` 升到 `1.0.1`，再点「导入外部插件」选择新文件。App 识别到相同 ID 后会显示「更新插件与授权」。 |

分发时把经过设备验证的 `.luoplugin` 提供给用户即可。若希望用户从 App 的插件市场按 GitHub 仓库查找，可以把文件作为附件上传到该仓库的正式 Release。[宿主实现与既有验收记录](IMPLEMENTATION.md)列出了设备验证步骤。

需要逐项核对类型时，可查阅 [SDK 类型声明](../../src/plugin/luotopia-plugin-sdk/index.d.ts)、[接口手册](API-REFERENCE.md)或[完整 SPI v1 规范](SPI-v1.md)。
