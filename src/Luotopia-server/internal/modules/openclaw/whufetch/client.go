// Package whufetch 由服务端使用托管会话直接访问武大校园系统（教务、智慧珞珈）。
// 所有上游请求都发生在服务端，Cookies 不进入工具结果。
package whufetch

import (
	"context"
	"errors"
	"strings"
	"time"
)

const httpTimeout = 25 * time.Second

// SessionSource 提供已解密的 WHU 会话（由 vault 实现）。
type SessionSource interface {
	SessionCookies(ctx context.Context, userID string) (casCookie string, educationCookie string, err error)
}

// Client 是校园上游访问客户端。
type Client struct {
	source SessionSource
}

func NewClient(source SessionSource) *Client {
	return &Client{source: source}
}

// Error 携带统一错误码，供工具层映射。
type Error struct {
	Code    string
	Message string
}

func (e *Error) Error() string { return e.Message }

const (
	CodeLoginRequired     = "login_required"
	CodeUpstreamUnavailable = "upstream_unavailable"
	CodeTimeout           = "timeout"
)

func LoginRequiredError() *Error {
	return &Error{Code: CodeLoginRequired, Message: "需要先在 Luotopia App 内登录武大并授权 OpenClaw。"}
}

func upstreamError(message string) *Error {
	return &Error{Code: CodeUpstreamUnavailable, Message: message}
}

func classifyRequestError(ctx context.Context, err error) error {
	if errors.Is(ctx.Err(), context.DeadlineExceeded) || errors.Is(err, context.DeadlineExceeded) {
		return &Error{Code: CodeTimeout, Message: "访问武大系统超时，请稍后重试。"}
	}
	return upstreamError("访问武大系统失败：" + err.Error())
}

const browserUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
	"(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

func looksLikeLoginBody(body string) bool {
	return strings.Contains(body, "authserver/login") ||
		strings.Contains(body, "统一身份认证") ||
		strings.Contains(body, "统一认证登录") ||
		strings.Contains(body, "用户登录") ||
		strings.Contains(body, "login-page")
}
