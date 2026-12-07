package transport

import (
	"errors"
	"net/http"
	"strconv"
	"strings"

	"github.com/gin-gonic/gin"

	"github.com/openwhu/luotopia/server/internal/modules/info/app"
	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type Handler struct {
	service *app.Service
}

func NewHandler(service *app.Service) Handler {
	return Handler{service: service}
}

func (h Handler) Register(router gin.IRouter) {
	info := router.Group("/info")
	info.GET("/feeds", h.listFeeds)
	info.GET("/feeds/:id", h.getFeed)
	info.GET("/feeds/:id/items", h.listFeedItems)
	info.GET("/feeds/:id/feed.xml", h.feedXML)
	info.GET("/items/:id", h.getArticle)
	info.GET("/timeline", h.timeline)
}

func (h Handler) listFeeds(c *gin.Context) {
	feeds, err := h.service.ListFeeds(c.Request.Context())
	if err != nil {
		writeInfoError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"feeds": feeds})
}

func (h Handler) getFeed(c *gin.Context) {
	feed, err := h.service.GetFeed(c.Request.Context(), c.Param("id"))
	if err != nil {
		writeInfoError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"feed": feed})
}

func (h Handler) listFeedItems(c *gin.Context) {
	items, next, err := h.service.ListFeedArticles(
		c.Request.Context(),
		c.Param("id"),
		c.Query("q"),
		c.Query("cursor"),
		parseLimit(c),
	)
	if err != nil {
		writeInfoError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"items": items, "next_cursor": next})
}

func (h Handler) timeline(c *gin.Context) {
	items, next, err := h.service.ListTimeline(
		c.Request.Context(),
		c.Query("platform"),
		c.Query("sources"),
		c.Query("q"),
		c.Query("cursor"),
		parseLimit(c),
	)
	if err != nil {
		writeInfoError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"items": items, "next_cursor": next})
}

func (h Handler) getArticle(c *gin.Context) {
	id, err := strconv.ParseInt(strings.TrimSpace(c.Param("id")), 10, 64)
	if err != nil {
		writeError(c, http.StatusBadRequest, "invalid_argument", "文章 ID 无效")
		return
	}
	article, err := h.service.GetArticle(c.Request.Context(), id)
	if err != nil {
		writeInfoError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"article": article})
}

func (h Handler) feedXML(c *gin.Context) {
	ctx := c.Request.Context()
	feed, err := h.service.GetFeed(ctx, c.Param("id"))
	if err != nil {
		writeInfoError(c, err)
		return
	}
	articles, err := h.service.ListFeedArticleDetails(ctx, feed.ID, 50)
	if err != nil {
		writeInfoError(c, err)
		return
	}
	feedURL := requestBaseURL(c) + "/api/v1/info/feeds/" + feed.ID + "/feed.xml"
	payload := renderFeedXML(feed, articles, feedURL)
	c.Data(http.StatusOK, "application/rss+xml; charset=utf-8", []byte(payload))
}

func parseLimit(c *gin.Context) int {
	raw := strings.TrimSpace(c.Query("limit"))
	if raw == "" {
		return app.DefaultPageSize
	}
	value, err := strconv.Atoi(raw)
	if err != nil || value <= 0 {
		return app.DefaultPageSize
	}
	if value > app.MaxPageSize {
		return app.MaxPageSize
	}
	return value
}

func requestBaseURL(c *gin.Context) string {
	scheme := "http"
	if c.Request.TLS != nil {
		scheme = "https"
	}
	if forwarded := c.GetHeader("X-Forwarded-Proto"); forwarded != "" {
		scheme = strings.TrimSpace(strings.Split(forwarded, ",")[0])
	}
	host := c.Request.Host
	if forwarded := c.GetHeader("X-Forwarded-Host"); forwarded != "" {
		host = strings.TrimSpace(strings.Split(forwarded, ",")[0])
	}
	return scheme + "://" + host
}

func writeInfoError(c *gin.Context, err error) {
	switch {
	case errors.Is(err, domain.ErrNotFound):
		writeError(c, http.StatusNotFound, "not_found", "信息源或文章不存在")
	case errors.Is(err, domain.ErrInvalidCursor), errors.Is(err, domain.ErrInvalidSourceArgument):
		writeError(c, http.StatusBadRequest, "invalid_argument", "请求参数无效")
	default:
		writeError(c, http.StatusInternalServerError, "internal_error", "服务暂时不可用")
	}
}

func writeError(c *gin.Context, status int, code string, message string) {
	c.JSON(status, gin.H{"error": gin.H{"code": code, "message": message}})
}
