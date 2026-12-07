package infra

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/mmcdole/gofeed"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type RSSFetcher struct {
	client *http.Client
}

func NewRSSFetcher() *RSSFetcher {
	return &RSSFetcher{client: newSafeHTTPClient(30 * time.Second)}
}

type rssValidators struct {
	ETag         string `json:"etag,omitempty"`
	LastModified string `json:"last_modified,omitempty"`
}

func (f *RSSFetcher) Fetch(ctx context.Context, source domain.Source, cursor string, since time.Time, limit int) (domain.FetchPage, error) {
	if err := validatePublicURL(source.ExternalID); err != nil {
		return domain.FetchPage{}, err
	}
	validators := rssValidators{}
	if strings.TrimSpace(cursor) != "" {
		if err := json.Unmarshal([]byte(cursor), &validators); err != nil {
			return domain.FetchPage{}, domain.ErrInvalidCursor
		}
	}

	request, err := http.NewRequestWithContext(ctx, http.MethodGet, source.ExternalID, nil)
	if err != nil {
		return domain.FetchPage{}, err
	}
	request.Header.Set("User-Agent", "Luotopia-Info/1.0")
	request.Header.Set("Accept", "application/rss+xml, application/atom+xml, application/xml, text/xml, */*")
	if validators.ETag != "" {
		request.Header.Set("If-None-Match", validators.ETag)
	}
	if validators.LastModified != "" {
		request.Header.Set("If-Modified-Since", validators.LastModified)
	}

	response, err := f.client.Do(request)
	if err != nil {
		return domain.FetchPage{}, err
	}
	defer response.Body.Close()

	nextValidators := rssValidators{
		ETag:         response.Header.Get("ETag"),
		LastModified: response.Header.Get("Last-Modified"),
	}
	nextCursor := cursor
	if nextValidators.ETag != "" || nextValidators.LastModified != "" {
		encoded, err := json.Marshal(nextValidators)
		if err == nil {
			nextCursor = string(encoded)
		}
	}
	if response.StatusCode == http.StatusNotModified {
		return domain.FetchPage{NextCursor: nextCursor}, nil
	}
	if response.StatusCode != http.StatusOK {
		body, _ := io.ReadAll(io.LimitReader(response.Body, 512))
		return domain.FetchPage{}, fmt.Errorf("RSS 返回 %d: %s", response.StatusCode, truncateText(string(body), 200))
	}

	body, err := io.ReadAll(io.LimitReader(response.Body, 10<<20))
	if err != nil {
		return domain.FetchPage{}, err
	}
	feed, err := gofeed.NewParser().ParseString(string(body))
	if err != nil {
		return domain.FetchPage{}, fmt.Errorf("解析 RSS 失败: %w", err)
	}

	base, _ := url.Parse(feed.Link)
	if base == nil || base.Host == "" {
		base, _ = url.Parse(source.ExternalID)
	}
	items := make([]domain.Item, 0, len(feed.Items))
	seen := make(map[string]struct{}, len(feed.Items))
	for _, entry := range feed.Items {
		if entry == nil {
			continue
		}
		title := strings.TrimSpace(entry.Title)
		if title == "" {
			continue
		}
		link := resolveHTTPURL(entry.Link, base)
		guid := strings.TrimSpace(entry.GUID)
		if guid == "" {
			guid = link
		}
		if guid == "" {
			sum := sha256.Sum256([]byte(title + "|" + entry.Published + "|" + entry.Updated))
			guid = fmt.Sprintf("rss:%x", sum)
		}
		if _, ok := seen[guid]; ok {
			continue
		}
		seen[guid] = struct{}{}

		publishedAt := time.Time{}
		if entry.PublishedParsed != nil {
			publishedAt = *entry.PublishedParsed
		} else if entry.UpdatedParsed != nil {
			publishedAt = *entry.UpdatedParsed
		}
		author := ""
		if entry.Author != nil {
			author = entry.Author.Name
		}
		if author == "" && len(entry.Authors) > 0 && entry.Authors[0] != nil {
			author = entry.Authors[0].Name
		}
		content := entry.Content
		if content == "" {
			content = entry.Description
		}
		images := make([]string, 0, 2)
		cover := ""
		if entry.Image != nil && entry.Image.URL != "" {
			cover = resolveHTTPURL(entry.Image.URL, base)
			if cover != "" {
				images = append(images, cover)
			}
		}
		for _, enclosure := range entry.Enclosures {
			if enclosure == nil || enclosure.URL == "" {
				continue
			}
			kind := strings.ToLower(enclosure.Type)
			if kind != "" && !strings.HasPrefix(kind, "image/") {
				continue
			}
			imageURL := resolveHTTPURL(enclosure.URL, base)
			if imageURL == "" {
				continue
			}
			images = append(images, imageURL)
			if cover == "" {
				cover = imageURL
			}
		}

		items = append(items, domain.Item{
			GUID:        guid,
			Title:       title,
			Link:        link,
			Author:      author,
			Summary:     entry.Description,
			ContentHTML: content,
			CoverURL:    cover,
			Images:      images,
			Categories:  entry.Categories,
			PublishedAt: publishedAt,
			Extra: map[string]any{
				"guid_raw": entry.GUID,
			},
		})
	}
	if !since.IsZero() {
		filtered := make([]domain.Item, 0, len(items))
		for _, item := range items {
			if item.PublishedAt.IsZero() || !item.PublishedAt.Before(since) {
				filtered = append(filtered, item)
			}
		}
		items = filtered
	}
	if limit > 0 && len(items) > limit {
		items = items[:limit]
	}
	return domain.FetchPage{Items: items, NextCursor: nextCursor}, nil
}

func resolveHTTPURL(raw string, base *url.URL) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	parsed, err := url.Parse(raw)
	if err != nil {
		return ""
	}
	if base != nil {
		parsed = base.ResolveReference(parsed)
	}
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return ""
	}
	return parsed.String()
}
