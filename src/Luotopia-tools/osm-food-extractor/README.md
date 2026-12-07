# 武大周边餐饮数据管线

为“今天吃什么”外部插件生成真实商家数据集。当前快照为 505 家（2026-12-08），其中 168 家带百度实拍缩略图：

- **OpenStreetMap 湖北 PBF**：真实点位与基础标签，ODbL-1.0。
- **百度地图移动端公开检索页**：评分、价格、营业时间、电话与 120px 实拍缩略图；仅作为课程演示的数据参考。

管线不会绕过登录、验证码或人机验证；百度返回验证页时抓取器会停止并保留已取得的数据。

## 步骤

1. 安装依赖（Python 3.12+）：

   ```bash
   python -m pip install -r requirements.txt
   ```

2. 下载 OSM 湖北省 PBF（约 57 MB，不进入版本库）：

   ```bash
   curl -L -o hubei-latest.osm.pbf \
     https://download.openstreetmap.fr/extracts/asia/china/hubei-latest.osm.pbf
   ```

3. 提取武大周边餐饮 POI：

   ```bash
   python -I extract.py hubei-latest.osm.pbf \
     ../../samples/plugins/meal-picker/merchants-osm.json
   ```

4. 抓取百度地图真实商家（带节流；触发验证即停止）：

   ```bash
   python -I crawl_baidu.py \
     --output ../../samples/plugins/meal-picker/merchants-baidu.json
   ```

5. 合并、去重并生成插件数据集：

   ```bash
   python -I merge.py \
     --osm ../../samples/plugins/meal-picker/merchants-osm.json \
     --baidu ../../samples/plugins/meal-picker/merchants-baidu.json \
     --output ../../samples/plugins/meal-picker/merchants.json
   ```

6. 注入插件并打包：

   ```bash
   cd ../../samples/plugins/meal-picker
   python -I build.py
   node test.mjs
   ```

   打包 `.luoplugin` 的步骤见 `src/plugin/luotopia-plugin-sdk/README.md`。

## 规则

- 数据范围：以武大校园中心 `30.542, 114.357` 为圆心、半径 3 km。
- 坐标统一存 WGS-84；`geo.py` 负责百度分带 BD-09 墨卡托 → BD-09 → GCJ-02 → WGS-84 的转换。
- 分区按名称关键词优先，其次按校园中心距离：文理学部、工学部、信息学部、医学部、周边。
- 分类映射为中餐、快餐、面食、小吃、饮品、甜品、火锅、烧烤、酒吧、其他。
- 合并时按归一化名称 + 120 m 距离匹配；最终按名称 + 100 m 再次去重；图片字段随百度记录保留并在匹配时补齐。
- 缺失评分/价格不伪造，插件显示“暂无评分 / 价格未收录”。

## 文件

| 文件 | 用途 |
| --- | --- |
| `extract.py` | OSM PBF → 餐饮 POI JSON（pyosmium） |
| `crawl_baidu.py` | 百度移动检索 → 商家 JSON（requests） |
| `baidu_map.py` | 百度页面解析、字段提取与坐标转换 |
| `geo.py` | WGS-84 / GCJ-02 / BD-09 / BD-09 墨卡托转换 |
| `merge.py` | 两源合并、分区、分类、去重 |

## 许可与声明

- OSM 数据版权所有 © OpenStreetMap contributors，按 ODbL-1.0 使用。
- 百度地图记录与图片仅用于课程演示，公开分发前请确认并遵守数据提供方条款；正式产品应接入获得授权的数据源。
