package infra

import (
	"bytes"
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/PuerkitoBio/goquery"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

var (
	whuLocation          = time.FixedZone("CST", 8*3600)
	whuListDatePattern   = regexp.MustCompile(`^(\d{1,2})(\d{4})\.(\d{1,2})$`)
	backgroundURLPattern = regexp.MustCompile(`(?i)url\(([^)]+)\)`)
)

type WHUNewsFetcher struct {
	client    *http.Client
	seedPages int
}

func NewWHUNewsFetcher(seedPages int) *WHUNewsFetcher {
	if seedPages <= 0 {
		seedPages = 3
	}
	return &WHUNewsFetcher{
		client:    newSafeHTTPClient(30 * time.Second),
		seedPages: seedPages,
	}
}

func (f *WHUNewsFetcher) Fetch(ctx context.Context, source domain.Source, cursor string, since time.Time, limit int) (domain.FetchPage, error) {
	if err := validateWHUNewsPageURL(source.ExternalID); err != nil {
		return domain.FetchPage{}, err
	}
	maxPages := 10
	if since.IsZero() {
		maxPages = f.seedPages
	}
	pageURL := source.ExternalID
	items := make([]domain.Item, 0, 40)
	seen := make(map[string]struct{})
	for page := 0; page < maxPages; page++ {
		document, err := f.fetchDocument(ctx, pageURL)
		if err != nil {
			return domain.FetchPage{}, err
		}
		pageItems, err := parseWHUList(document, pageURL)
		if err != nil {
			return domain.FetchPage{}, err
		}
		stopped := false
		for _, item := range pageItems {
			if isWHUBeforeWatermark(item.PublishedAt, since) {
				stopped = true
				break
			}
			if _, exists := seen[item.GUID]; exists {
				continue
			}
			seen[item.GUID] = struct{}{}
			items = append(items, item)
			if limit > 0 && len(items) >= limit {
				stopped = true
				break
			}
		}
		if stopped || (limit > 0 && len(items) >= limit) {
			break
		}
		next := parseWHUNextPage(document, pageURL)
		if next == "" {
			break
		}
		pageURL = next
		if err := sleepContext(ctx, 400*time.Millisecond); err != nil {
			break
		}
	}

	for index := range items {
		if err := sleepContext(ctx, 300*time.Millisecond); err != nil {
			break
		}
		// 详情页失败时保留列表页的标题、摘要和链接，不影响入库。
		_ = f.enrichItem(ctx, &items[index])
	}
	return domain.FetchPage{Items: items}, nil
}

func parseWHUList(document *goquery.Document, pageURL string) ([]domain.Item, error) {
	base, err := url.Parse(pageURL)
	if err != nil {
		return nil, err
	}
	items := make([]domain.Item, 0, 20)
	document.Find("a.alin_r").Each(func(_ int, selection *goquery.Selection) {
		href, ok := selection.Attr("href")
		if !ok {
			return
		}
		link := resolveWHUURL(base, href)
		if link == "" || !isWHUNewsURL(link) {
			return
		}
		title := strings.TrimSpace(selection.AttrOr("title", ""))
		if title == "" {
			title = strings.TrimSpace(selection.Find("h4").Text())
		}
		if title == "" {
			return
		}
		cover := ""
		if src, ok := selection.Find("img").First().Attr("src"); ok {
			cover = resolveWHUURL(base, src)
		}
		if cover == "" {
			if style, ok := selection.Find(".img").First().Attr("style"); ok {
				cover = resolveWHUURL(base, backgroundURL(style))
			}
		}
		items = append(items, domain.Item{
			GUID:        link,
			Title:       title,
			Link:        link,
			Summary:     strings.TrimSpace(selection.Find("p.line2").Text()),
			CoverURL:    cover,
			PublishedAt: parseWHUListDate(selection.Find("time").Text()),
			Extra:       map[string]any{},
		})
	})
	return items, nil
}

func (f *WHUNewsFetcher) enrichItem(ctx context.Context, item *domain.Item) error {
	document, err := f.fetchDocument(ctx, item.Link)
	if err != nil {
		return err
	}
	meta := make(map[string]string)
	document.Find("meta").Each(func(_ int, selection *goquery.Selection) {
		name := strings.ToLower(strings.TrimSpace(selection.AttrOr("name", "")))
		if name == "" {
			return
		}
		meta[name] = strings.TrimSpace(selection.AttrOr("content", ""))
	})
	if title := meta["articletitle"]; title != "" {
		item.Title = title
	}
	if raw := meta["pubdate"]; raw != "" {
		if published, err := time.ParseInLocation("2006-01-02 15:04", raw, whuLocation); err == nil {
			item.PublishedAt = published
		}
	}
	if author := meta["author"]; author != "" {
		item.Author = author
	}
	if source := meta["contentsource"]; source != "" {
		item.Extra["source"] = source
		if item.Author == "" {
			item.Author = source
		}
	}
	if description := meta["description"]; description != "" && item.Summary == "" {
		item.Summary = description
	}
	content := document.Find("div.v_news_content").First()
	if content.Length() == 0 {
		content = document.Find(`div[id^="vsb_content_"]`).First()
	}
	if content.Length() == 0 {
		return nil
	}
	contentHTML, err := content.Html()
	if err != nil {
		return err
	}
	item.ContentHTML = f.resolveContentImages(contentHTML, item.Link)
	return nil
}

func (f *WHUNewsFetcher) resolveContentImages(contentHTML string, pageURL string) string {
	fragment, err := goquery.NewDocumentFromReader(strings.NewReader(contentHTML))
	if err != nil {
		return contentHTML
	}
	base, err := url.Parse(pageURL)
	if err != nil {
		return contentHTML
	}
	fragment.Find("img").Each(func(_ int, selection *goquery.Selection) {
		for _, attribute := range []string{"src", "data-src", "orisrc"} {
			if raw, ok := selection.Attr(attribute); ok {
				if resolved := resolveWHUURL(base, raw); resolved != "" {
					selection.SetAttr(attribute, resolved)
				}
			}
		}
		if src, _ := selection.Attr("src"); src == "" {
			if original, ok := selection.Attr("orisrc"); ok {
				selection.SetAttr("src", original)
			}
		}
	})
	body, err := fragment.Find("body").Html()
	if err != nil {
		return contentHTML
	}
	return body
}

func (f *WHUNewsFetcher) fetchDocument(ctx context.Context, rawURL string) (*goquery.Document, error) {
	if err := validateWHUNewsPageURL(rawURL); err != nil {
		return nil, err
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, err
	}
	request.Header.Set("User-Agent", "Luotopia-Info/1.0 (+https://luotopia.cn)")
	request.Header.Set("Accept", "text/html,application/xhtml+xml")
	response, err := f.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("武大新闻网返回 %d", response.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(response.Body, 5<<20))
	if err != nil {
		return nil, err
	}
	return goquery.NewDocumentFromReader(bytes.NewReader(body))
}

func parseWHUNextPage(document *goquery.Document, pageURL string) string {
	base, err := url.Parse(pageURL)
	if err != nil {
		return ""
	}
	next := ""
	document.Find("a").EachWithBreak(func(_ int, selection *goquery.Selection) bool {
		text := strings.TrimSpace(selection.Text())
		if text != "下页" && text != "下一页" {
			return true
		}
		href, ok := selection.Attr("href")
		if !ok {
			return true
		}
		next = resolveWHUURL(base, href)
		return false
	})
	if next != "" && !isWHUNewsURL(next) {
		return ""
	}
	return next
}

// 列表页只有日期，同一天的新文章必须继续进入详情页，由精确 PubDate 过滤。
func isWHUBeforeWatermark(value, watermark time.Time) bool {
	if value.IsZero() || watermark.IsZero() {
		return false
	}
	value = value.In(whuLocation)
	watermark = watermark.In(whuLocation)
	valueYear, valueMonth, valueDay := value.Date()
	watermarkYear, watermarkMonth, watermarkDay := watermark.Date()
	valueDate := time.Date(valueYear, valueMonth, valueDay, 0, 0, 0, 0, whuLocation)
	watermarkDate := time.Date(watermarkYear, watermarkMonth, watermarkDay, 0, 0, 0, 0, whuLocation)
	return valueDate.Before(watermarkDate)
}

func parseWHUListDate(raw string) time.Time {
	compact := strings.Join(strings.Fields(raw), "")
	matches := whuListDatePattern.FindStringSubmatch(compact)
	if len(matches) != 4 {
		return time.Time{}
	}
	day, errDay := strconv.Atoi(matches[1])
	year, errYear := strconv.Atoi(matches[2])
	month, errMonth := strconv.Atoi(matches[3])
	if errDay != nil || errYear != nil || errMonth != nil {
		return time.Time{}
	}
	return time.Date(year, time.Month(month), day, 0, 0, 0, 0, whuLocation)
}

func backgroundURL(style string) string {
	matches := backgroundURLPattern.FindStringSubmatch(style)
	if len(matches) != 2 {
		return ""
	}
	return strings.Trim(strings.TrimSpace(matches[1]), `"'`)
}

func resolveWHUURL(base *url.URL, raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	reference, err := url.Parse(raw)
	if err != nil {
		return ""
	}
	resolved := base.ResolveReference(reference)
	if resolved.Scheme != "http" && resolved.Scheme != "https" {
		return ""
	}
	return resolved.String()
}

func isWHUNewsURL(raw string) bool {
	parsed, err := url.Parse(raw)
	if err != nil {
		return false
	}
	return parsed.Scheme == "https" && strings.EqualFold(parsed.Hostname(), "news.whu.edu.cn")
}

func validateWHUNewsPageURL(raw string) error {
	if err := validatePublicURL(raw); err != nil {
		return err
	}
	if !isWHUNewsURL(raw) {
		return fmt.Errorf("只允许抓取 news.whu.edu.cn")
	}
	return nil
}

func sleepContext(ctx context.Context, duration time.Duration) error {
	timer := time.NewTimer(duration)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}
