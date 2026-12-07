package app

import (
	"context"
	"log/slog"
	"regexp"
	"strings"
	"time"

	"github.com/microcosm-cc/bluemonday"
	xhtml "golang.org/x/net/html"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type Repository interface {
	UpsertCommunitySources(ctx context.Context, sources []domain.Source, seenIDs []string, now time.Time) (int, error)
	ClaimDueSources(ctx context.Context, limit int, now time.Time) ([]domain.Source, error)
	FinishSourceFetch(ctx context.Context, sourceID string, cursor string, success bool, errMessage string, nextFetchAt time.Time, now time.Time, watermark *time.Time) error
	StartFetchRun(ctx context.Context, sourceID string, trigger string, startedAt time.Time) (int64, error)
	FinishFetchRun(ctx context.Context, runID int64, status string, fetched int, newCount int, errMessage string, finishedAt time.Time) error
	UpsertArticles(ctx context.Context, sourceID string, items []domain.Item, fetchedAt time.Time) (int, error)
	ListFeeds(ctx context.Context) ([]domain.Feed, error)
	GetFeed(ctx context.Context, id string) (domain.Feed, error)
	ListFeedArticles(ctx context.Context, sourceID string, query string, before time.Time, beforeID int64, limit int) ([]domain.ArticleSummary, error)
	ListTimeline(ctx context.Context, platform domain.Platform, query string, before time.Time, beforeID int64, limit int) ([]domain.ArticleSummary, error)
	GetArticle(ctx context.Context, id int64) (domain.Article, error)
	ListFeedArticleDetails(ctx context.Context, sourceID string, limit int) ([]domain.Article, error)
}

type CommunityFile struct {
	Path    string
	Data    []byte
	Invalid string
}

type CommunityClient interface {
	ListDefinitions(ctx context.Context) ([]CommunityFile, error)
}

type ArchiveReader interface {
	FetchWeChatArticles(ctx context.Context, biz string, since time.Time, cursor string, limit int) (domain.FetchPage, error)
}

type Fetcher interface {
	Fetch(ctx context.Context, source domain.Source, cursor string, since time.Time, limit int) (domain.FetchPage, error)
}

type ServiceConfig struct {
	Repository         Repository
	Community          CommunityClient
	Archive            ArchiveReader
	RSSFetcher         Fetcher
	WHUFetcher         Fetcher
	XiaohongshuFetcher Fetcher
	Logger             *slog.Logger
	FetchWorkers       int
	FetchBatchSize     int
	InitialSeedDays    int
	Now                func() time.Time
}

type Service struct {
	repo            Repository
	community       CommunityClient
	archive         ArchiveReader
	rssFetcher      Fetcher
	whuFetcher      Fetcher
	xhsFetcher      Fetcher
	log             *slog.Logger
	workers         int
	batchSize       int
	initialSeedDays int
	clock           func() time.Time
	sanitizer       *bluemonday.Policy
}

func NewService(cfg ServiceConfig) *Service {
	workers := cfg.FetchWorkers
	if workers <= 0 {
		workers = 2
	}
	batchSize := cfg.FetchBatchSize
	if batchSize <= 0 {
		batchSize = 100
	}
	initialSeedDays := cfg.InitialSeedDays
	if initialSeedDays <= 0 {
		initialSeedDays = 30
	}
	clock := cfg.Now
	if clock == nil {
		clock = time.Now
	}
	logger := cfg.Logger
	if logger == nil {
		logger = slog.Default()
	}
	return &Service{
		repo:            cfg.Repository,
		community:       cfg.Community,
		archive:         cfg.Archive,
		rssFetcher:      cfg.RSSFetcher,
		whuFetcher:      cfg.WHUFetcher,
		xhsFetcher:      cfg.XiaohongshuFetcher,
		log:             logger,
		workers:         workers,
		batchSize:       batchSize,
		initialSeedDays: initialSeedDays,
		clock:           clock,
		sanitizer:       bluemonday.UGCPolicy(),
	}
}

var (
	inlineWhitespacePattern = regexp.MustCompile(`[ \t\r\f\v]+`)
	blankLinePattern        = regexp.MustCompile(`\n\s*\n+`)
)

func (s *Service) prepareItems(items []domain.Item) []domain.Item {
	prepared := make([]domain.Item, 0, len(items))
	for _, item := range items {
		item.Title = strings.TrimSpace(item.Title)
		if item.Title == "" {
			continue
		}
		if item.GUID == "" {
			item.GUID = item.Link
		}
		if item.GUID == "" {
			continue
		}
		extractedImages := extractImageURLs(item.ContentHTML)
		item.ContentHTML = s.sanitizer.Sanitize(item.ContentHTML)
		if item.ContentText == "" {
			item.ContentText = htmlToText(item.ContentHTML)
		} else if item.ContentHTML == "" {
			item.ContentHTML = "<p>" + escapeHTML(item.ContentText) + "</p>"
		}
		item.Summary = strings.TrimSpace(item.Summary)
		if strings.Contains(item.Summary, "<") {
			item.Summary = htmlToText(item.Summary)
		}
		if item.Summary == "" {
			item.Summary = truncateRunes(item.ContentText, 140)
		} else {
			item.Summary = truncateRunes(item.Summary, 500)
		}
		if item.PublishedAt.IsZero() {
			item.PublishedAt = s.clock()
		}
		item.Images = dedupeStrings(append(item.Images, extractedImages...))
		item.Categories = dedupeStrings(item.Categories)
		if item.CoverURL == "" && len(item.Images) > 0 {
			item.CoverURL = item.Images[0]
		}
		prepared = append(prepared, item)
	}
	return prepared
}

func htmlToText(raw string) string {
	doc, err := xhtml.Parse(strings.NewReader(raw))
	if err != nil {
		return strings.TrimSpace(raw)
	}
	var builder strings.Builder
	var walk func(*xhtml.Node)
	walk = func(node *xhtml.Node) {
		if node.Type == xhtml.TextNode {
			builder.WriteString(node.Data)
			return
		}
		if node.Type == xhtml.ElementNode {
			switch node.Data {
			case "script", "style":
				return
			case "p", "div", "br", "li", "tr", "blockquote", "h1", "h2", "h3", "h4":
				builder.WriteByte('\n')
			}
		}
		for child := node.FirstChild; child != nil; child = child.NextSibling {
			walk(child)
		}
	}
	walk(doc)
	text := inlineWhitespacePattern.ReplaceAllString(builder.String(), " ")
	text = blankLinePattern.ReplaceAllString(text, "\n")
	return strings.TrimSpace(text)
}

func extractImageURLs(raw string) []string {
	if !strings.Contains(raw, "<img") {
		return nil
	}
	doc, err := xhtml.Parse(strings.NewReader(raw))
	if err != nil {
		return nil
	}
	urls := make([]string, 0, 4)
	var walk func(*xhtml.Node)
	walk = func(node *xhtml.Node) {
		if node.Type == xhtml.ElementNode && node.Data == "img" {
			source := ""
			for _, attribute := range node.Attr {
				switch attribute.Key {
				case "data-src":
					source = attribute.Val
				case "data-original":
					if source == "" {
						source = attribute.Val
					}
				case "src":
					if source == "" {
						source = attribute.Val
					}
				}
			}
			source = strings.TrimSpace(source)
			if strings.HasPrefix(source, "http://") || strings.HasPrefix(source, "https://") {
				urls = append(urls, source)
			}
		}
		for child := node.FirstChild; child != nil; child = child.NextSibling {
			walk(child)
		}
	}
	walk(doc)
	if len(urls) > 30 {
		urls = urls[:30]
	}
	return urls
}

func escapeHTML(value string) string {
	replacer := strings.NewReplacer(
		"&", "&amp;",
		"<", "&lt;",
		">", "&gt;",
		`"`, "&quot;",
		"'", "&#39;",
	)
	return replacer.Replace(value)
}

func truncateRunes(value string, limit int) string {
	if limit <= 0 {
		return ""
	}
	runes := []rune(strings.TrimSpace(value))
	if len(runes) <= limit {
		return string(runes)
	}
	return string(runes[:limit]) + "…"
}

func dedupeStrings(values []string) []string {
	if len(values) == 0 {
		return []string{}
	}
	seen := make(map[string]struct{}, len(values))
	result := make([]string, 0, len(values))
	for _, value := range values {
		value = strings.TrimSpace(value)
		if value == "" {
			continue
		}
		if _, ok := seen[value]; ok {
			continue
		}
		seen[value] = struct{}{}
		result = append(result, value)
	}
	return result
}
