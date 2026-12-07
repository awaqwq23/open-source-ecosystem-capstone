package infra

import (
	"context"
	"database/sql"
	"encoding/base64"
	"fmt"
	"strconv"
	"strings"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type ArchiveStore struct {
	db *sql.DB
}

func NewArchiveStore(ctx context.Context, dsn string) (*ArchiveStore, error) {
	if strings.TrimSpace(dsn) == "" {
		return nil, nil
	}
	db, err := sql.Open("pgx", dsn)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(4)
	db.SetMaxIdleConns(2)
	db.SetConnMaxLifetime(30 * time.Minute)
	pingCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	if err := db.PingContext(pingCtx); err != nil {
		_ = db.Close()
		return nil, err
	}
	return &ArchiveStore{db: db}, nil
}

func (s *ArchiveStore) Close() error {
	if s == nil || s.db == nil {
		return nil
	}
	return s.db.Close()
}

type archiveCursor struct {
	PublishedAt time.Time
	Mid         int64
	Idx         int64
}

func encodeArchiveCursor(cursor archiveCursor) string {
	raw := fmt.Sprintf("%d|%d|%d", cursor.PublishedAt.UnixNano(), cursor.Mid, cursor.Idx)
	return base64.RawURLEncoding.EncodeToString([]byte(raw))
}

func decodeArchiveCursor(raw string) (archiveCursor, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return archiveCursor{}, nil
	}
	decoded, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil {
		return archiveCursor{}, fmt.Errorf("归档游标无效: %w", err)
	}
	parts := strings.Split(string(decoded), "|")
	if len(parts) != 3 {
		return archiveCursor{}, fmt.Errorf("归档游标无效")
	}
	nanos, err := strconv.ParseInt(parts[0], 10, 64)
	if err != nil {
		return archiveCursor{}, fmt.Errorf("归档游标无效: %w", err)
	}
	mid, err := strconv.ParseInt(parts[1], 10, 64)
	if err != nil {
		return archiveCursor{}, fmt.Errorf("归档游标无效: %w", err)
	}
	idx, err := strconv.ParseInt(parts[2], 10, 64)
	if err != nil {
		return archiveCursor{}, fmt.Errorf("归档游标无效: %w", err)
	}
	return archiveCursor{PublishedAt: time.Unix(0, nanos).UTC(), Mid: mid, Idx: idx}, nil
}

func (s *ArchiveStore) FetchWeChatArticles(ctx context.Context, biz string, since time.Time, cursor string, limit int) (domain.FetchPage, error) {
	if limit <= 0 {
		limit = 100
	}
	if limit > 500 {
		limit = 500
	}
	position, err := decodeArchiveCursor(cursor)
	if err != nil {
		return domain.FetchPage{}, err
	}

	var rows *sql.Rows
	if cursor == "" && !since.IsZero() {
		rows, err = s.db.QueryContext(ctx, `
SELECT biz, mid, idx,
       COALESCE(title, ''), COALESCE(url, ''), COALESCE(author, ''),
       published_at, COALESCE(summary, ''), COALESCE(content_html, ''),
       COALESCE(content_text, ''), COALESCE(cover_url, ''), read_count, like_count
FROM wechat_articles
WHERE biz = $1 AND published_at >= $2
ORDER BY published_at ASC, mid ASC, idx ASC
LIMIT $3
`, biz, since, limit+1)
	} else {
		rows, err = s.db.QueryContext(ctx, `
SELECT biz, mid, idx,
       COALESCE(title, ''), COALESCE(url, ''), COALESCE(author, ''),
       published_at, COALESCE(summary, ''), COALESCE(content_html, ''),
       COALESCE(content_text, ''), COALESCE(cover_url, ''), read_count, like_count
FROM wechat_articles
WHERE biz = $1 AND (published_at, mid, idx) > ($2, $3, $4)
ORDER BY published_at ASC, mid ASC, idx ASC
LIMIT $5
`, biz, position.PublishedAt, position.Mid, position.Idx, limit+1)
	}
	if err != nil {
		return domain.FetchPage{}, err
	}
	defer rows.Close()

	items := make([]domain.Item, 0, limit+1)
	for rows.Next() {
		var (
			rowBiz      string
			mid         int64
			idx         int64
			title       string
			link        string
			author      string
			publishedAt time.Time
			summary     string
			contentHTML string
			contentText string
			coverURL    string
			readCount   sql.NullInt64
			likeCount   sql.NullInt64
		)
		if err := rows.Scan(&rowBiz, &mid, &idx, &title, &link, &author, &publishedAt,
			&summary, &contentHTML, &contentText, &coverURL, &readCount, &likeCount); err != nil {
			return domain.FetchPage{}, err
		}
		extra := map[string]any{
			"mid": mid,
			"idx": idx,
			"biz": rowBiz,
		}
		if readCount.Valid {
			extra["read_count"] = readCount.Int64
		}
		if likeCount.Valid {
			extra["like_count"] = likeCount.Int64
		}
		items = append(items, domain.Item{
			GUID:        fmt.Sprintf("wechat:%s:%d:%d", rowBiz, mid, idx),
			Title:       title,
			Link:        link,
			Author:      author,
			Summary:     summary,
			ContentHTML: contentHTML,
			ContentText: contentText,
			CoverURL:    coverURL,
			PublishedAt: publishedAt,
			Extra:       extra,
		})
	}
	if err := rows.Err(); err != nil {
		return domain.FetchPage{}, err
	}

	hasMore := len(items) > limit
	if hasMore {
		items = items[:limit]
	}
	nextCursor := cursor
	if len(items) > 0 {
		last := items[len(items)-1]
		nextCursor = encodeArchiveCursor(archiveCursor{
			PublishedAt: last.PublishedAt,
			Mid:         int64FromExtra(last.Extra, "mid"),
			Idx:         int64FromExtra(last.Extra, "idx"),
		})
	}
	return domain.FetchPage{
		Items:      items,
		NextCursor: nextCursor,
		HasMore:    hasMore,
	}, nil
}

func int64FromExtra(extra map[string]any, key string) int64 {
	value, ok := extra[key]
	if !ok {
		return 0
	}
	switch typed := value.(type) {
	case int64:
		return typed
	case int:
		return int64(typed)
	case float64:
		return int64(typed)
	default:
		return 0
	}
}
