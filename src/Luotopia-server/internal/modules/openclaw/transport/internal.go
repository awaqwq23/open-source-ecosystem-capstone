package transport

import (
	"crypto/subtle"
	"errors"
	"net/http"
	"strings"

	"github.com/gin-gonic/gin"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/app"
)

// InternalHandler 是 Gateway 插件访问的服务间接口（X-Service-Token 鉴权）。
type InternalHandler struct {
	vault    *app.VaultService
	tools    *app.ToolRegistry
	appTools *app.AppToolService
	token    string
}

func NewInternalHandler(vault *app.VaultService, tools *app.ToolRegistry, appTools *app.AppToolService, token string) *InternalHandler {
	return &InternalHandler{vault: vault, tools: tools, appTools: appTools, token: token}
}

func (h *InternalHandler) authMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		provided := c.GetHeader("X-Service-Token")
		if subtle.ConstantTimeCompare([]byte(provided), []byte(h.token)) != 1 {
			c.AbortWithStatusJSON(http.StatusUnauthorized, gin.H{
				"error": gin.H{"code": "unauthenticated", "message": "service token 无效"},
			})
			return
		}
		c.Next()
	}
}

// Register 挂载到 /internal 分组。
func (h *InternalHandler) Register(router gin.IRouter) {
	group := router.Group("/openclaw", h.authMiddleware())
	group.GET("/whu-session", h.getWhuSession)
	group.POST("/tools/:name", h.callTool)
	group.GET("/app-tools/catalog", h.listAppTools)
	group.POST("/app-tools/call", h.callAppTool)
}

func (h *InternalHandler) getWhuSession(c *gin.Context) {
	userID := strings.TrimSpace(c.Query("user_id"))
	if userID == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "缺少 user_id"}})
		return
	}
	payload, scopes, expiresAt, err := h.vault.SessionPayloadFor(c.Request.Context(), userID)
	if err != nil {
		if errors.Is(err, app.ErrLoginRequired) {
			c.JSON(http.StatusNotFound, gin.H{"error": gin.H{"code": "login_required", "message": "该用户没有可用的武大会话"}})
			return
		}
		c.JSON(http.StatusInternalServerError, gin.H{"error": gin.H{"code": "internal_error", "message": "读取会话失败"}})
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"user_id":          userID,
		"cas_cookie":       payload.CasCookie,
		"education_cookie": payload.EducationCookie,
		"scopes":           scopes,
		"expires_at":       expiresAt,
	})
}

type callToolBody struct {
	UserID string         `json:"user_id"`
	Params map[string]any `json:"params"`
}

func (h *InternalHandler) callTool(c *gin.Context) {
	var body callToolBody
	if err := c.ShouldBindJSON(&body); err != nil || strings.TrimSpace(body.UserID) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "缺少 user_id 或请求体格式错误"}})
		return
	}
	content, toolErr := h.tools.Execute(c.Request.Context(), body.UserID, c.Param("name"), body.Params)
	if toolErr != nil {
		c.JSON(http.StatusOK, gin.H{"isError": true, "error": toolErr})
		return
	}
	c.JSON(http.StatusOK, gin.H{"isError": false, "content": content})
}
