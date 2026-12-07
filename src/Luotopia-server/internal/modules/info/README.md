# info

信息源模块：同步社区源定义，按平台策略抓取或导入文章，统一成 RSS 型 Feed/Item 供客户端查询。

```text
inform-plugins/<platform>/*.json -> info_sources -> 抓取策略 -> info_articles -> /api/v1/info/*
```

## 客户端 API

- `GET /api/v1/info/feeds`：公开 Feed 列表。
- `GET /api/v1/info/feeds/{id}`：Feed 详情。
- `GET /api/v1/info/feeds/{id}/items?cursor=&limit=&q=`：文章列表，游标分页。
- `GET /api/v1/info/feeds/{id}/feed.xml`：RSS 2.0 输出。
- `GET /api/v1/info/items/{id}`：文章详情。
- `GET /api/v1/info/timeline?platform=&cursor=&limit=&q=`：跨源时间线。

## 抓取策略

- `rss`：gofeed 解析 RSS/Atom，支持 ETag / If-Modified-Since，抓取端带 SSRF 防护。
- `whu_news`：解析 `news.whu.edu.cn` 栏目列表与文章页，首次按 `WHU_SEED_PAGES` 回看几页，之后按最末文章时间增量。
- `wechat_mp` + `archive`：只读外部归档库，把历史文章导入 `info_articles`。
- `xiaohongshu`：通过 JustOneAPI 读取账号已发布笔记，首轮取两页并按发布时间截取最近 20 篇，之后按水位增量；无正文时只展示标题与图片。
- `weibo`：平台常量已预留，尚未注册策略。

所有策略都以 `info_sources.last_item_published_at` 为增量水位：首次导入有固定回看范围，
日常抓取只处理水位之后的内容，不会无限向前回溯。

## 微信归档库契约

归档库需要提供以下表或同名视图：

```sql
CREATE TABLE wechat_accounts (
  biz         TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  avatar_url  TEXT NOT NULL DEFAULT ''
);

CREATE TABLE wechat_articles (
  biz           TEXT NOT NULL,
  mid           BIGINT NOT NULL,
  idx           INT NOT NULL,
  title         TEXT NOT NULL,
  url           TEXT NOT NULL,
  author        TEXT NOT NULL DEFAULT '',
  published_at  TIMESTAMPTZ NOT NULL,
  summary       TEXT NOT NULL DEFAULT '',
  content_html  TEXT NOT NULL DEFAULT '',
  content_text  TEXT NOT NULL DEFAULT '',
  cover_url     TEXT NOT NULL DEFAULT '',
  read_count    BIGINT,
  like_count    BIGINT,
  PRIMARY KEY (biz, mid, idx)
);
```

导入只针对 `info_sources` 中已发布、`platform=wechat_mp` 的账号。首次导入只回看
`LUOTOPIA_INFO_INITIAL_SEED_DAYS` 天，之后按游标和 `last_item_published_at` 增量读取；
`guid` 为 `wechat:{biz}:{mid}:{idx}`。

## 配置

- `LUOTOPIA_INFO_COMMUNITY_REPO_OWNER` / `LUOTOPIA_INFO_COMMUNITY_REPO_NAME`：社区源仓库。
- `LUOTOPIA_INFO_COMMUNITY_BRANCH` / `LUOTOPIA_INFO_COMMUNITY_PATH`：分支与目录，默认 `main` / `inform-plugins`。
- `LUOTOPIA_INFO_COMMUNITY_TOKEN`：可选 GitHub Token。
- `LUOTOPIA_INFO_COMMUNITY_SYNC_INTERVAL`：同步间隔秒数，默认 `900`。
- `LUOTOPIA_INFO_ARCHIVE_DSN`：微信归档库 DSN，留空则 `archive` 策略不可用。
- `LUOTOPIA_INFO_FETCH_WORKERS` / `LUOTOPIA_INFO_FETCH_BATCH_SIZE`：抓取并发与单页批量。
- `LUOTOPIA_INFO_INITIAL_SEED_DAYS`：归档库首次导入回看天数，默认 `30`。
- `LUOTOPIA_INFO_WHU_SEED_PAGES`：武大新闻网首次导入页数，默认 `3`。
- `LUOTOPIA_INFO_XHS_JUSTONEAPI_TOKEN`：JustOneAPI Token，留空则 `xiaohongshu` 策略不可用。

## 调度

- 社区源同步任务按 `LUOTOPIA_INFO_COMMUNITY_SYNC_INTERVAL` 运行。
- 抓取任务每分钟领取 `next_fetch_at` 到期的源，使用 `FOR UPDATE SKIP LOCKED` 防并发重复。
- 单次导入最多 3 页；失败按源间隔指数退避，上限 6 小时。
- 成功后按本批最新文章时间推进 `last_item_published_at`，下一轮从该时间之后开始。
