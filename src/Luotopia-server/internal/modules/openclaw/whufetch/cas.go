package whufetch

import (
	"context"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"strings"
)

const casBase = "https://cas.whu.edu.cn"

func newHTTPClient() (*http.Client, error) {
	jar, err := cookiejar.New(nil)
	if err != nil {
		return nil, err
	}
	return &http.Client{Jar: jar, Timeout: httpTimeout}, nil
}

// seedCasCookies 把 App 上报的 CAS cookie 头写入 cookiejar（域名 cas.whu.edu.cn）。
func seedCasCookies(client *http.Client, casCookieHeader string) error {
	casURL, err := url.Parse(casBase + "/")
	if err != nil {
		return err
	}
	var cookies []*http.Cookie
	for _, part := range strings.Split(casCookieHeader, ";") {
		trimmed := strings.TrimSpace(part)
		idx := strings.Index(trimmed, "=")
		if trimmed == "" || idx <= 0 {
			continue
		}
		name := strings.TrimSpace(trimmed[:idx])
		value := strings.TrimSpace(trimmed[idx+1:])
		if name == "" || value == "" {
			continue
		}
		cookies = append(cookies, &http.Cookie{Name: name, Value: value, Path: "/"})
	}
	if len(cookies) == 0 {
		return LoginRequiredError()
	}
	client.Jar.SetCookies(casURL, cookies)
	return nil
}

// authorizeService 用 CASTGC 走 CAS 登录换取目标服务票据，重定向完成后校验成功页。
func authorizeService(ctx context.Context, client *http.Client, serviceURL string, check func(reqURL *url.URL, status int, body string) bool) error {
	loginURL := casBase + "/authserver/login?service=" + url.QueryEscape(serviceURL)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, loginURL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", browserUserAgent)
	resp, err := client.Do(req)
	if err != nil {
		return classifyRequestError(ctx, err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 2*1024*1024))
	if err != nil {
		return classifyRequestError(ctx, err)
	}
	if !check(resp.Request.URL, resp.StatusCode, string(body)) {
		return LoginRequiredError()
	}
	return nil
}

func checkEducationPage(reqURL *url.URL, status int, body string) bool {
	if status < 200 || status >= 400 {
		return false
	}
	if reqURL != nil && reqURL.Host == "jwgl.whu.edu.cn" && strings.HasPrefix(reqURL.Path, "/xtgl/") {
		return true
	}
	if looksLikeLoginBody(body) {
		return false
	}
	return strings.Contains(body, "教学管理信息服务平台") ||
		strings.Contains(body, "index_initMenu") ||
		strings.Contains(body, "xh_id=")
}

func checkSmartCampusPage(reqURL *url.URL, status int, body string) bool {
	if status < 200 || status >= 400 {
		return false
	}
	if reqURL == nil || reqURL.Host != "zhlj.whu.edu.cn" {
		return false
	}
	if strings.Contains(body, "未登录") || looksLikeLoginBody(body) {
		return false
	}
	return true
}
