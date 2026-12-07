package app

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"sort"
	"strings"
	"time"

	coursereviewapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/app"
	coursereviewdomain "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/domain"
	schoolapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/app"
	schooldomain "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/domain"
	schoolinfra "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/infra"
	notiapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/notification/app"
	notidomain "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/notification/domain"
	weatherapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/weather/app"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/infra"
	"github.com/openwhu/luotopia/server/internal/modules/openclaw/whufetch"
)

// ToolError 是工具层的结构化错误。
type ToolError struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

func (e *ToolError) Error() string { return e.Message }

const (
	ErrCodeLoginRequired      = "login_required"
	ErrCodePermissionDenied   = "permission_denied"
	ErrCodeInvalidArgument    = "invalid_argument"
	ErrCodeNotFound           = "not_found"
	ErrCodeUpstreamUnavailable = "upstream_unavailable"
	ErrCodeTimeout            = "timeout"
	ErrCodeInternal           = "internal_error"
)

func invalidArgument(message string) *ToolError {
	return &ToolError{Code: ErrCodeInvalidArgument, Message: message}
}

func internalError(message string) *ToolError {
	return &ToolError{Code: ErrCodeInternal, Message: message}
}

// ToolDeps 是校园工具依赖的现有模块服务。
type ToolDeps struct {
	Weather      *weatherapp.Service
	Notifications *notiapp.Service
	School       *schoolapp.Service
	SchoolRepo   *schoolinfra.GormRepository
	CourseReview *coursereviewapp.Service
	WHU          *whufetch.Client
}

type toolHandler func(ctx context.Context, userID string, params map[string]any) (any, *ToolError)

// ToolRegistry 是服务端封装工具的统一注册与执行入口。
type ToolRegistry struct {
	repo     *infra.Repository
	deps     ToolDeps
	handlers map[string]toolHandler
	log      *slog.Logger
}

func NewToolRegistry(deps ToolDeps, repo *infra.Repository, log *slog.Logger) *ToolRegistry {
	registry := &ToolRegistry{repo: repo, deps: deps, log: log, handlers: map[string]toolHandler{}}
	registry.register("weather_current", registry.weatherCurrent)
	registry.register("notifications_list", registry.notificationsList)
	registry.register("school_timetable_search_courses", registry.schoolTimetableSearch)
	registry.register("course_review_subject", registry.courseReviewSubject)
	registry.register("course_review_list_reviews", registry.courseReviewListReviews)
	registry.register("timetable_current", registry.timetableCurrent)
	registry.register("scores_list", registry.scoresList)
	registry.register("classroom_search", registry.classroomSearch)
	return registry
}

func (r *ToolRegistry) register(name string, handler toolHandler) {
	r.handlers[name] = handler
}

// Execute 执行工具并写审计。
func (r *ToolRegistry) Execute(ctx context.Context, userID, name string, params map[string]any) (any, *ToolError) {
	started := time.Now()
	handler, ok := r.handlers[name]
	if !ok {
		return nil, &ToolError{Code: ErrCodeNotFound, Message: "未知工具：" + name}
	}
	content, toolErr := handler(ctx, userID, params)
	duration := int(time.Since(started).Milliseconds())
	status := "ok"
	errorCode := ""
	if toolErr != nil {
		status = "error"
		errorCode = toolErr.Code
	}
	if r.repo != nil {
		_ = r.repo.InsertToolCall(ctx, userID, name, status, errorCode, duration, map[string]any{
			"param_keys": sortedKeys(params),
		})
	}
	return content, toolErr
}

func sortedKeys(params map[string]any) []string {
	keys := make([]string, 0, len(params))
	for key := range params {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	return keys
}

func (r *ToolRegistry) weatherCurrent(ctx context.Context, _ string, _ map[string]any) (any, *ToolError) {
	if r.deps.Weather == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "天气模块未启用。"}
	}
	data, err := r.deps.Weather.GetCached(ctx)
	if err != nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "天气数据暂不可用：" + err.Error()}
	}
	return data, nil
}

func (r *ToolRegistry) notificationsList(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.Notifications == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "通知模块未启用。"}
	}
	offset := paramInt(params, "offset", 0)
	if offset < 0 {
		offset = 0
	}
	limit := clamp(paramInt(params, "limit", 20), 1, 50)
	items, total, err := r.deps.Notifications.List(ctx, notidomain.StatusPublished, offset, limit)
	if err != nil {
		return nil, internalError("读取通知失败。")
	}
	type item struct {
		ID        string    `json:"id"`
		Title     string    `json:"title"`
		Content   string    `json:"content"`
		Icon      string    `json:"icon"`
		Published time.Time `json:"published_at"`
	}
	result := make([]item, len(items))
	for i, notification := range items {
		published := time.Time{}
		if notification.PublishedAt != nil {
			published = *notification.PublishedAt
		}
		result[i] = item{
			ID: notification.ID, Title: notification.Title, Content: notification.Content,
			Icon: notification.Icon, Published: published,
		}
	}
	return map[string]any{"total": total, "items": result}, nil
}

func (r *ToolRegistry) schoolTimetableSearch(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.SchoolRepo == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "全校课表模块未启用。"}
	}
	keyword := strings.ToLower(strings.TrimSpace(paramString(params, "keyword")))
	if keyword == "" {
		return nil, invalidArgument("缺少 keyword。")
	}
	limit := clamp(paramInt(params, "limit", 20), 1, 50)
	termKey := strings.TrimSpace(paramString(params, "term_key"))
	if termKey == "" && r.deps.School != nil {
		terms, err := r.deps.School.ListTerms(ctx)
		if err == nil && len(terms) > 0 {
			termKey = terms[0].TermKey
		}
	}
	if termKey == "" {
		return nil, invalidArgument("缺少 term_key，且服务端没有可用的全校课表学期。")
	}
	entities, err := r.deps.SchoolRepo.ListEntitiesByTerm(ctx, termKey)
	if err != nil {
		return nil, internalError("读取全校课表失败。")
	}
	courses := make(map[string]schooldomain.Course)
	offerings := make([]schooldomain.CourseOffering, 0)
	for _, entity := range entities {
		switch entity.EntityType {
		case "course":
			var course schooldomain.Course
			if err := json.Unmarshal(entity.Payload, &course); err == nil {
				courses[course.ID] = course
			}
		case "offering":
			var offering schooldomain.CourseOffering
			if err := json.Unmarshal(entity.Payload, &offering); err == nil {
				offerings = append(offerings, offering)
			}
		}
	}
	items := make([]map[string]any, 0, limit)
	for id, course := range courses {
		if len(items) >= limit {
			break
		}
		if strings.Contains(strings.ToLower(course.CourseName), keyword) ||
			strings.Contains(strings.ToLower(course.CourseNo), keyword) {
			items = append(items, map[string]any{
				"type": "course", "id": id, "course_no": course.CourseNo,
				"course_name": course.CourseName, "credits": course.Credits,
			})
		}
	}
	sort.Slice(items, func(i, j int) bool {
		return items[i]["course_name"].(string) < items[j]["course_name"].(string)
	})
	for _, offering := range offerings {
		if len(items) >= limit*2 {
			break
		}
		haystack := strings.ToLower(offering.TeachingClassName + " " + offering.OpenCollege + " " + offering.SearchText)
		if !strings.Contains(haystack, keyword) {
			continue
		}
		courseName := ""
		if course, ok := courses[offering.CourseID]; ok {
			courseName = course.CourseName
		}
		items = append(items, map[string]any{
			"type": "offering", "id": offering.ID, "course_id": offering.CourseID,
			"course_name": courseName, "teaching_class": offering.TeachingClassName,
			"open_college": offering.OpenCollege, "course_nature": offering.CourseNature,
			"course_category": offering.CourseCategory, "people_raw": offering.PeopleRaw,
			"capacity": offering.Capacity, "selected_count": offering.SelectedCount,
		})
	}
	if len(items) > limit {
		items = items[:limit]
	}
	return map[string]any{"term_key": termKey, "items": items}, nil
}

func mapCourseReviewError(err error) *ToolError {
	switch {
	case errors.Is(err, coursereviewdomain.ErrAccessRequired):
		return &ToolError{Code: ErrCodePermissionDenied, Message: "需要先在课程评价中兑换查询权限。"}
	case errors.Is(err, coursereviewdomain.ErrInvalidArgument):
		return invalidArgument("课程或教师参数无效。")
	case errors.Is(err, coursereviewdomain.ErrNotFound):
		return &ToolError{Code: ErrCodeNotFound, Message: "评价对象不存在。"}
	case errors.Is(err, coursereviewdomain.ErrForbidden):
		return &ToolError{Code: ErrCodePermissionDenied, Message: "没有访问权限。"}
	default:
		return internalError("课程评价服务异常。")
	}
}

func (r *ToolRegistry) courseReviewSubject(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.CourseReview == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "课程评价模块未启用。"}
	}
	courseID := strings.TrimSpace(paramString(params, "course_id"))
	teacherID := strings.TrimSpace(paramString(params, "teacher_id"))
	if courseID == "" || teacherID == "" {
		return nil, invalidArgument("缺少 course_id 或 teacher_id。")
	}
	overview, err := r.deps.CourseReview.GetSubject(ctx, courseID, teacherID)
	if err != nil {
		return nil, mapCourseReviewError(err)
	}
	return overview, nil
}

func (r *ToolRegistry) courseReviewListReviews(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.CourseReview == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "课程评价模块未启用。"}
	}
	courseID := strings.TrimSpace(paramString(params, "course_id"))
	teacherID := strings.TrimSpace(paramString(params, "teacher_id"))
	if courseID == "" || teacherID == "" {
		return nil, invalidArgument("缺少 course_id 或 teacher_id。")
	}
	cursor := strings.TrimSpace(paramString(params, "cursor"))
	limit := clamp(paramInt(params, "limit", 20), 1, 50)
	reviews, next, err := r.deps.CourseReview.ListReviews(ctx, userID, courseID, teacherID, cursor, limit)
	if err != nil {
		return nil, mapCourseReviewError(err)
	}
	return map[string]any{"items": reviews, "next_cursor": next}, nil
}

func (r *ToolRegistry) timetableCurrent(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	year, semester := resolveTerm(params)
	result, err := r.deps.WHU.FetchTimetable(ctx, userID, year, semester)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) scoresList(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	year := paramInt(params, "year", 0)
	semester := paramInt(params, "semester", 0)
	result, err := r.deps.WHU.FetchScores(ctx, userID, year, semester)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) classroomSearch(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	campus := strings.TrimSpace(paramString(params, "campus"))
	week := paramInt(params, "week", 0)
	weekday := paramInt(params, "weekday", 0)
	building := strings.TrimSpace(paramString(params, "building"))
	if campus == "" || week <= 0 || weekday <= 0 || weekday > 7 {
		return nil, invalidArgument("需要 campus、week（≥1）与 weekday（1-7）。")
	}
	result, err := r.deps.WHU.FetchEmptyRooms(ctx, userID, campus, week, weekday, building)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func mapWhuError(err error) *ToolError {
	var whuErr *whufetch.Error
	if errors.As(err, &whuErr) {
		code := whuErr.Code
		switch code {
		case whufetch.CodeLoginRequired:
			return &ToolError{Code: ErrCodeLoginRequired, Message: whuErr.Message}
		case whufetch.CodeTimeout:
			return &ToolError{Code: ErrCodeTimeout, Message: whuErr.Message}
		default:
			return &ToolError{Code: ErrCodeUpstreamUnavailable, Message: whuErr.Message}
		}
	}
	if errors.Is(err, ErrLoginRequired) {
		return &ToolError{Code: ErrCodeLoginRequired, Message: "需要先在 Luotopia App 内登录武大并授权 OpenClaw。"}
	}
	return internalError("访问校园系统失败。")
}

func resolveTerm(params map[string]any) (int, int) {
	year := paramInt(params, "year", 0)
	semester := paramInt(params, "semester", 0)
	if year > 0 && semester > 0 {
		return year, semester
	}
	now := time.Now()
	defaultYear, defaultSemester := now.Year(), 1
	if month := int(now.Month()); month >= 3 && month <= 8 {
		defaultYear, defaultSemester = now.Year()-1, 2
	}
	if year <= 0 {
		year = defaultYear
	}
	if semester <= 0 {
		semester = defaultSemester
	}
	return year, semester
}

func paramString(params map[string]any, key string) string {
	if params == nil {
		return ""
	}
	value, ok := params[key]
	if !ok || value == nil {
		return ""
	}
	switch typed := value.(type) {
	case string:
		return typed
	default:
		return ""
	}
}

func paramInt(params map[string]any, key string, fallback int) int {
	if params == nil {
		return fallback
	}
	value, ok := params[key]
	if !ok || value == nil {
		return fallback
	}
	switch typed := value.(type) {
	case float64:
		return int(typed)
	case int:
		return typed
	case int64:
		return int(typed)
	case json.Number:
		if parsed, err := typed.Int64(); err == nil {
			return int(parsed)
		}
	case string:
		if parsed, err := time.ParseDuration(typed + "s"); err == nil {
			return int(parsed.Seconds())
		}
	}
	return fallback
}

func clamp(value, low, high int) int {
	if value < low {
		return low
	}
	if value > high {
		return high
	}
	return value
}
