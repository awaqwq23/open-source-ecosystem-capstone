package domain

import (
	"encoding/json"
	"errors"
	"time"
)

type Platform string

const (
	PlatformWeChatMP    Platform = "wechat_mp"
	PlatformWeibo       Platform = "weibo"
	PlatformXiaohongshu Platform = "xiaohongshu"
	PlatformRSS         Platform = "rss"
	PlatformWHUNews     Platform = "whu_news"
)

type Strategy string

const (
	StrategyArchive     Strategy = "archive"
	StrategyRSS         Strategy = "rss"
	StrategyWHUNews     Strategy = "whu_news"
	StrategyXiaohongshu Strategy = "xiaohongshu"
)

type Origin string

const (
	OriginCommunity Origin = "community"
)

type Visibility string

const (
	VisibilityPublic Visibility = "public"
)

var (
	ErrNotFound              = errors.New("info: not found")
	ErrCommunityDisabled     = errors.New("info: community source is disabled")
	ErrArchiveDisabled       = errors.New("info: wechat archive is not configured")
	ErrRSSDisabled           = errors.New("info: rss fetcher is not configured")
	ErrWHUNewsDisabled       = errors.New("info: whu news fetcher is not configured")
	ErrXiaohongshuDisabled   = errors.New("info: xiaohongshu fetcher is not configured")
	ErrUnsupportedStrategy   = errors.New("info: unsupported source strategy")
	ErrInvalidCursor         = errors.New("info: invalid cursor")
	ErrInvalidSourceArgument = errors.New("info: invalid source argument")
)

type Source struct {
	ID                   string
	Origin               Origin
	Visibility           Visibility
	Platform             Platform
	Strategy             Strategy
	ExternalID           string
	Name                 string
	Description          string
	Author               string
	License              string
	WebsiteURL           string
	Icon                 string
	Tags                 []string
	Definition           json.RawMessage
	DefinitionHash       string
	Enabled              bool
	FetchIntervalSeconds int
	NextFetchAt          time.Time
	Cursor               string
	LastFetchedAt        *time.Time
	LastSuccessAt        *time.Time
	LastItemPublishedAt  *time.Time
	LastError            string
	ConsecutiveFailures  int
	CreatedAt            time.Time
	UpdatedAt            time.Time
}

type Feed struct {
	ID            string     `json:"id"`
	Name          string     `json:"name"`
	Description   string     `json:"description"`
	Platform      Platform   `json:"platform"`
	Strategy      Strategy   `json:"strategy"`
	WebsiteURL    string     `json:"website_url,omitempty"`
	Icon          string     `json:"icon,omitempty"`
	Tags          []string   `json:"tags"`
	ItemCount     int64      `json:"item_count"`
	LastUpdatedAt *time.Time `json:"last_updated_at,omitempty"`
}

type ArticleSummary struct {
	ID          int64     `json:"id"`
	SourceID    string    `json:"source_id"`
	SourceName  string    `json:"source_name,omitempty"`
	Title       string    `json:"title"`
	Link        string    `json:"link"`
	Author      string    `json:"author"`
	Summary     string    `json:"summary"`
	CoverURL    string    `json:"cover_url,omitempty"`
	PublishedAt time.Time `json:"published_at"`
}

type Article struct {
	ArticleSummary
	GUID          string         `json:"guid"`
	ContentHTML   string         `json:"content_html"`
	ContentText   string         `json:"content_text"`
	Images        []string       `json:"images"`
	Categories    []string       `json:"categories"`
	PlatformExtra map[string]any `json:"platform_extra,omitempty"`
}

type Item struct {
	GUID        string
	Title       string
	Link        string
	Author      string
	Summary     string
	ContentHTML string
	ContentText string
	CoverURL    string
	Images      []string
	Categories  []string
	PublishedAt time.Time
	Extra       map[string]any
}

type FetchPage struct {
	Items      []Item
	NextCursor string
	HasMore    bool
}

type FetchRun struct {
	ID           int64
	SourceID     string
	Trigger      string
	Status       string
	ItemsFetched int
	ItemsNew     int
	Error        string
	StartedAt    time.Time
	FinishedAt   *time.Time
}
