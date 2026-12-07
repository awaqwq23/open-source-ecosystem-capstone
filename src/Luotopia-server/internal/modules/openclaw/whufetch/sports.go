package whufetch

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
)

const (
	sportsHost       = "https://gym.whu.edu.cn"
	sportsServiceURL = sportsHost + "/hsdsqhafive/"
	sportsJWTPath    = sportsHost + "/api/Login/Cookies_Wd"
	sportsUserAgent  = "Mozilla/5.0 (Linux; Android 14; wv) AppleWebKit/537.36 " +
		"(KHTML, like Gecko) Version/4.0 Chrome/144.0.7559.59 Mobile Safari/537.36"
)

var sportsHTTPClient = &http.Client{Timeout: httpTimeout}

type sportsSession struct {
	jwt     string
	referer string
}

// authenticateSports 用 CASTGC 走 CAS 换取 gym 的 CAS ticket，再用 ticket 兑换 JWT。
func (c *Client) authenticateSports(ctx context.Context, casCookie string) (*sportsSession, error) {
	client, err := newHTTPClient()
	if err != nil {
		return nil, upstreamError("初始化 HTTP 客户端失败：" + err.Error())
	}
	if err := seedCasCookies(client, casCookie); err != nil {
		return nil, err
	}
	var finalURL *url.URL
	err = authorizeService(ctx, client, sportsServiceURL, func(reqURL *url.URL, status int, _ string) bool {
		if status < 200 || status >= 400 || reqURL == nil {
			return false
		}
		if reqURL.Host != "gym.whu.edu.cn" || !strings.HasPrefix(reqURL.Path, "/hsdsqhafive") {
			return false
		}
		finalURL = reqURL
		return strings.TrimSpace(reqURL.Query().Get("ticket")) != ""
	})
	if err != nil {
		return nil, err
	}
	ticket := strings.TrimSpace(finalURL.Query().Get("ticket"))
	exchangeURL := sportsJWTPath + "?ticket=" + url.QueryEscape(ticket) + "&service=" + url.QueryEscape(sportsServiceURL)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, exchangeURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Authorization", "Bearer")
	req.Header.Set("Referer", finalURL.String())
	req.Header.Set("User-Agent", sportsUserAgent)
	resp, err := client.Do(req)
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 1024*1024))
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	payload, err := decodeSportsEnvelope(resp.StatusCode, body)
	if err != nil {
		return nil, err
	}
	data, _ := payload.(map[string]any)
	jwt := pickString(data, "jwttoken", "JwtToken")
	if jwt == "" {
		return nil, LoginRequiredError()
	}
	return &sportsSession{jwt: jwt, referer: finalURL.String()}, nil
}

// decodeSportsEnvelope 解析 {success,status,msg,response} 信封。
func decodeSportsEnvelope(statusCode int, body []byte) (any, error) {
	if statusCode < 200 || statusCode >= 300 {
		if looksLikeLoginBody(string(body)) {
			return nil, LoginRequiredError()
		}
		return nil, upstreamError("运动场馆接口请求失败（HTTP " + strconv.Itoa(statusCode) + "）。")
	}
	var envelope map[string]any
	if err := json.Unmarshal(body, &envelope); err != nil {
		if looksLikeLoginBody(string(body)) {
			return nil, LoginRequiredError()
		}
		return nil, upstreamError("运动场馆接口返回格式异常。")
	}
	success, _ := envelope["success"].(bool)
	status := atoiOr(toString(envelope["status"]), 0)
	if !success || status != 200 {
		msg := pickString(envelope, "msg")
		if strings.Contains(msg, "登录") || strings.Contains(msg, "认证") {
			return nil, LoginRequiredError()
		}
		if msg == "" {
			msg = "运动场馆请求被拒绝。"
		}
		return nil, upstreamError(msg)
	}
	return envelope["response"], nil
}

func (c *Client) sportsGet(ctx context.Context, session *sportsSession, path string, query url.Values) (any, error) {
	rawURL := sportsHost + path
	if len(query) > 0 {
		rawURL += "?" + query.Encode()
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Authorization", "Bearer "+session.jwt)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Referer", session.referer)
	req.Header.Set("User-Agent", sportsUserAgent)
	resp, err := sportsHTTPClient.Do(req)
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 4*1024*1024))
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	return decodeSportsEnvelope(resp.StatusCode, body)
}

func (c *Client) withSportsSession(ctx context.Context, userID string, fn func(session *sportsSession) (any, error)) (any, error) {
	casCookie, _, err := c.source.SessionCookies(ctx, userID)
	if err != nil {
		return nil, err
	}
	session, err := c.authenticateSports(ctx, casCookie)
	if err != nil {
		return nil, err
	}
	return fn(session)
}

// SportsProjects 返回可预约运动项目列表。
func (c *Client) SportsProjects(ctx context.Context, userID string) (any, error) {
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		return c.sportsGet(ctx, session, "/api/GSSportsType/GetList", url.Values{
			"Version": {"1"},
			"size":    {"30"},
		})
	})
}

// SportsVenues 按关键词检索场馆；venueID > 0 时返回场馆详情。
func (c *Client) SportsVenues(ctx context.Context, userID string, keyword string, venueID int) (any, error) {
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		if venueID > 0 {
			return c.sportsGet(ctx, session, "/api/GSStadiums/GetDetail", url.Values{
				"Version": {"1"},
				"Id":      {strconv.Itoa(venueID)},
			})
		}
		return c.sportsGet(ctx, session, "/api/GSStadiums/GetList2", url.Values{
			"Version": {"1"},
			"Title":   {keyword},
		})
	})
}

// SportsAvailability 查询某日可预约场地（areaID > 0 时查询具体场地区域）。
func (c *Client) SportsAvailability(ctx context.Context, userID string, sportsTypeID, venueID, areaID int, date string) (any, error) {
	if date == "" {
		return nil, &Error{Code: "invalid_argument", Message: "缺少 date（YYYY-MM-DD）。"}
	}
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		if areaID > 0 {
			return c.sportsGet(ctx, session, "/api/GSStadiums/GetAppointmentAreaList", url.Values{
				"Version":         {"2"},
				"StadiumsAreaId":  {strconv.Itoa(areaID)},
				"AppointmentDate": {date},
			})
		}
		if sportsTypeID <= 0 {
			return nil, &Error{Code: "invalid_argument", Message: "缺少 sports_type_id。"}
		}
		query := url.Values{
			"Version":         {"2"},
			"SportsTypeId":    {strconv.Itoa(sportsTypeID)},
			"AppointmentDate": {date},
		}
		if venueID > 0 {
			query.Set("StadiumsId", strconv.Itoa(venueID))
		}
		return c.sportsGet(ctx, session, "/api/GSStadiums/GetAppointmentList", query)
	})
}

// SportsOrders 查询订单列表；orderNo 非空时返回订单详情。
func (c *Client) SportsOrders(ctx context.Context, userID, orderNo, sportsTypeTitle, status string, page, pageSize int) (any, error) {
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		if orderNo != "" {
			return c.sportsGet(ctx, session, "/api/GSOrder/GetDetail", url.Values{
				"Version": {"1"},
				"OrderNo": {orderNo},
			})
		}
		if page <= 0 {
			page = 1
		}
		if pageSize <= 0 || pageSize > 50 {
			pageSize = 10
		}
		return c.sportsGet(ctx, session, "/api/GSOrder/GetList", url.Values{
			"Version":         {"1"},
			"SportsTypeTitle": {sportsTypeTitle},
			"Status":          {status},
			"Page":            {strconv.Itoa(page)},
			"PageSize":        {strconv.Itoa(pageSize)},
		})
	})
}

// SportsRules 返回预约规则文本。
func (c *Client) SportsRules(ctx context.Context, userID string) (any, error) {
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		payload, err := c.sportsGet(ctx, session, "/api/GSConfig/GetAppointmentRules", url.Values{"Version": {"1"}})
		if err != nil {
			return nil, err
		}
		if text, ok := payload.(string); ok {
			return text, nil
		}
		data, _ := payload.(map[string]any)
		if content := pickString(data, "Content", "Rules"); content != "" {
			return content, nil
		}
		return payload, nil
	})
}

// SportsBulletins 返回场馆公告。
func (c *Client) SportsBulletins(ctx context.Context, userID string, page, pageSize int) (any, error) {
	if page <= 0 {
		page = 1
	}
	if pageSize <= 0 || pageSize > 50 {
		pageSize = 10
	}
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		return c.sportsGet(ctx, session, "/api/GSBulletins/GetList", url.Values{
			"Version":  {"1"},
			"Page":     {strconv.Itoa(page)},
			"PageSize": {strconv.Itoa(pageSize)},
		})
	})
}

// SportsBlacklist 查询预约限制状态。
func (c *Client) SportsBlacklist(ctx context.Context, userID string) (any, error) {
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		return c.sportsGet(ctx, session, "/api/GSUser/CheckBackList", nil)
	})
}

func (c *Client) sportsSend(ctx context.Context, session *sportsSession, method, path string, body any) (any, error) {
	payload, err := json.Marshal(body)
	if err != nil {
		return nil, &Error{Code: "invalid_argument", Message: "请求体序列化失败。"}
	}
	req, err := http.NewRequestWithContext(ctx, method, sportsHost+path, bytes.NewReader(payload))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/json, text/plain, */*")
	req.Header.Set("Authorization", "Bearer "+session.jwt)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Referer", session.referer)
	req.Header.Set("User-Agent", sportsUserAgent)
	resp, err := sportsHTTPClient.Do(req)
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	respBody, err := io.ReadAll(io.LimitReader(resp.Body, 1024*1024))
	if err != nil {
		return nil, classifyRequestError(ctx, err)
	}
	return decodeSportsEnvelope(resp.StatusCode, respBody)
}

// SportsCancelOrder 取消订单（写操作）。
func (c *Client) SportsCancelOrder(ctx context.Context, userID, orderNo, remark string) (any, error) {
	if strings.TrimSpace(orderNo) == "" {
		return nil, &Error{Code: "invalid_argument", Message: "缺少 order_no。"}
	}
	if strings.TrimSpace(remark) == "" {
		remark = "操作取消"
	}
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		return c.sportsSend(ctx, session, http.MethodPost, "/api/GSOrder/CancelOrder", map[string]any{
			"version": 1, "orderNo": orderNo, "remark": remark,
		})
	})
}

// SportsApplyRefund 申请退款（写操作）。
func (c *Client) SportsApplyRefund(ctx context.Context, userID, orderNo, remark string) (any, error) {
	if strings.TrimSpace(orderNo) == "" {
		return nil, &Error{Code: "invalid_argument", Message: "缺少 order_no。"}
	}
	if strings.TrimSpace(remark) == "" {
		remark = "操作取消"
	}
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		return c.sportsSend(ctx, session, http.MethodPost, "/api/GSOrder/ApplyRefund", map[string]any{
			"version": 1, "orderNo": orderNo, "remark": remark,
		})
	})
}

// SportsDeleteOrder 删除订单记录（写操作）。
func (c *Client) SportsDeleteOrder(ctx context.Context, userID, orderNo string) (any, error) {
	if strings.TrimSpace(orderNo) == "" {
		return nil, &Error{Code: "invalid_argument", Message: "缺少 order_no。"}
	}
	return c.withSportsSession(ctx, userID, func(session *sportsSession) (any, error) {
		return c.sportsSend(ctx, session, http.MethodDelete, "/api/GSOrder/DeleteOrder", map[string]any{
			"version": 1, "orderNo": orderNo,
		})
	})
}
