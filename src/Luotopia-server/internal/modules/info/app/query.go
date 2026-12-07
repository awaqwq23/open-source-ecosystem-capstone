package app

import (
	"context"
	"encoding/base64"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

const (
	DefaultPageSize = 20
	MaxPageSize     = 100
)

func EncodeCursor(publishedAt time.Time, id int64) string {
	raw := fmt.Sprintf("%d:%d", publishedAt.UnixNano(), id)
	return base64.RawURLEncoding.EncodeToString([]byte(raw))
}

func DecodeCursor(raw string) (time.Time, int64, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return time.Time{}, 0, nil
	}
	decoded, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil {
		return time.Time{}, 0, domain.ErrInvalidCursor
	}
	parts := strings.Split(string(decoded), ":")
	if len(parts) != 2 {
		return time.Time{}, 0, domain.ErrInvalidCursor
	}
	nanos, err := strconv.ParseInt(parts[0], 10, 64)
	if err != nil {
		return time.Time{}, 0, domain.ErrInvalidCursor
	}
	id, err := strconv.ParseInt(parts[1], 10, 64)
	if err != nil {
		return time.Time{}, 0, domain.ErrInvalidCursor
	}
	return time.Unix(0, nanos).UTC(), id, nil
}

func normalizePageSize(limit int) int {
	if limit <= 0 {
		return DefaultPageSize
	}
	if limit > MaxPageSize {
		return MaxPageSize
	}
	return limit
}

func (s *Service) ListFeeds(ctx context.Context) ([]domain.Feed, error) {
	return s.repo.ListFeeds(ctx)
}

func (s *Service) GetFeed(ctx context.Context, id string) (domain.Feed, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return domain.Feed{}, domain.ErrNotFound
	}
	return s.repo.GetFeed(ctx, id)
}

func (s *Service) ListFeedArticles(ctx context.Context, sourceID string, query string, cursor string, limit int) ([]domain.ArticleSummary, string, error) {
	sourceID = strings.TrimSpace(sourceID)
	if sourceID == "" {
		return nil, "", domain.ErrNotFound
	}
	if _, err := s.repo.GetFeed(ctx, sourceID); err != nil {
		return nil, "", err
	}
	before, beforeID, err := DecodeCursor(cursor)
	if err != nil {
		return nil, "", err
	}
	limit = normalizePageSize(limit)
	items, err := s.repo.ListFeedArticles(ctx, sourceID, strings.TrimSpace(query), before, beforeID, limit)
	if err != nil {
		return nil, "", err
	}
	return items, nextCursor(items, limit), nil
}

func (s *Service) ListTimeline(ctx context.Context, platform string, sources string, query string, cursor string, limit int) ([]domain.ArticleSummary, string, error) {
	before, beforeID, err := DecodeCursor(cursor)
	if err != nil {
		return nil, "", err
	}
	var platformFilter domain.Platform
	switch strings.TrimSpace(platform) {
	case "":
	case string(domain.PlatformWeChatMP):
		platformFilter = domain.PlatformWeChatMP
	case string(domain.PlatformRSS):
		platformFilter = domain.PlatformRSS
	case string(domain.PlatformWeibo):
		platformFilter = domain.PlatformWeibo
	case string(domain.PlatformXiaohongshu):
		platformFilter = domain.PlatformXiaohongshu
	case string(domain.PlatformWHUNews):
		platformFilter = domain.PlatformWHUNews
	default:
		return nil, "", domain.ErrInvalidSourceArgument
	}
	sourceIDs := parseSourceIDs(sources)
	limit = normalizePageSize(limit)
	items, err := s.repo.ListTimeline(ctx, platformFilter, sourceIDs, strings.TrimSpace(query), before, beforeID, limit)
	if err != nil {
		return nil, "", err
	}
	return items, nextCursor(items, limit), nil
}

func parseSourceIDs(raw string) []string {
	seen := make(map[string]struct{})
	ids := make([]string, 0, 8)
	for _, part := range strings.Split(raw, ",") {
		id := strings.TrimSpace(part)
		if id == "" {
			continue
		}
		if _, ok := seen[id]; ok {
			continue
		}
		seen[id] = struct{}{}
		ids = append(ids, id)
		if len(ids) >= 200 {
			break
		}
	}
	return ids
}

func (s *Service) GetArticle(ctx context.Context, id int64) (domain.Article, error) {
	if id <= 0 {
		return domain.Article{}, domain.ErrNotFound
	}
	return s.repo.GetArticle(ctx, id)
}

func (s *Service) ListFeedArticleDetails(ctx context.Context, sourceID string, limit int) ([]domain.Article, error) {
	sourceID = strings.TrimSpace(sourceID)
	if sourceID == "" {
		return nil, domain.ErrNotFound
	}
	if _, err := s.repo.GetFeed(ctx, sourceID); err != nil {
		return nil, err
	}
	return s.repo.ListFeedArticleDetails(ctx, sourceID, normalizePageSize(limit))
}

func nextCursor(items []domain.ArticleSummary, limit int) string {
	if len(items) == 0 || len(items) < limit {
		return ""
	}
	last := items[len(items)-1]
	return EncodeCursor(last.PublishedAt, last.ID)
}
