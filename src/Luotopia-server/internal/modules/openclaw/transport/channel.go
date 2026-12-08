package transport

import (
	"crypto/subtle"
	"encoding/json"
	"errors"
	"net/http"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/app"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/infra"
)

// ChannelHandler 是 Gateway 插件使用的 channel 面接口（channel token 鉴权）。
type ChannelHandler struct {
	conv  *app.ConversationService
	repo  *infra.Repository
	token string
}

func NewChannelHandler(conv *app.ConversationService, repo *infra.Repository, token string) *ChannelHandler {
	return &ChannelHandler{conv: conv, repo: repo, token: token}
}

func (h *ChannelHandler) authMiddleware() gin.HandlerFunc {
	expected := "Bearer " + h.token
	return func(c *gin.Context) {
		header := c.GetHeader("Authorization")
		if subtle.ConstantTimeCompare([]byte(header), []byte(expected)) != 1 {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{
				"error": gin.H{"code": "unauthenticated", "message": "channel token 无效"},
			})
			return
		}
		c.Next()
	}
}

func (h *ChannelHandler) Register(router gin.IRouter) {
	group := router.Group("/channel", h.authMiddleware())
	group.GET("/stream", h.stream)
	group.POST("/messages", h.postMessage)
}

func (h *ChannelHandler) ensureLinked(c *gin.Context, userID string) bool {
	status, ok, err := h.repo.SenderLinkStatus(c.Request.Context(), userID)
	if err != nil || !ok || status != domain.LinkStatusLinked {
		c.JSON(http.StatusForbidden, gin.H{
			"error": gin.H{"code": "sender_not_linked", "message": "该用户未完成 OpenClaw 授权。"},
		})
		return false
	}
	return true
}

func pendingMessageText(message domain.Message) string {
	var content domain.MessageContent
	if message.Content != "" {
		_ = json.Unmarshal([]byte(message.Content), &content)
	}
	return content.Text
}

func (h *ChannelHandler) stream(c *gin.Context) {
	c.Writer.Header().Set("Content-Type", "text/event-stream")
	c.Writer.Header().Set("Cache-Control", "no-cache")
	c.Writer.Header().Set("Connection", "keep-alive")
	c.Writer.Header().Set("X-Accel-Buffering", "no")
	c.Writer.WriteHeader(http.StatusOK)
	c.Writer.Flush()
	// SSE 为长连接，取消服务端 WriteTimeout 对该响应的限制。
	_ = http.NewResponseController(c.Writer).SetWriteDeadline(time.Time{})

	poll := time.NewTicker(800 * time.Millisecond)
	defer poll.Stop()
	ping := time.NewTicker(15 * time.Second)
	defer ping.Stop()

	for {
		select {
		case <-c.Request.Context().Done():
			return
		case <-ping.C:
			if !writeSSE(c, "ping", gin.H{"at": time.Now().UTC()}) {
				return
			}
		case <-poll.C:
			pending, err := h.conv.PendingForGateway(c.Request.Context(), 50)
			if err != nil {
				continue
			}
			ids := make([]string, 0, len(pending))
			for _, item := range pending {
				event := gin.H{
					"type":           "message",
					"conversationId": item.Message.ConversationID,
					"messageId":      item.Message.ID,
					"userId":         item.UserID,
					"sender":         domain.SenderFor(item.UserID),
					"text":           pendingMessageText(item.Message),
					"createdAt":      item.Message.CreatedAt,
				}
				if !writeSSE(c, "message", event) {
					return
				}
				ids = append(ids, item.Message.ID)
			}
			if len(ids) > 0 {
				_ = h.conv.MarkDispatched(c.Request.Context(), ids)
			}
		}
	}
}

func truncateEventText(text string, limit int) string {
	runes := []rune(text)
	if len(runes) <= limit {
		return text
	}
	return string(runes[:limit]) + "…"
}

type channelMessageBody struct {
	Type           string `json:"type"`
	ConversationID string `json:"conversationId"`
	Sender         string `json:"sender"`
	RunID          string `json:"runId"`
	Delta          string `json:"delta"`
	Text           string `json:"text"`
	Reset          bool   `json:"reset"`
	Final          bool   `json:"final"`
	ToolCallID     string `json:"toolCallId"`
	Name           string `json:"name"`
	Phase          string `json:"phase"`
	Args           string `json:"args"`
	Result         string `json:"result"`
	IsError        bool   `json:"isError"`
}

func (h *ChannelHandler) postMessage(c *gin.Context) {
	var body channelMessageBody
	if err := c.ShouldBindJSON(&body); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "请求体格式错误"}})
		return
	}
	conversation, err := h.conv.GetByIDForChannel(c.Request.Context(), body.ConversationID)
	if err != nil {
		status := http.StatusInternalServerError
		if errors.Is(err, app.ErrNotFound) {
			status = http.StatusNotFound
		}
		c.JSON(status, gin.H{"error": gin.H{"code": "not_found", "message": "会话不存在"}})
		return
	}
	if body.Sender != "" && body.Sender != domain.SenderFor(conversation.UserID) {
		c.JSON(http.StatusForbidden, gin.H{"error": gin.H{"code": "sender_mismatch", "message": "sender 与会话归属不一致"}})
		return
	}
	if !h.ensureLinked(c, conversation.UserID) {
		return
	}

	switch body.Type {
	case "reply":
		if body.Reset {
			h.conv.ResetDelta(conversation.ID)
		}
		if body.Final {
			text := body.Text
			if text == "" {
				text = h.conv.PeekDelta(conversation.ID)
			}
			if _, err := h.conv.AppendAssistantFinal(c.Request.Context(), conversation.ID, body.RunID, text); err != nil {
				c.JSON(http.StatusInternalServerError, gin.H{"error": gin.H{"code": "internal_error", "message": "写入回复失败"}})
				return
			}
		} else if body.Delta != "" {
			h.conv.AppendDelta(conversation.ID, body.Delta)
		}
	case "commentary":
		if _, _, err := h.conv.AppendThinking(c.Request.Context(), conversation.ID, body.RunID); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": gin.H{"code": "internal_error", "message": "写入思考消息失败"}})
			return
		}
	case "tool":
		if body.ToolCallID == "" || (body.Phase != "start" && body.Phase != "result") {
			c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "工具事件缺少 toolCallId 或 phase"}})
			return
		}
		if _, err := h.conv.AppendToolEvent(
			c.Request.Context(), conversation.ID, body.RunID, body.ToolCallID,
			body.Name, body.Phase,
			truncateEventText(body.Args, 4000), truncateEventText(body.Result, 4000),
			body.IsError,
		); err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": gin.H{"code": "internal_error", "message": "写入工具事件失败"}})
			return
		}
	default:
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "未知消息类型"}})
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}
