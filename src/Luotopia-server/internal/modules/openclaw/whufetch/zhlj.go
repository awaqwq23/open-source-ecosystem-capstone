package whufetch

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"strings"
)

const (
	zhljBase          = "https://zhlj.whu.edu.cn"
	zhljServiceURL    = zhljBase + "/casLogin"
	emptyRoomEntry    = zhljBase + "/pc/toEmptyRoom"
	emptyRoomTermAPI  = zhljBase + "/whdxEmptyRoom/getTerm"
	emptyRoomQueryAPI = zhljBase + "/whdxEmptyRoom/getEmptyRoom"
)

const smartCampusUserAgent = "Mozilla/5.0 (Linux; Android 14; wv) AppleWebKit/537.36 " +
	"(KHTML, like Gecko) Version/4.0 Chrome/144.0.7559.59 Mobile Safari/537.36 " +
	"Language/zh_CN com.chaoxing.mobile.wuhanuniversity/ChaoXingStudy_1000028_5.4_android_phone_640_233"

// EmptyRoomResult 返回学期信息与空闲教室列表（原始字段来自智慧珞珈）。
type EmptyRoomResult struct {
	Term  map[string]any   `json:"term"`
	Rooms []map[string]any `json:"rooms"`
}

func (c *Client) authorizeSmartCampus(ctx context.Context, casCookie string) (*http.Client, error) {
	client, err := newHTTPClient()
	if err != nil {
		return nil, upstreamError("初始化 HTTP 客户端失败：" + err.Error())
	}
	if err := seedCasCookies(client, casCookie); err != nil {
		return nil, err
	}
	if err := authorizeService(ctx, client, zhljServiceURL, checkSmartCampusPage); err != nil {
		return nil, err
	}
	return client, nil
}

func smartCampusHeaders(req *http.Request, accept string) {
	req.Header.Set("Accept", accept)
	req.Header.Set("Accept-Language", "zh_CN")
	req.Header.Set("Referer", emptyRoomEntry)
	req.Header.Set("User-Agent", smartCampusUserAgent)
	req.Header.Set("X-Requested-With", "com.chaoxing.mobile.wuhanuniversity")
}

func (c *Client) zhljGet(ctx context.Context, client *http.Client, rawURL string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return "", err
	}
	smartCampusHeaders(req, "application/json, text/plain, */*")
	resp, err := client.Do(req)
	if err != nil {
		return "", classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 2*1024*1024))
	if err != nil {
		return "", classifyRequestError(ctx, err)
	}
	text := string(body)
	if resp.StatusCode < 200 || resp.StatusCode >= 400 || strings.Contains(text, "未登录") || looksLikeLoginBody(text) {
		return "", LoginRequiredError()
	}
	return text, nil
}

// FetchEmptyRooms 查询指定周次/星期的空闲教室。
func (c *Client) FetchEmptyRooms(ctx context.Context, userID, campus string, week, weekday int, building string) (EmptyRoomResult, error) {
	casCookie, _, err := c.source.SessionCookies(ctx, userID)
	if err != nil {
		return EmptyRoomResult{}, err
	}
	client, err := c.authorizeSmartCampus(ctx, casCookie)
	if err != nil {
		return EmptyRoomResult{}, err
	}
	// 进入空闲教室页，确保会话上下文就绪（失败不阻断，与 App 行为一致）。
	_, _ = c.zhljGet(ctx, client, emptyRoomEntry)

	termText, err := c.zhljGet(ctx, client, emptyRoomTermAPI)
	if err != nil {
		return EmptyRoomResult{}, err
	}
	var termDecoded map[string]any
	if err := json.Unmarshal([]byte(termText), &termDecoded); err != nil {
		return EmptyRoomResult{}, upstreamError("智慧珞珈学期信息返回格式异常。")
	}
	termData, _ := termDecoded["data"].(map[string]any)
	if termData == nil {
		return EmptyRoomResult{}, upstreamError("智慧珞珈学期信息缺失。")
	}
	schoolYear := pickString(termData, "schoolYear", "xnmc")
	termCode := pickString(termData, "termCode", "xqm")

	payload := map[string]any{
		"campus":           campus,
		"schoolYear":       schoolYear,
		"term":             termCode,
		"week":             week,
		"weekDay":          weekday,
		"section":          nil,
		"teachingBuilding": building,
	}
	body, _ := json.Marshal(payload)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, emptyRoomQueryAPI, bytes.NewReader(body))
	if err != nil {
		return EmptyRoomResult{}, err
	}
	smartCampusHeaders(req, "application/json, text/plain, */*")
	req.Header.Set("Content-Type", "application/json; charset=utf-8")
	resp, err := client.Do(req)
	if err != nil {
		return EmptyRoomResult{}, classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	respBody, err := io.ReadAll(io.LimitReader(resp.Body, 4*1024*1024))
	if err != nil {
		return EmptyRoomResult{}, classifyRequestError(ctx, err)
	}
	text := string(respBody)
	if resp.StatusCode < 200 || resp.StatusCode >= 400 || strings.Contains(text, "未登录") || looksLikeLoginBody(text) {
		return EmptyRoomResult{}, LoginRequiredError()
	}
	var decoded map[string]any
	if err := json.Unmarshal([]byte(text), &decoded); err != nil {
		return EmptyRoomResult{}, upstreamError("空闲教室返回格式异常。")
	}
	rawRooms, ok := decoded["data"].([]any)
	if !ok {
		msg := pickString(decoded, "msg")
		if msg == "" {
			msg = "空闲教室请求被上游拒绝。"
		}
		return EmptyRoomResult{}, upstreamError(msg)
	}
	rooms := make([]map[string]any, 0, len(rawRooms))
	for _, raw := range rawRooms {
		if item, ok := raw.(map[string]any); ok {
			rooms = append(rooms, item)
		}
	}
	return EmptyRoomResult{Term: termData, Rooms: rooms}, nil
}


// FetchClassroomFilters 返回智慧珞珈空闲教室的学期信息与楼栋筛选数据。
func (c *Client) FetchClassroomFilters(ctx context.Context, userID string) (map[string]any, error) {
	casCookie, _, err := c.source.SessionCookies(ctx, userID)
	if err != nil {
		return nil, err
	}
	client, err := c.authorizeSmartCampus(ctx, casCookie)
	if err != nil {
		return nil, err
	}
	termText, err := c.zhljGet(ctx, client, emptyRoomTermAPI)
	if err != nil {
		return nil, err
	}
	var termDecoded map[string]any
	if err := json.Unmarshal([]byte(termText), &termDecoded); err != nil {
		return nil, upstreamError("智慧珞珈学期信息返回格式异常。")
	}
	floorText, err := c.zhljGet(ctx, client, zhljBase+"/whdxEmptyRoom/getFloor")
	if err != nil {
		return nil, err
	}
	var floorDecoded map[string]any
	if err := json.Unmarshal([]byte(floorText), &floorDecoded); err != nil {
		return nil, upstreamError("智慧珞珈楼栋信息返回格式异常。")
	}
	return map[string]any{
		"term":     termDecoded["data"],
		"campuses": floorDecoded["data"],
	}, nil
}
