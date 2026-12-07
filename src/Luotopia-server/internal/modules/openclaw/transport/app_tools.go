package transport

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/app"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
)

// AppToolHandler 是 App 注册与执行 AI 工具的用户面接口（需 Luotopia JWT）。
type AppToolHandler struct {
	service *app.AppToolService
	vault   *app.VaultService
	hub     *app.AppToolHub
}

func NewAppToolHandler(service *app.AppToolService, vault *app.VaultService, hub *app.AppToolHub) *AppToolHandler {
	return &AppToolHandler{service: service, vault: vault, hub: hub}
}

// Register 挂载到已带 AuthMiddleware 的 /openclaw 分组。
func (h *AppToolHandler) Register(router gin.IRouter) {
	router.PUT("/app-tools/catalog", h.putCatalog)
	router.GET("/app-tools/catalog", h.getCatalog)
	router.GET("/app-tools/stream", h.stream)
	router.POST("/app-tools/results", h.postResult)
}

type putAppToolCatalogBody struct {
	Tools []domain.AppToolDescriptor `json:"tools"`
}

func (h *AppToolHandler) putCatalog(c *gin.Context) {
	var body putAppToolCatalogBody
	if err := c.ShouldBindJSON(&body); err != nil {
		writeUserError(c, http.StatusBadRequest, "invalid_argument", "工具目录格式错误。")
		return
	}
	if err := h.service.SyncCatalog(c.Request.Context(), userIDFrom(c), body.Tools); err != nil {
		writeUserError(c, http.StatusBadRequest, "invalid_argument", "工具目录不合法："+err.Error())
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true, "count": len(body.Tools)})
}

func (h *AppToolHandler) getCatalog(c *gin.Context) {
	tools, err := h.service.Catalog(c.Request.Context(), userIDFrom(c))
	if err != nil {
		writeUserError(c, http.StatusInternalServerError, "internal_error", "读取工具目录失败。")
		return
	}
	c.JSON(http.StatusOK, gin.H{"tools": tools})
}

func (h *AppToolHandler) stream(c *gin.Context) {
	userID := userIDFrom(c)
	authorization, err := h.vault.Authorization(c.Request.Context(), userID)
	if err != nil {
		writeUserError(c, http.StatusInternalServerError, "internal_error", "读取授权状态失败。")
		return
	}
	if !authorization.Authorized {
		writeUserError(c, http.StatusForbidden, "not_authorized", "请先授权小珞.bot 使用武大会话。")
		return
	}

	c.Writer.Header().Set("Content-Type", "text/event-stream")
	c.Writer.Header().Set("Cache-Control", "no-cache")
	c.Writer.Header().Set("Connection", "keep-alive")
	c.Writer.Header().Set("X-Accel-Buffering", "no")
	c.Writer.WriteHeader(http.StatusOK)
	c.Writer.Flush()
	_ = http.NewResponseController(c.Writer).SetWriteDeadline(time.Time{})

	events, unsubscribe := h.hub.Subscribe(userID)
	defer unsubscribe()

	ping := time.NewTicker(15 * time.Second)
	defer ping.Stop()
	if !writeSSE(c, "ready", gin.H{"at": time.Now().UTC()}) {
		return
	}
	for {
		select {
		case <-c.Request.Context().Done():
			return
		case <-ping.C:
			if !writeSSE(c, "ping", gin.H{"at": time.Now().UTC()}) {
				return
			}
		case event, ok := <-events:
			if !ok {
				return
			}
			switch event.Type {
			case "tool_call":
				if !writeSSE(c, "tool_call", gin.H{
					"request_id": event.RequestID,
					"tool":       event.Tool,
					"arguments":  event.Arguments,
					"deadline":   event.Deadline.UTC().Format(time.RFC3339),
				}) {
					return
				}
			case "tool_cancel":
				if !writeSSE(c, "tool_cancel", gin.H{"request_id": event.RequestID}) {
					return
				}
			}
		}
	}
}

type appToolResultBody struct {
	RequestID string          `json:"request_id"`
	IsError   bool            `json:"is_error"`
	Content   json.RawMessage `json:"content"`
	Message   string          `json:"message"`
}

func (h *AppToolHandler) postResult(c *gin.Context) {
	var body appToolResultBody
	if err := c.ShouldBindJSON(&body); err != nil || body.RequestID == "" {
		writeUserError(c, http.StatusBadRequest, "invalid_argument", "结果格式错误。")
		return
	}
	if err := app.ValidateAppToolResult(body.Content); err != nil {
		c.JSON(http.StatusRequestEntityTooLarge, gin.H{
			"error": gin.H{"code": "invalid_argument", "message": "工具结果过大或不是合法 JSON。"},
		})
		return
	}
	if !h.hub.Resolve(userIDFrom(c), body.RequestID, body.IsError, body.Content, body.Message) {
		c.JSON(http.StatusOK, gin.H{"ok": false, "reason": "unknown_or_expired"})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
