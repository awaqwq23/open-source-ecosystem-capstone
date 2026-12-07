package infra

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

const (
	xiaohongshuAPIBase = "https://api.justoneapi.com"
	xiaohongshuNoteAPI = "/api/xiaohongshu/get-user-note-list/v4"
)

type XiaohongshuFetcher struct {
	client  *http.Client
	token   string
	baseURL string
}

func NewXiaohongshuFetcher(token string) *XiaohongshuFetcher {
	return &XiaohongshuFetcher{
		client:  newSafeHTTPClient(60 * time.Second),
		token:   strings.TrimSpace(token),
		baseURL: xiaohongshuAPIBase,
	}
}

func (f *XiaohongshuFetcher) Fetch(ctx context.Context, source domain.Source, cursor string, since time.Time, limit int) (domain.FetchPage, error) {
	if f.token == "" {
		return domain.FetchPage{}, domain.ErrXiaohongshuDisabled
	}
	if limit <= 0 || limit > 40 {
		limit = 20
	}

	items := make([]domain.Item, 0, limit)
	seen := make(map[string]struct{}, limit)
	initial := since.IsZero()
	maxPages := 4
	if initial {
		// 首轮取两页，按发布时间重排后截取最近 20 篇。
		maxPages = 2
	}
	lastCursor := ""
	for page := 0; page < maxPages; page++ {
		data, err := f.fetchPage(ctx, source.ExternalID, lastCursor)
		if err != nil {
			return domain.FetchPage{}, err
		}
		if data == nil || len(data.Notes) == 0 {
			break
		}
		stopped := false
		for _, note := range data.Notes {
			if note.ID == "" {
				continue
			}
			publishedAt := xhsNoteTime(note)
			if !since.IsZero() && !publishedAt.IsZero() && publishedAt.Before(since) {
				if note.Sticky {
					continue
				}
				stopped = true
				break
			}
			if _, exists := seen[note.ID]; exists {
				continue
			}
			seen[note.ID] = struct{}{}
			items = append(items, mapXiaohongshuNote(note))
			if !initial && len(items) >= limit {
				stopped = true
				break
			}
		}
		if stopped || !data.HasMore || data.Cursor == "" {
			break
		}
		lastCursor = data.Cursor
		if err := sleepContext(ctx, 500*time.Millisecond); err != nil {
			break
		}
	}
	if initial {
		sort.SliceStable(items, func(i, j int) bool {
			return items[i].PublishedAt.After(items[j].PublishedAt)
		})
		if len(items) > limit {
			items = items[:limit]
		}
	}
	return domain.FetchPage{Items: items}, nil
}

func (f *XiaohongshuFetcher) fetchPage(ctx context.Context, userID string, cursor string) (*xhsNoteListData, error) {
	endpoint, err := url.Parse(f.baseURL + xiaohongshuNoteAPI)
	if err != nil {
		return nil, err
	}
	query := endpoint.Query()
	query.Set("token", f.token)
	query.Set("userId", userID)
	if cursor != "" {
		query.Set("lastCursor", cursor)
	}
	endpoint.RawQuery = query.Encode()

	request, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint.String(), nil)
	if err != nil {
		return nil, err
	}
	request.Header.Set("Accept", "application/json")
	request.Header.Set("User-Agent", "Luotopia-InfoFetcher/1.0")

	response, err := f.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 4<<20))
	if err != nil {
		return nil, err
	}
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return nil, fmt.Errorf("小红书接口返回 HTTP %d", response.StatusCode)
	}

	var payload xhsNoteListResponse
	if err := json.Unmarshal(body, &payload); err != nil {
		return nil, fmt.Errorf("解析小红书响应失败: %w", err)
	}
	if payload.Code != 0 {
		return nil, fmt.Errorf("小红书接口 code=%d: %s", payload.Code, strings.TrimSpace(payload.Message))
	}
	if payload.Data == nil {
		return &xhsNoteListData{}, nil
	}
	return payload.Data, nil
}

func mapXiaohongshuNote(note xhsNote) domain.Item {
	title := strings.TrimSpace(note.DisplayTitle)
	if title == "" {
		title = strings.TrimSpace(note.Title)
	}
	if title == "" {
		title = "小红书笔记"
	}
	content := strings.TrimSpace(note.Desc)

	images := make([]string, 0, len(note.Images))
	for _, image := range note.Images {
		imageURL := strings.TrimSpace(image.URLSizeLarge)
		if imageURL == "" {
			imageURL = strings.TrimSpace(image.URL)
		}
		if strings.HasPrefix(imageURL, "http://") || strings.HasPrefix(imageURL, "https://") {
			images = append(images, imageURL)
		}
	}

	publishedAt := xhsNoteTime(note)
	link := "https://www.xiaohongshu.com/explore/" + note.ID
	extra := map[string]any{
		"type":        note.Type,
		"likes":       note.Likes,
		"comments":    note.CommentsCount,
		"collected":   note.CollectedCount,
		"shares":      note.ShareCount,
		"sticky":      note.Sticky,
		"time_desc":   note.TimeDesc,
		"ip_location": note.IPLocation,
	}
	return domain.Item{
		GUID:        "xhs:" + note.ID,
		Title:       title,
		Link:        link,
		ContentText: content,
		CoverURL:    firstImage(images),
		Images:      images,
		Categories:  []string{"小红书", note.Type},
		PublishedAt: publishedAt,
		Extra:       extra,
	}
}

func xhsNoteTime(note xhsNote) time.Time {
	if note.CreateTime <= 0 {
		return time.Time{}
	}
	return time.Unix(note.CreateTime, 0)
}

func firstImage(images []string) string {
	if len(images) == 0 {
		return ""
	}
	return images[0]
}

type xhsNoteListResponse struct {
	Code    int              `json:"code"`
	Message string           `json:"message"`
	Data    *xhsNoteListData `json:"data"`
}

type xhsNoteListData struct {
	Notes   []xhsNote `json:"notes"`
	Cursor  string    `json:"cursor"`
	HasMore bool      `json:"has_more"`
}

type xhsNote struct {
	ID             string     `json:"id"`
	DisplayTitle   string     `json:"display_title"`
	Title          string     `json:"title"`
	Desc           string     `json:"desc"`
	Type           string     `json:"type"`
	CreateTime     int64      `json:"create_time"`
	LastUpdateTime int64      `json:"last_update_time"`
	Likes          int64      `json:"likes"`
	CommentsCount  int64      `json:"comments_count"`
	CollectedCount int64      `json:"collected_count"`
	ShareCount     int64      `json:"share_count"`
	Sticky         bool       `json:"sticky"`
	IsGoodsNote    bool       `json:"is_goods_note"`
	TimeDesc       string     `json:"time_desc"`
	IPLocation     string     `json:"ip_location"`
	Images         []xhsImage `json:"images_list"`
}

type xhsImage struct {
	URL          string `json:"url"`
	URLSizeLarge string `json:"url_size_large"`
}
