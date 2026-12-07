package transport

import (
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/app"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
)

// UserHandler 是 App 使用的用户面接口（需 Luotopia JWT）。
type UserHandler struct {
	vault *app.VaultService
	conv  *app.ConversationService
}

func NewUserHandler(vault *app.VaultService, conv *app.ConversationService) *UserHandler {
	return &UserHandler{vault: vault, conv: conv}
}

// Register 挂载到已带 AuthMiddleware 的 /openclaw 分组。
func (h *UserHandler) Register(router gin.IRouter) {
	router.POST("/whu-session", h.putSession)
	router.DELETE("/whu-session", h.deleteSession)
	router.GET("/authorization", h.authorization)
	router.GET("/conversations", h.listConversations)
	router.POST("/conversations", h.createConversation)
	router.DELETE("/conversations/:id", h.deleteConversation)
	router.GET("/conversations/:id/messages", h.listMessages)
	router.POST("/conversations/:id/messages", h.postMessage)
	router.GET("/conversations/:id/stream", h.stream)
}

func userIDFrom(c *gin.Context) string {
	return c.GetString("user_id")
}

func writeUserError(c *gin.Context, status int, code, message string) {
	c.JSON(status, gin.H{"error": gin.H{"code": code, "message": message}})
}

type putSessionBody struct {
	DeviceID        string   `json:"device_id"`
	CasCookie       string   `json:"cas_cookie"`
	EducationCookie string   `json:"education_cookie"`
	Scopes          []string `json:"scopes"`
	ExpiresIn       int      `json:"expires_in"`
}

func (h *UserHandler) putSession(c *gin.Context) {
	var body putSessionBody
	if err := c.ShouldBindJSON(&body); err != nil {
		writeUserError(c, http.StatusBadRequest, "invalid_argument", "请求体格式错误。")
		return
	}
	auth, err := h.vault.Put(c.Request.Context(), userIDFrom(c), body.DeviceID, body.CasCookie, body.EducationCookie, body.Scopes, body.ExpiresIn)
	if err != nil {
		if errors.Is(err, app.ErrInvalidArgument) {
			writeUserError(c, http.StatusBadRequest, "invalid_argument", "cas_cookie 必须包含 CASTGC。")
			return
		}
		writeUserError(c, http.StatusInternalServerError, "internal_error", "保存会话失败。")
		return
	}
	c.JSON(http.StatusOK, auth)
}

func (h *UserHandler) deleteSession(c *gin.Context) {
	if err := h.vault.Delete(c.Request.Context(), userIDFrom(c)); err != nil {
		writeUserError(c, http.StatusInternalServerError, "internal_error", "撤销授权失败。")
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func (h *UserHandler) authorization(c *gin.Context) {
	auth, err := h.vault.Authorization(c.Request.Context(), userIDFrom(c))
	if err != nil {
		writeUserError(c, http.StatusInternalServerError, "internal_error", "读取授权状态失败。")
		return
	}
	c.JSON(http.StatusOK, auth)
}

func (h *UserHandler) listConversations(c *gin.Context) {
	items, err := h.conv.List(c.Request.Context(), userIDFrom(c))
	if err != nil {
		writeUserError(c, http.StatusInternalServerError, "internal_error", "读取会话列表失败。")
		return
	}
	c.JSON(http.StatusOK, gin.H{"items": items})
}

type createConversationBody struct {
	Title string `json:"title"`
}

func (h *UserHandler) createConversation(c *gin.Context) {
	var body createConversationBody
	_ = c.ShouldBindJSON(&body)
	conv, err := h.conv.Create(c.Request.Context(), userIDFrom(c), body.Title)
	if err != nil {
		writeUserError(c, http.StatusInternalServerError, "internal_error", "创建会话失败。")
		return
	}
	c.JSON(http.StatusOK, gin.H{"conversation": conv})
}

func (h *UserHandler) deleteConversation(c *gin.Context) {
	err := h.conv.Delete(c.Request.Context(), userIDFrom(c), c.Param("id"))
	if err != nil {
		if errors.Is(err, app.ErrNotFound) {
			writeUserError(c, http.StatusNotFound, "not_found", "会话不存在。")
			return
		}
		writeUserError(c, http.StatusInternalServerError, "internal_error", "删除会话失败。")
		return
	}
	c.JSON(http.StatusOK, gin.H{"ok": true})
}

func messageView(message domain.Message) domain.MessageView {
	var content any = map[string]any{}
	if message.Content != "" {
		_ = json.Unmarshal([]byte(message.Content), &content)
	}
	return domain.MessageView{
		ID: message.ID, Seq: message.Seq, Role: message.Role,
		Content: content, RunID: message.RunID, CreatedAt: message.CreatedAt,
	}
}

func (h *UserHandler) listMessages(c *gin.Context) {
	afterSeq, _ := strconv.ParseInt(c.Query("after_seq"), 10, 64)
	limit, _ := strconv.Atoi(c.DefaultQuery("limit", "200"))
	messages, err := h.conv.ListMessages(c.Request.Context(), userIDFrom(c), c.Param("id"), afterSeq, limit)
	if err != nil {
		if errors.Is(err, app.ErrNotFound) {
			writeUserError(c, http.StatusNotFound, "not_found", "会话不存在。")
			return
		}
		writeUserError(c, http.StatusInternalServerError, "internal_error", "读取消息失败。")
		return
	}
	views := make([]domain.MessageView, len(messages))
	for i, message := range messages {
		views[i] = messageView(message)
	}
	c.JSON(http.StatusOK, gin.H{"items": views})
}

func writeSSE(c *gin.Context, event string, data any) bool {
	payload, err := json.Marshal(data)
	if err != nil {
		return false
	}
	if _, err := c.Writer.Write([]byte("event: " + event + "\ndata: " + string(payload) + "\n\n")); err != nil {
		return false
	}
	c.Writer.Flush()
	return true
}

func (h *UserHandler) stream(c *gin.Context) {
	conversationID := c.Param("id")
	if _, err := h.conv.Get(c.Request.Context(), userIDFrom(c), conversationID); err != nil {
		writeUserError(c, http.StatusNotFound, "not_found", "会话不存在。")
		return
	}
	afterSeq, _ := strconv.ParseInt(c.Query("after_seq"), 10, 64)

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

	deltaSignal, unsubscribeDelta := h.conv.SubscribeDelta(conversationID)
	defer unsubscribeDelta()

	lastDelta := ""
	// pushDelta 把当前累积文本推给客户端；返回 false 表示连接已断开。
	pushDelta := func() bool {
		delta := h.conv.PeekDelta(conversationID)
		if delta == lastDelta {
			return true
		}
		if delta == "" {
			lastDelta = ""
			return true
		}
		if !writeSSE(c, "delta", gin.H{"text": delta}) {
			return false
		}
		lastDelta = delta
		return true
	}
	if !pushDelta() {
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
		case <-deltaSignal:
			if !pushDelta() {
				return
			}
		case <-poll.C:
			messages, err := h.conv.ListMessages(c.Request.Context(), userIDFrom(c), conversationID, afterSeq, 200)
			if err == nil {
				for _, message := range messages {
					if !writeSSE(c, "message", messageView(message)) {
						return
					}
					afterSeq = message.Seq
				}
			}
		}
	}
}

type postMessageBody struct {
	Text string `json:"text"`
}

func (h *UserHandler) postMessage(c *gin.Context) {
	var body postMessageBody
	if err := c.ShouldBindJSON(&body); err != nil || body.Text == "" {
		writeUserError(c, http.StatusBadRequest, "invalid_argument", "消息内容不能为空。")
		return
	}
	message, err := h.conv.AppendUserMessage(c.Request.Context(), userIDFrom(c), c.Param("id"), body.Text)
	if err != nil {
		if errors.Is(err, app.ErrNotFound) {
			writeUserError(c, http.StatusNotFound, "not_found", "会话不存在。")
			return
		}
		writeUserError(c, http.StatusInternalServerError, "internal_error", "发送消息失败。")
		return
	}
	c.JSON(http.StatusOK, gin.H{"message": messageView(message)})
}
