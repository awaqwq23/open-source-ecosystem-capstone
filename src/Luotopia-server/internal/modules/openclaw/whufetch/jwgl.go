package whufetch

import (
	"context"
	"encoding/json"
	"io"
	"math/rand"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const (
	jwglBase            = "https://jwgl.whu.edu.cn"
	educationServiceURL = jwglBase + "/sso/jznewsixlogin"
	educationHomePath   = "/xtgl/index_initMenu.html?jsdm=xs&echarts=1"
	timetablePath       = "/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151"
	scoresPath          = "/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005"
)

func (c *Client) authorizeEducation(ctx context.Context, casCookie string) (*http.Client, error) {
	client, err := newHTTPClient()
	if err != nil {
		return nil, upstreamError("初始化 HTTP 客户端失败：" + err.Error())
	}
	if err := seedCasCookies(client, casCookie); err != nil {
		return nil, err
	}
	if err := authorizeService(ctx, client, educationServiceURL, checkEducationPage); err != nil {
		return nil, err
	}
	return client, nil
}

func (c *Client) postJWGL(ctx context.Context, client *http.Client, path string, form url.Values) (map[string]any, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, jwglBase+path, strings.NewReader(form.Encode()))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("User-Agent", browserUserAgent)
	req.Header.Set("Referer", jwglBase+educationHomePath)
	req.Header.Set("X-Requested-With", "XMLHttpRequest")
	resp, err := client.Do(req)
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 8*1024*1024))
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	text := strings.ReplaceAll(string(body), " ", "")
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		if looksLikeLoginBody(text) {
			return nil, LoginRequiredError()
		}
		return nil, upstreamError("教务接口请求失败（HTTP " + strconv.Itoa(resp.StatusCode) + "）。")
	}
	var decoded map[string]any
	if err := json.Unmarshal([]byte(text), &decoded); err != nil {
		if looksLikeLoginBody(text) {
			return nil, LoginRequiredError()
		}
		return nil, upstreamError("教务接口返回格式异常。")
	}
	return decoded, nil
}

// TimetableCourse 是课表行摘要（不展开到每次课）。
type TimetableCourse struct {
	Name          string `json:"name"`
	Teacher       string `json:"teacher"`
	Location      string `json:"location"`
	Weekday       string `json:"weekday"`
	Sections      string `json:"sections"`
	Weeks         string `json:"weeks"`
	StartTime     string `json:"start_time"`
	EndTime       string `json:"end_time"`
	CourseNo      string `json:"course_no"`
	TeachingClass string `json:"teaching_class"`
	Nature        string `json:"nature"`
}

type TimetableResult struct {
	Year     int              `json:"year"`
	Semester int              `json:"semester"`
	Courses  []TimetableCourse `json:"courses"`
}

// FetchTimetable 查询指定学年学期课表。
func (c *Client) FetchTimetable(ctx context.Context, userID string, year, semester int) (TimetableResult, error) {
	casCookie, _, err := c.source.SessionCookies(ctx, userID)
	if err != nil {
		return TimetableResult{}, err
	}
	client, err := c.authorizeEducation(ctx, casCookie)
	if err != nil {
		return TimetableResult{}, err
	}
	form := url.Values{
		"validate": {generateValidate()},
		"xnm":      {strconv.Itoa(year)},
		"xqm":      {strconv.Itoa(mapSemester(semester))},
		"xzlx":     {"ck"},
	}
	decoded, err := c.postJWGL(ctx, client, timetablePath, form)
	if err != nil {
		return TimetableResult{}, err
	}
	rawList, ok := decoded["kbList"].([]any)
	if !ok {
		return TimetableResult{}, upstreamError("教务接口返回格式异常：未找到 kbList。")
	}
	result := TimetableResult{Year: year, Semester: semester, Courses: make([]TimetableCourse, 0, len(rawList))}
	for _, raw := range rawList {
		item, ok := raw.(map[string]any)
		if !ok {
			continue
		}
		name := pickString(item, "kcmc")
		if name == "" {
			continue
		}
		result.Courses = append(result.Courses, TimetableCourse{
			Name:          name,
			Teacher:       pickString(item, "xm"),
			Location:      pickString(item, "cdmc"),
			Weekday:       pickString(item, "xqj", "xqjmc"),
			Sections:      pickString(item, "jcs", "jc", "jcsm"),
			Weeks:         pickString(item, "zcd", "zcmc", "zc"),
			StartTime:     pickString(item, "kssj", "sksj_kssj"),
			EndTime:       pickString(item, "jssj", "sksj_jssj"),
			CourseNo:      pickString(item, "kch", "kch_id"),
			TeachingClass: pickString(item, "jxbmc"),
			Nature:        pickString(item, "kcxz", "kcxzmc"),
		})
	}
	return result, nil
}

// ScoreItem 是一条成绩记录。
type ScoreItem struct {
	Year       int     `json:"year"`
	Semester   int     `json:"semester"`
	Name       string  `json:"name"`
	Instructor string  `json:"instructor"`
	CourseID   string  `json:"course_id"`
	CourseType string  `json:"course_type"`
	College    string  `json:"college"`
	Credit     float64 `json:"credit"`
	Score      int     `json:"score"`
	ScoreText  string  `json:"score_text"`
}

type ScoresResult struct {
	Items []ScoreItem `json:"items"`
}

// FetchScores 查询成绩列表；year/semester 为 0 表示全部。
func (c *Client) FetchScores(ctx context.Context, userID string, year, semester int) (ScoresResult, error) {
	casCookie, _, err := c.source.SessionCookies(ctx, userID)
	if err != nil {
		return ScoresResult{}, err
	}
	client, err := c.authorizeEducation(ctx, casCookie)
	if err != nil {
		return ScoresResult{}, err
	}
	form := url.Values{
		"validate":            {generateValidate()},
		"xnm":                 {emptyIfZero(year)},
		"xqm":                 {semesterQueryValue(semester)},
		"queryModel.showCount": {"150"},
	}
	decoded, err := c.postJWGL(ctx, client, scoresPath, form)
	if err != nil {
		return ScoresResult{}, err
	}
	rawItems, ok := decoded["items"].([]any)
	if !ok {
		return ScoresResult{}, upstreamError("教务接口返回格式异常：未找到成绩列表。")
	}
	result := ScoresResult{Items: make([]ScoreItem, 0, len(rawItems))}
	for _, raw := range rawItems {
		item, ok := raw.(map[string]any)
		if !ok {
			continue
		}
		name := pickString(item, "kcmc")
		parsedYear := atoiOr(pickString(item, "xnm"), 0)
		if name == "" || parsedYear <= 0 {
			continue
		}
		credit, _ := strconv.ParseFloat(strings.TrimSpace(pickString(item, "xf")), 64)
		scoreText := pickString(item, "bfzcj")
		result.Items = append(result.Items, ScoreItem{
			Year:       parsedYear,
			Semester:   unmapSemester(atoiOr(pickString(item, "xqm"), 3)),
			Name:       name,
			Instructor: pickString(item, "jsxm"),
			CourseID:   pickString(item, "jxbmc"),
			CourseType: pickString(item, "kcxzmc"),
			College:    pickString(item, "kkbmmc"),
			Credit:     credit,
			Score:      atoiOr(scoreText, -1),
			ScoreText:  scoreText,
		})
	}
	return result, nil
}

func mapSemester(semester int) int {
	switch semester {
	case 1:
		return 3
	case 2:
		return 12
	case 3:
		return 16
	default:
		return 3
	}
}

func unmapSemester(raw int) int {
	switch raw {
	case 3:
		return 1
	case 12:
		return 2
	case 16:
		return 3
	default:
		return 1
	}
}

func semesterQueryValue(semester int) string {
	if semester <= 0 {
		return ""
	}
	return strconv.Itoa(mapSemester(semester))
}

func emptyIfZero(value int) string {
	if value <= 0 {
		return ""
	}
	return strconv.Itoa(value)
}

func atoiOr(raw string, fallback int) int {
	value, err := strconv.Atoi(strings.TrimSpace(raw))
	if err != nil {
		return fallback
	}
	return value
}

func pickString(item map[string]any, keys ...string) string {
	for _, key := range keys {
		if value, ok := item[key]; ok && value != nil {
			text := strings.TrimSpace(toString(value))
			if text != "" {
				return text
			}
		}
	}
	return ""
}

func toString(value any) string {
	switch typed := value.(type) {
	case string:
		return typed
	case float64:
		if typed == float64(int64(typed)) {
			return strconv.FormatInt(int64(typed), 10)
		}
		return strconv.FormatFloat(typed, 'f', -1, 64)
	case json.Number:
		return typed.String()
	case bool:
		if typed {
			return "true"
		}
		return "false"
	default:
		return ""
	}
}

func generateValidate() string {
	const chars = "0123456789abcdefghijklmnopqrstuvwxyz"
	suffix := make([]byte, 7)
	for i := range suffix {
		suffix[i] = chars[rand.Intn(len(chars))]
	}
	return "sl" + string(suffix) + strconv.FormatInt(time.Now().UnixMilli(), 36)
}
