package transport

import (
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"

	"github.com/gin-gonic/gin"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/app"
	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
)

type Handler struct {
	service *app.Service
}

func NewHandler(service *app.Service) Handler {
	return Handler{service: service}
}

func (h Handler) Register(router gin.IRouter) {
	group := router.Group("/study-materials")
	registerPdfJS(group)
	group.GET("/overview", h.overview)
	group.GET("/courses", h.listCourses)
	group.GET("/courses/:id", h.getCourse)
	group.GET("/courses/:id/entries", h.listEntries)
	group.GET("/courses/:id/entry", h.getEntry)
	group.GET("/courses/:id/content", h.content)
	group.GET("/search", h.search)
}

func (h Handler) overview(c *gin.Context) {
	overview, err := h.service.Overview(c.Request.Context())
	if err != nil {
		writeError(c, http.StatusInternalServerError, "internal_error", "服务暂时不可用")
		return
	}
	c.JSON(http.StatusOK, gin.H{"overview": overview})
}

func (h Handler) listCourses(c *gin.Context) {
	offset, _ := strconv.Atoi(c.Query("offset"))
	limit, _ := strconv.Atoi(c.Query("limit"))
	courses, hasMore, err := h.service.ListCourses(
		c.Request.Context(),
		c.Query("category"),
		c.Query("q"),
		offset,
		limit,
	)
	if err != nil {
		writeError(c, http.StatusInternalServerError, "internal_error", "服务暂时不可用")
		return
	}
	c.JSON(http.StatusOK, gin.H{"courses": courses, "has_more": hasMore})
}

func (h Handler) getCourse(c *gin.Context) {
	course, err := h.service.GetCourse(c.Request.Context(), c.Param("id"))
	if err != nil {
		writeStudyError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"course": course})
}

func (h Handler) listEntries(c *gin.Context) {
	entries, err := h.service.ListEntries(c.Request.Context(), c.Param("id"), c.Query("parent"))
	if err != nil {
		writeStudyError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"entries": entries})
}

func (h Handler) getEntry(c *gin.Context) {
	entry, err := h.service.GetEntry(c.Request.Context(), c.Param("id"), c.Query("path"))
	if err != nil {
		writeStudyError(c, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"entry": entry})
}

func (h Handler) search(c *gin.Context) {
	limit, _ := strconv.Atoi(c.Query("limit"))
	result, err := h.service.Search(c.Request.Context(), c.Query("q"), c.Query("category"), limit)
	if err != nil {
		writeError(c, http.StatusInternalServerError, "internal_error", "服务暂时不可用")
		return
	}
	c.JSON(http.StatusOK, gin.H{"results": result})
}

func (h Handler) content(c *gin.Context) {
	entry, object, err := h.service.OpenEntry(c.Request.Context(), c.Param("id"), c.Query("path"))
	if err != nil {
		writeStudyError(c, err)
		return
	}
	defer object.Body.Close()

	disposition := "attachment"
	if domain.InlinePreview(entry.Name) {
		disposition = "inline"
	}
	contentType := object.ContentType
	if contentType == "" {
		contentType = domain.ContentType(entry.Name)
	}
	c.Header("Content-Type", contentType)
	if object.Size > 0 {
		c.Header("Content-Length", strconv.FormatInt(object.Size, 10))
	}
	c.Header("Content-Disposition", fmt.Sprintf(
		"%s; filename*=UTF-8''%s", disposition, url.PathEscape(entry.Name)))
	c.Header("Cache-Control", "public, max-age=86400")
	c.Status(http.StatusOK)
	if _, err := io.Copy(c.Writer, object.Body); err != nil {
		_ = c.Error(err)
	}
}

func writeStudyError(c *gin.Context, err error) {
	switch {
	case errors.Is(err, domain.ErrNotFound):
		writeError(c, http.StatusNotFound, "not_found", "资料不存在")
	case errors.Is(err, app.ErrInvalidPath):
		writeError(c, http.StatusBadRequest, "invalid_argument", "路径无效")
	case errors.Is(err, app.ErrStorageDisabled):
		writeError(c, http.StatusServiceUnavailable, "storage_disabled", "资料存储未配置")
	default:
		writeError(c, http.StatusInternalServerError, "internal_error", "服务暂时不可用")
	}
}

func writeError(c *gin.Context, status int, code string, message string) {
	c.JSON(status, gin.H{"error": gin.H{"code": code, "message": message}})
}
