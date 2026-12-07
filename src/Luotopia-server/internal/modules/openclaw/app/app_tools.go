package app

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/infra"
)

const (
	appToolCatalogLimit   = 64
	appToolSchemaMaxBytes = 16 * 1024
	appToolArgsMaxBytes   = 64 * 1024
	appToolResultMaxBytes = 256 * 1024
	appToolDefaultTimeout = 30 * time.Second
	appToolMaxTimeout     = 60 * time.Second
)

var (
	appToolNamePattern   = regexp.MustCompile(`^[a-z][a-z0-9_]{0,63}$`)
	appToolPluginPattern = regexp.MustCompile(`^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`)
)

// AppToolEvent 是服务端推送给 App 的 SSE 事件。
type AppToolEvent struct {
	Type      string
	RequestID string
	Tool      string
	Arguments map[string]any
	Deadline  time.Time
}

type appToolSubscriber struct {
	userID string
	events chan AppToolEvent
}

type appToolResult struct {
	isError bool
	content json.RawMessage
	message string
}

type appToolPending struct {
	userID string
	result chan appToolResult
}

// AppToolHub 维护 App 端的工具调用通道与等待中的请求。
type AppToolHub struct {
	mu          sync.Mutex
	subscribers map[*appToolSubscriber]struct{}
	pending     map[string]*appToolPending
}

func NewAppToolHub() *AppToolHub {
	return &AppToolHub{
		subscribers: map[*appToolSubscriber]struct{}{},
		pending:     map[string]*appToolPending{},
	}
}

func (h *AppToolHub) Subscribe(userID string) (<-chan AppToolEvent, func()) {
	subscriber := &appToolSubscriber{userID: userID, events: make(chan AppToolEvent, 8)}
	h.mu.Lock()
	h.subscribers[subscriber] = struct{}{}
	h.mu.Unlock()
	return subscriber.events, func() { h.unsubscribe(subscriber) }
}

func (h *AppToolHub) unsubscribe(subscriber *appToolSubscriber) {
	if subscriber == nil {
		return
	}
	h.mu.Lock()
	if _, ok := h.subscribers[subscriber]; !ok {
		h.mu.Unlock()
		return
	}
	delete(h.subscribers, subscriber)
	// 不关闭 events：Call 可能已复制该订阅者并在锁外发送，关闭会触发 send on closed channel。
	stillOnline := false
	for existing := range h.subscribers {
		if existing.userID == subscriber.userID {
			stillOnline = true
			break
		}
	}
	var orphaned []*appToolPending
	if !stillOnline {
		for requestID, pending := range h.pending {
			if pending.userID == subscriber.userID {
				delete(h.pending, requestID)
				orphaned = append(orphaned, pending)
			}
		}
	}
	h.mu.Unlock()
	for _, pending := range orphaned {
		pending.result <- appToolResult{isError: true, message: "小珞.bot 未连接到 App。"}
	}
}

func (h *AppToolHub) Call(ctx context.Context, userID, tool string, arguments map[string]any, timeout time.Duration, broadcast bool) (json.RawMessage, *ToolError) {
	requestID := infra.NewID("appcall")
	pending := &appToolPending{userID: userID, result: make(chan appToolResult, 1)}

	h.mu.Lock()
	subscribers := make([]*appToolSubscriber, 0, len(h.subscribers))
	for subscriber := range h.subscribers {
		if subscriber.userID == userID {
			subscribers = append(subscribers, subscriber)
		}
	}
	if len(subscribers) == 0 {
		h.mu.Unlock()
		return nil, &ToolError{Code: ErrCodeAppOffline, Message: "小珞.bot 未连接到 App，无法调用 App 内模块。请打开 App 后重试。"}
	}
	if !broadcast {
		// 写工具只投递给一个在线端，避免多设备重复执行副作用。
		subscribers = subscribers[:1]
	}
	h.pending[requestID] = pending
	h.mu.Unlock()

	event := AppToolEvent{
		Type:      "tool_call",
		RequestID: requestID,
		Tool:      tool,
		Arguments: arguments,
		Deadline:  time.Now().Add(timeout),
	}
	sent := 0
	for _, subscriber := range subscribers {
		select {
		case subscriber.events <- event:
			sent++
		default:
		}
	}
	if sent == 0 {
		h.dropPending(requestID)
		return nil, &ToolError{Code: ErrCodeAppOffline, Message: "App 端工具通道繁忙，请稍后重试。"}
	}

	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case result := <-pending.result:
		return h.finishResult(result)
	case <-timer.C:
		if h.dropPending(requestID) {
			h.broadcastCancel(userID, requestID)
			return nil, &ToolError{Code: ErrCodeAppTimeout, Message: "App 内模块响应超时。"}
		}
		result := <-pending.result
		return h.finishResult(result)
	case <-ctx.Done():
		if h.dropPending(requestID) {
			h.broadcastCancel(userID, requestID)
			return nil, &ToolError{Code: ErrCodeTimeout, Message: "App 内模块调用已取消。"}
		}
		result := <-pending.result
		return h.finishResult(result)
	}
}

func (h *AppToolHub) finishResult(result appToolResult) (json.RawMessage, *ToolError) {
	if !result.isError {
		return result.content, nil
	}
	message := strings.TrimSpace(result.message)
	if message == "" {
		message = "App 内模块执行失败。"
	}
	if len([]rune(message)) > 500 {
		message = string([]rune(message)[:500])
	}
	return nil, &ToolError{Code: ErrCodeAppError, Message: message}
}

func (h *AppToolHub) dropPending(requestID string) bool {
	h.mu.Lock()
	defer h.mu.Unlock()
	if _, ok := h.pending[requestID]; !ok {
		return false
	}
	delete(h.pending, requestID)
	return true
}

func (h *AppToolHub) broadcastCancel(userID, requestID string) {
	h.mu.Lock()
	subscribers := make([]*appToolSubscriber, 0, len(h.subscribers))
	for subscriber := range h.subscribers {
		if subscriber.userID == userID {
			subscribers = append(subscribers, subscriber)
		}
	}
	h.mu.Unlock()
	event := AppToolEvent{Type: "tool_cancel", RequestID: requestID}
	for _, subscriber := range subscribers {
		select {
		case subscriber.events <- event:
		default:
		}
	}
}

// Resolve 接收 App 回传的工具结果；未知或已超时的请求返回 false。
func (h *AppToolHub) Resolve(userID, requestID string, isError bool, content json.RawMessage, message string) bool {
	h.mu.Lock()
	pending, ok := h.pending[requestID]
	if !ok || pending.userID != userID {
		h.mu.Unlock()
		return false
	}
	delete(h.pending, requestID)
	h.mu.Unlock()
	pending.result <- appToolResult{isError: isError, content: content, message: message}
	h.broadcastCancel(userID, requestID)
	return true
}

// AppToolService 管理 App 注册的 AI 工具目录并转发调用。
type AppToolService struct {
	repo *infra.Repository
	hub  *AppToolHub
	log  *slog.Logger
}

func NewAppToolService(repo *infra.Repository, hub *AppToolHub, log *slog.Logger) *AppToolService {
	return &AppToolService{repo: repo, hub: hub, log: log}
}

func (s *AppToolService) SyncCatalog(ctx context.Context, userID string, tools []domain.AppToolDescriptor) error {
	if len(tools) > appToolCatalogLimit {
		return fmt.Errorf("app tool catalog exceeds %d entries", appToolCatalogLimit)
	}
	seen := make(map[string]struct{}, len(tools))
	normalized := make([]domain.AppToolDescriptor, 0, len(tools))
	for _, tool := range tools {
		tool.Name = strings.TrimSpace(tool.Name)
		tool.Title = strings.TrimSpace(tool.Title)
		tool.Description = strings.TrimSpace(tool.Description)
		tool.Module = strings.TrimSpace(tool.Module)
		tool.PluginID = strings.TrimSpace(tool.PluginID)
		if !appToolNamePattern.MatchString(tool.Name) {
			return fmt.Errorf("invalid app tool name %q", tool.Name)
		}
		if _, ok := seen[tool.Name]; ok {
			return fmt.Errorf("duplicate app tool %q", tool.Name)
		}
		seen[tool.Name] = struct{}{}
		if tool.Description == "" || len([]rune(tool.Description)) > 2000 {
			return fmt.Errorf("invalid description for %q", tool.Name)
		}
		if len([]rune(tool.Title)) > 128 || len([]rune(tool.Module)) > 64 {
			return fmt.Errorf("invalid title or module for %q", tool.Name)
		}
		switch tool.Source {
		case domain.AppToolSourceNative:
			tool.PluginID = ""
		case domain.AppToolSourcePlugin:
			if !appToolPluginPattern.MatchString(tool.PluginID) {
				return fmt.Errorf("invalid plugin id for %q", tool.Name)
			}
		default:
			return fmt.Errorf("invalid source for %q", tool.Name)
		}
		if tool.InputSchema == nil {
			tool.InputSchema = map[string]any{
				"type":                 "object",
				"properties":           map[string]any{},
				"additionalProperties": false,
			}
		}
		schema, err := json.Marshal(tool.InputSchema)
		if err != nil || len(schema) > appToolSchemaMaxBytes {
			return fmt.Errorf("invalid input schema for %q", tool.Name)
		}
		if tool.TimeoutMS <= 0 {
			tool.TimeoutMS = int(appToolDefaultTimeout / time.Millisecond)
		}
		if tool.TimeoutMS < 1000 {
			tool.TimeoutMS = 1000
		}
		if tool.TimeoutMS > int(appToolMaxTimeout/time.Millisecond) {
			tool.TimeoutMS = int(appToolMaxTimeout / time.Millisecond)
		}
		normalized = append(normalized, tool)
	}
	return s.repo.ReplaceAppTools(ctx, userID, normalized)
}

func (s *AppToolService) Catalog(ctx context.Context, userID string) ([]domain.AppToolDescriptor, error) {
	return s.repo.ListAppTools(ctx, userID)
}

func (s *AppToolService) Invoke(ctx context.Context, userID, tool string, arguments map[string]any) (any, *ToolError) {
	started := time.Now()
	descriptor, ok, err := s.repo.GetAppTool(ctx, userID, tool)
	if err != nil {
		return nil, internalError("读取 App 工具失败。")
	}
	if !ok {
		return nil, &ToolError{Code: ErrCodeNotFound, Message: "App 工具不存在或未注册：" + tool}
	}
	if arguments == nil {
		arguments = map[string]any{}
	}
	rawArgs, err := json.Marshal(arguments)
	if err != nil || len(rawArgs) > appToolArgsMaxBytes {
		return nil, invalidArgument("工具参数过大或格式不正确。")
	}
	timeout := time.Duration(descriptor.TimeoutMS) * time.Millisecond
	if timeout <= 0 || timeout > appToolMaxTimeout {
		timeout = appToolDefaultTimeout
	}
	content, toolErr := s.hub.Call(ctx, userID, tool, arguments, timeout, descriptor.ReadOnly)
	status := "ok"
	errorCode := ""
	if toolErr != nil {
		status = "error"
		errorCode = toolErr.Code
	}
	if s.repo != nil {
		_ = s.repo.InsertToolCall(ctx, userID, "app:"+tool, status, errorCode, int(time.Since(started).Milliseconds()), map[string]any{
			"source":    descriptor.Source,
			"plugin_id": descriptor.PluginID,
		})
	}
	if toolErr != nil {
		return nil, toolErr
	}
	if len(content) == 0 {
		return nil, nil
	}
	var decoded any
	if err := json.Unmarshal(content, &decoded); err != nil {
		return nil, &ToolError{Code: ErrCodeAppError, Message: "App 返回的结果不是合法 JSON。"}
	}
	return decoded, nil
}

func ValidateAppToolResult(content json.RawMessage) error {
	if len(content) > appToolResultMaxBytes {
		return errors.New("app tool result too large")
	}
	if len(content) > 0 && !json.Valid(content) {
		return errors.New("app tool result is not valid json")
	}
	return nil
}
