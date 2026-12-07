# Material 学习资料模块

学习资料共享：把 openwhu/OpenWHU 的公开课程资料镜像到对象存储，向客户端提供分类、课程目录、元数据搜索与文件访问。

## 数据同步

- 来源：GitHub release（默认 `openwhu/OpenWHU` 的 `courses-latest` 资产）。
- 服务启动 30 秒后执行首次同步，之后按配置周期执行；按资产的 digest 与更新时间跳过未变化课程。
- 单门课程失败只记录日志，不影响其他课程；同步完成且无错误时清理上游已不存在的课程。
- 文件写入对象存储 `study-materials/<courseId>/<课程内相对路径>`，元数据写入 `study_materials_courses` 与 `study_materials_entries`。

## HTTP 接口（`/api/v1/study-materials`）

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/overview` | 分类与总量统计 |
| GET | `/courses?category=&q=&offset=&limit=` | 课程列表与分页 |
| GET | `/courses/:id` | 课程详情（含 README 摘要） |
| GET | `/courses/:id/entries?parent=` | 指定目录下的子目录与文件 |
| GET | `/courses/:id/entry?path=` | 单个文件或目录条目 |
| GET | `/courses/:id/content?path=` | 文件内容流（下载/预览） |
| GET | `/search?q=&category=&limit=` | 课程与文件名的元数据搜索 |
| GET | `/assets/pdfjs/viewer.html?course=&path=` | 内置 PDF.js 阅读器页面 |

## 配置

见 `configs/.env.example` 中的 `LUOTOPIA_STUDY_MATERIALS_*`。对象存储复用 `LUOTOPIA_STORAGE_*` 配置，未配置时模块不启用。
