package infra

import (
	"context"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type feedRow struct {
	ID            string
	Name          string
	Description   string
	Platform      string
	Strategy      string
	WebsiteURL    string
	Icon          string
	Tags          []byte
	ItemCount     int64
	LastUpdatedAt *time.Time
}

type articleRow struct {
	ID            int64
	SourceID      string
	SourceName    string
	GUID          string
	Title         string
	Link          string
	Author        string
	Summary       string
	ContentHTML   string
	ContentText   string
	CoverURL      string
	Images        []byte
	Categories    []byte
	PublishedAt   time.Time
	PlatformExtra []byte
}

func (r *GormRepository) ListFeeds(ctx context.Context) ([]domain.Feed, error) {
	var rows []feedRow
	err := r.db.WithContext(ctx).Raw(`
SELECT s.id, s.name, s.description, s.platform, s.strategy, s.website_url, s.icon, s.tags,
       COUNT(a.id) AS item_count, MAX(a.published_at) AS last_updated_at
FROM info_sources s
LEFT JOIN info_articles a ON a.source_id = s.id
WHERE s.enabled = TRUE AND s.visibility = 'public'
GROUP BY s.id
ORDER BY s.name ASC
`).Scan(&rows).Error
	if err != nil {
		return nil, err
	}
	feeds := make([]domain.Feed, 0, len(rows))
	for _, row := range rows {
		feeds = append(feeds, row.toDomain())
	}
	return feeds, nil
}

func (r *GormRepository) GetFeed(ctx context.Context, id string) (domain.Feed, error) {
	var row feedRow
	err := r.db.WithContext(ctx).Raw(`
SELECT s.id, s.name, s.description, s.platform, s.strategy, s.website_url, s.icon, s.tags,
       COUNT(a.id) AS item_count, MAX(a.published_at) AS last_updated_at
FROM info_sources s
LEFT JOIN info_articles a ON a.source_id = s.id
WHERE s.id = ? AND s.enabled = TRUE AND s.visibility = 'public'
GROUP BY s.id
`, id).Scan(&row).Error
	if err != nil {
		return domain.Feed{}, err
	}
	if row.ID == "" {
		return domain.Feed{}, domain.ErrNotFound
	}
	return row.toDomain(), nil
}

func (r *GormRepository) ListFeedArticles(ctx context.Context, sourceID string, query string, before time.Time, beforeID int64, limit int) ([]domain.ArticleSummary, error) {
	sql := `
SELECT a.id, a.source_id, s.name AS source_name, a.title, a.link, a.author, a.summary,
       a.cover_url, a.images, a.published_at
FROM info_articles a
JOIN info_sources s ON s.id = a.source_id
WHERE a.source_id = ? AND s.enabled = TRUE AND s.visibility = 'public'`
	args := []any{sourceID}
	if !before.IsZero() {
		sql += ` AND (a.published_at, a.id) < (?, ?)`
		args = append(args, before, beforeID)
	}
	if query != "" {
		sql += ` AND (a.title ILIKE ? OR a.summary ILIKE ?)`
		pattern := "%" + query + "%"
		args = append(args, pattern, pattern)
	}
	sql += ` ORDER BY a.published_at DESC, a.id DESC LIMIT ?`
	args = append(args, limit)

	var rows []articleRow
	if err := r.db.WithContext(ctx).Raw(sql, args...).Scan(&rows).Error; err != nil {
		return nil, err
	}
	items := make([]domain.ArticleSummary, 0, len(rows))
	for _, row := range rows {
		items = append(items, row.toSummary())
	}
	return items, nil
}

func (r *GormRepository) ListTimeline(ctx context.Context, platform domain.Platform, sourceIDs []string, query string, before time.Time, beforeID int64, limit int) ([]domain.ArticleSummary, error) {
	sql := `
SELECT a.id, a.source_id, s.name AS source_name, a.title, a.link, a.author, a.summary,
       a.cover_url, a.images, a.published_at
FROM info_articles a
JOIN info_sources s ON s.id = a.source_id
WHERE s.enabled = TRUE AND s.visibility = 'public'`
	args := []any{}
	if platform != "" {
		sql += ` AND s.platform = ?`
		args = append(args, string(platform))
	}
	if len(sourceIDs) > 0 {
		placeholders := strings.TrimSuffix(strings.Repeat("?,", len(sourceIDs)), ",")
		sql += ` AND a.source_id IN (` + placeholders + `)`
		for _, sourceID := range sourceIDs {
			args = append(args, sourceID)
		}
	}
	if !before.IsZero() {
		sql += ` AND (a.published_at, a.id) < (?, ?)`
		args = append(args, before, beforeID)
	}
	if query != "" {
		sql += ` AND (a.title ILIKE ? OR a.summary ILIKE ?)`
		pattern := "%" + query + "%"
		args = append(args, pattern, pattern)
	}
	sql += ` ORDER BY a.published_at DESC, a.id DESC LIMIT ?`
	args = append(args, limit)

	var rows []articleRow
	if err := r.db.WithContext(ctx).Raw(sql, args...).Scan(&rows).Error; err != nil {
		return nil, err
	}
	items := make([]domain.ArticleSummary, 0, len(rows))
	for _, row := range rows {
		items = append(items, row.toSummary())
	}
	return items, nil
}

func (r *GormRepository) GetArticle(ctx context.Context, id int64) (domain.Article, error) {
	var row articleRow
	err := r.db.WithContext(ctx).Raw(`
SELECT a.id, a.source_id, s.name AS source_name, a.guid, a.title, a.link, a.author, a.summary,
       a.content_html, a.content_text, a.cover_url, a.images, a.categories, a.published_at,
       a.platform_extra
FROM info_articles a
JOIN info_sources s ON s.id = a.source_id
WHERE a.id = ? AND s.enabled = TRUE AND s.visibility = 'public'
`, id).Scan(&row).Error
	if err != nil {
		return domain.Article{}, err
	}
	if row.ID == 0 {
		return domain.Article{}, domain.ErrNotFound
	}
	return row.toArticle(), nil
}

func (r *GormRepository) ListFeedArticleDetails(ctx context.Context, sourceID string, limit int) ([]domain.Article, error) {
	var rows []articleRow
	err := r.db.WithContext(ctx).Raw(`
SELECT a.id, a.source_id, s.name AS source_name, a.guid, a.title, a.link, a.author, a.summary,
       a.content_html, a.content_text, a.cover_url, a.images, a.categories, a.published_at,
       a.platform_extra
FROM info_articles a
JOIN info_sources s ON s.id = a.source_id
WHERE a.source_id = ? AND s.enabled = TRUE AND s.visibility = 'public'
ORDER BY a.published_at DESC, a.id DESC
LIMIT ?
`, sourceID, limit).Scan(&rows).Error
	if err != nil {
		return nil, err
	}
	articles := make([]domain.Article, 0, len(rows))
	for _, row := range rows {
		articles = append(articles, row.toArticle())
	}
	return articles, nil
}

func (r feedRow) toDomain() domain.Feed {
	return domain.Feed{
		ID:            r.ID,
		Name:          r.Name,
		Description:   r.Description,
		Platform:      domain.Platform(r.Platform),
		Strategy:      domain.Strategy(r.Strategy),
		WebsiteURL:    r.WebsiteURL,
		Icon:          r.Icon,
		Tags:          decodeStrings(r.Tags),
		ItemCount:     r.ItemCount,
		LastUpdatedAt: r.LastUpdatedAt,
	}
}

func (r articleRow) toSummary() domain.ArticleSummary {
	return domain.ArticleSummary{
		ID:          r.ID,
		SourceID:    r.SourceID,
		SourceName:  r.SourceName,
		Title:       r.Title,
		Link:        r.Link,
		Author:      r.Author,
		Summary:     r.Summary,
		CoverURL:    r.CoverURL,
		Images:      decodeStrings(r.Images),
		PublishedAt: r.PublishedAt,
	}
}

func (r articleRow) toArticle() domain.Article {
	return domain.Article{
		ArticleSummary: r.toSummary(),
		GUID:           r.GUID,
		ContentHTML:    r.ContentHTML,
		ContentText:    r.ContentText,
		Images:         decodeStrings(r.Images),
		Categories:     decodeStrings(r.Categories),
		PlatformExtra:  decodeMap(r.PlatformExtra),
	}
}
