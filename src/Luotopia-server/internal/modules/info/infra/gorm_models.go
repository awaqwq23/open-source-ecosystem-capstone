package infra

import (
	"encoding/json"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type sourceModel struct {
	ID                   string     `gorm:"primaryKey;column:id"`
	Origin               string     `gorm:"column:origin"`
	Visibility           string     `gorm:"column:visibility"`
	OwnerUserID          *string    `gorm:"column:owner_user_id"`
	Platform             string     `gorm:"column:platform"`
	Strategy             string     `gorm:"column:strategy"`
	ExternalID           string     `gorm:"column:external_id"`
	Name                 string     `gorm:"column:name"`
	Description          string     `gorm:"column:description"`
	Author               string     `gorm:"column:author"`
	License              string     `gorm:"column:license"`
	WebsiteURL           string     `gorm:"column:website_url"`
	Icon                 string     `gorm:"column:icon"`
	Tags                 []byte     `gorm:"column:tags;type:jsonb"`
	Definition           []byte     `gorm:"column:definition;type:jsonb"`
	DefinitionHash       string     `gorm:"column:definition_hash"`
	Enabled              bool       `gorm:"column:enabled"`
	FetchIntervalSeconds int        `gorm:"column:fetch_interval_seconds"`
	NextFetchAt          time.Time  `gorm:"column:next_fetch_at"`
	Cursor               string     `gorm:"column:cursor"`
	LastFetchedAt        *time.Time `gorm:"column:last_fetched_at"`
	LastSuccessAt        *time.Time `gorm:"column:last_success_at"`
	LastItemPublishedAt  *time.Time `gorm:"column:last_item_published_at"`
	LastError            string     `gorm:"column:last_error"`
	ConsecutiveFailures  int        `gorm:"column:consecutive_failures"`
	CreatedAt            time.Time  `gorm:"column:created_at"`
	UpdatedAt            time.Time  `gorm:"column:updated_at"`
}

func (sourceModel) TableName() string { return "info_sources" }

type articleModel struct {
	ID            int64     `gorm:"primaryKey;column:id"`
	SourceID      string    `gorm:"column:source_id"`
	GUID          string    `gorm:"column:guid"`
	Title         string    `gorm:"column:title"`
	Link          string    `gorm:"column:link"`
	Author        string    `gorm:"column:author"`
	Summary       string    `gorm:"column:summary"`
	ContentHTML   string    `gorm:"column:content_html"`
	ContentText   string    `gorm:"column:content_text"`
	CoverURL      string    `gorm:"column:cover_url"`
	Images        []byte    `gorm:"column:images;type:jsonb"`
	Categories    []byte    `gorm:"column:categories;type:jsonb"`
	PublishedAt   time.Time `gorm:"column:published_at"`
	FetchedAt     time.Time `gorm:"column:fetched_at"`
	PlatformExtra []byte    `gorm:"column:platform_extra;type:jsonb"`
}

func (articleModel) TableName() string { return "info_articles" }

type fetchRunModel struct {
	ID           int64      `gorm:"primaryKey;column:id"`
	SourceID     string     `gorm:"column:source_id"`
	Trigger      string     `gorm:"column:trigger"`
	Status       string     `gorm:"column:status"`
	ItemsFetched int        `gorm:"column:items_fetched"`
	ItemsNew     int        `gorm:"column:items_new"`
	Error        string     `gorm:"column:error"`
	StartedAt    time.Time  `gorm:"column:started_at"`
	FinishedAt   *time.Time `gorm:"column:finished_at"`
}

func (fetchRunModel) TableName() string { return "info_fetch_runs" }

func sourceToModel(source domain.Source) sourceModel {
	tags, _ := json.Marshal(source.Tags)
	definition := []byte(source.Definition)
	if len(definition) == 0 {
		definition = []byte("{}")
	}
	return sourceModel{
		ID:                   source.ID,
		Origin:               string(source.Origin),
		Visibility:           string(source.Visibility),
		Platform:             string(source.Platform),
		Strategy:             string(source.Strategy),
		ExternalID:           source.ExternalID,
		Name:                 source.Name,
		Description:          source.Description,
		Author:               source.Author,
		License:              source.License,
		WebsiteURL:           source.WebsiteURL,
		Icon:                 source.Icon,
		Tags:                 tags,
		Definition:           definition,
		DefinitionHash:       source.DefinitionHash,
		Enabled:              source.Enabled,
		FetchIntervalSeconds: source.FetchIntervalSeconds,
		NextFetchAt:          source.NextFetchAt,
		Cursor:               source.Cursor,
		LastFetchedAt:        source.LastFetchedAt,
		LastSuccessAt:        source.LastSuccessAt,
		LastItemPublishedAt:  source.LastItemPublishedAt,
		LastError:            source.LastError,
		ConsecutiveFailures:  source.ConsecutiveFailures,
		CreatedAt:            source.CreatedAt,
		UpdatedAt:            source.UpdatedAt,
	}
}

func (m sourceModel) toDomain() domain.Source {
	definition := append([]byte(nil), m.Definition...)
	if len(definition) == 0 {
		definition = []byte("{}")
	}
	return domain.Source{
		ID:                   m.ID,
		Origin:               domain.Origin(m.Origin),
		Visibility:           domain.Visibility(m.Visibility),
		Platform:             domain.Platform(m.Platform),
		Strategy:             domain.Strategy(m.Strategy),
		ExternalID:           m.ExternalID,
		Name:                 m.Name,
		Description:          m.Description,
		Author:               m.Author,
		License:              m.License,
		WebsiteURL:           m.WebsiteURL,
		Icon:                 m.Icon,
		Tags:                 decodeStrings(m.Tags),
		Definition:           definition,
		DefinitionHash:       m.DefinitionHash,
		Enabled:              m.Enabled,
		FetchIntervalSeconds: m.FetchIntervalSeconds,
		NextFetchAt:          m.NextFetchAt,
		Cursor:               m.Cursor,
		LastFetchedAt:        m.LastFetchedAt,
		LastSuccessAt:        m.LastSuccessAt,
		LastItemPublishedAt:  m.LastItemPublishedAt,
		LastError:            m.LastError,
		ConsecutiveFailures:  m.ConsecutiveFailures,
		CreatedAt:            m.CreatedAt,
		UpdatedAt:            m.UpdatedAt,
	}
}

func articleToModel(sourceID string, item domain.Item, fetchedAt time.Time) (articleModel, error) {
	images, err := json.Marshal(item.Images)
	if err != nil {
		return articleModel{}, err
	}
	categories, err := json.Marshal(item.Categories)
	if err != nil {
		return articleModel{}, err
	}
	extra := item.Extra
	if extra == nil {
		extra = map[string]any{}
	}
	platformExtra, err := json.Marshal(extra)
	if err != nil {
		return articleModel{}, err
	}
	return articleModel{
		SourceID:      sourceID,
		GUID:          item.GUID,
		Title:         item.Title,
		Link:          item.Link,
		Author:        item.Author,
		Summary:       item.Summary,
		ContentHTML:   item.ContentHTML,
		ContentText:   item.ContentText,
		CoverURL:      item.CoverURL,
		Images:        images,
		Categories:    categories,
		PublishedAt:   item.PublishedAt,
		FetchedAt:     fetchedAt,
		PlatformExtra: platformExtra,
	}, nil
}

func (m articleModel) toSummary(sourceName string) domain.ArticleSummary {
	return domain.ArticleSummary{
		ID:          m.ID,
		SourceID:    m.SourceID,
		SourceName:  sourceName,
		Title:       m.Title,
		Link:        m.Link,
		Author:      m.Author,
		Summary:     m.Summary,
		CoverURL:    m.CoverURL,
		PublishedAt: m.PublishedAt,
	}
}

func (m articleModel) toDomain(sourceName string) domain.Article {
	return domain.Article{
		ArticleSummary: m.toSummary(sourceName),
		GUID:           m.GUID,
		ContentHTML:    m.ContentHTML,
		ContentText:    m.ContentText,
		Images:         decodeStrings(m.Images),
		Categories:     decodeStrings(m.Categories),
		PlatformExtra:  decodeMap(m.PlatformExtra),
	}
}

func decodeStrings(raw []byte) []string {
	if len(raw) == 0 {
		return []string{}
	}
	var values []string
	if err := json.Unmarshal(raw, &values); err != nil || values == nil {
		return []string{}
	}
	return values
}

func decodeMap(raw []byte) map[string]any {
	if len(raw) == 0 {
		return map[string]any{}
	}
	var value map[string]any
	if err := json.Unmarshal(raw, &value); err != nil || value == nil {
		return map[string]any{}
	}
	return value
}
