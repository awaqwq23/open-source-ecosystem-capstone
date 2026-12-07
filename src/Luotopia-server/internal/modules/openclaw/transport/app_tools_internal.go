package transport

import (
	"net/http"
	"strings"

	"github.com/gin-gonic/gin"
)

func (h *InternalHandler) listAppTools(c *gin.Context) {
	userID := strings.TrimSpace(c.Query("user_id"))
	if userID == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "缺少 user_id"}})
		return
	}
	tools, err := h.appTools.Catalog(c.Request.Context(), userID)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": gin.H{"code": "internal_error", "message": "读取 App 工具目录失败"}})
		return
	}
	c.JSON(http.StatusOK, gin.H{"tools": tools})
}

type callAppToolBody struct {
	UserID    string         `json:"user_id"`
	Tool      string         `json:"tool"`
	Arguments map[string]any `json:"arguments"`
}

func (h *InternalHandler) callAppTool(c *gin.Context) {
	var body callAppToolBody
	if err := c.ShouldBindJSON(&body); err != nil || strings.TrimSpace(body.UserID) == "" || strings.TrimSpace(body.Tool) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": gin.H{"code": "invalid_argument", "message": "缺少 user_id/tool 或请求体格式错误"}})
		return
	}
	content, toolErr := h.appTools.Invoke(c.Request.Context(), body.UserID, strings.TrimSpace(body.Tool), body.Arguments)
	if toolErr != nil {
		c.JSON(http.StatusOK, gin.H{"isError": true, "error": toolErr})
		return
	}
	c.JSON(http.StatusOK, gin.H{"isError": false, "content": content})
}
