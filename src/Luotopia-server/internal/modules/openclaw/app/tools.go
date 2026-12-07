package app

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"sort"
	"strings"
	"time"

	infoapp "github.com/openwhu/luotopia/server/internal/modules/info/app"
	infodomain "github.com/openwhu/luotopia/server/internal/modules/info/domain"
	coursereviewapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/app"
	coursereviewdomain "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/domain"
	schoolapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/app"
	studymaterialsapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/app"
	studymaterialsdomain "github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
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
	ErrCodeLoginRequired       = "login_required"
	ErrCodePermissionDenied    = "permission_denied"
	ErrCodeInvalidArgument     = "invalid_argument"
	ErrCodeNotFound            = "not_found"
	ErrCodeUpstreamUnavailable = "upstream_unavailable"
	ErrCodeTimeout             = "timeout"
	ErrCodeInternal            = "internal_error"
	ErrCodeAppOffline          = "app_offline"
	ErrCodeAppTimeout          = "app_timeout"
	ErrCodeAppError            = "app_error"
)

func invalidArgument(message string) *ToolError {
	return &ToolError{Code: ErrCodeInvalidArgument, Message: message}
}

func internalError(message string) *ToolError {
	return &ToolError{Code: ErrCodeInternal, Message: message}
}

// ToolDeps 是校园工具依赖的现有模块服务。
type ToolDeps struct {
	Weather        *weatherapp.Service
	Notifications  *notiapp.Service
	School         *schoolapp.Service
	CourseReview   *coursereviewapp.Service
	Info           *infoapp.Service
	StudyMaterials *studymaterialsapp.Service
	AppTools       *AppToolService
	WHU            *whufetch.Client
}

type toolHandler func(ctx context.Context, userID string, params map[string]any) (any, *ToolError)

// ToolRegistry 是服务端封装工具的统一注册与执行入口。
type ToolRegistry struct {
	repo        *infra.Repository
	deps        ToolDeps
	handlers    map[string]toolHandler
	log         *slog.Logger
	allowWrites bool
}

func NewToolRegistry(deps ToolDeps, repo *infra.Repository, log *slog.Logger, allowWrites bool) *ToolRegistry {
	registry := &ToolRegistry{repo: repo, deps: deps, log: log, allowWrites: allowWrites, handlers: map[string]toolHandler{}}
	registry.register("weather_current", registry.weatherCurrent)
	registry.register("notifications_list", registry.notificationsList)
	registry.register("agenda_list_items", registry.agendaListItems)
	registry.register("timetable_list", registry.timetableList)
	registry.register("timetable_courses", registry.timetableCourses)
	registry.register("info_list_feeds", registry.infoListFeeds)
	registry.register("info_list_articles", registry.infoListArticles)
	registry.register("info_get_article", registry.infoGetArticle)
	registry.register("study_materials_overview", registry.studyMaterialsOverview)
	registry.register("study_materials_courses", registry.studyMaterialsCourses)
	registry.register("study_materials_entries", registry.studyMaterialsEntries)
	registry.register("study_materials_entry", registry.studyMaterialsEntry)
	registry.register("study_materials_search", registry.studyMaterialsSearch)
	registry.register("school_timetable_search_courses", registry.schoolTimetableSearch)
	registry.register("course_review_subject", registry.courseReviewSubject)
	registry.register("course_review_list_reviews", registry.courseReviewListReviews)
	registry.register("timetable_current", registry.timetableCurrent)
	registry.register("scores_list", registry.scoresList)
	registry.register("classroom_search", registry.classroomSearch)
	registry.register("classroom_filters", registry.classroomFilters)
	registry.register("school_timetable_terms", registry.schoolTimetableTerms)
	registry.register("school_timetable_class_detail", registry.schoolTimetableClassDetail)
	registry.register("scores_summary", registry.scoresSummary)
	registry.register("timetable_import_preview", registry.timetableImportPreview)
	registry.register("sports_projects", registry.sportsProjects)
	registry.register("sports_venues", registry.sportsVenues)
	registry.register("sports_availability", registry.sportsAvailability)
	registry.register("sports_orders", registry.sportsOrders)
	registry.register("sports_rules", registry.sportsRules)
	registry.register("sports_bulletins", registry.sportsBulletins)
	registry.register("sports_blacklist", registry.sportsBlacklist)
	registry.register("sports_cancel_order", registry.sportsCancelOrder)
	registry.register("sports_apply_refund", registry.sportsApplyRefund)
	registry.register("sports_delete_order", registry.sportsDeleteOrder)
	registry.register("app_open", registry.appOpen)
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

func mapInfoError(err error) *ToolError {
	switch {
	case errors.Is(err, infodomain.ErrNotFound):
		return &ToolError{Code: ErrCodeNotFound, Message: "信息源或文章不存在。"}
	case errors.Is(err, infodomain.ErrInvalidCursor),
		errors.Is(err, infodomain.ErrInvalidSourceArgument):
		return invalidArgument("信息源查询参数无效。")
	default:
		return internalError("信息源服务异常。")
	}
}

func mapStudyMaterialsError(err error) *ToolError {
	switch {
	case errors.Is(err, studymaterialsdomain.ErrNotFound):
		return &ToolError{Code: ErrCodeNotFound, Message: "学习资料不存在。"}
	case errors.Is(err, studymaterialsapp.ErrInvalidPath):
		return invalidArgument("学习资料路径无效。")
	case errors.Is(err, studymaterialsapp.ErrStorageDisabled):
		return &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "学习资料存储未配置。"}
	default:
		return internalError("学习资料服务异常。")
	}
}

func (r *ToolRegistry) infoListFeeds(ctx context.Context, _ string, _ map[string]any) (any, *ToolError) {
	if r.deps.Info == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "信息源模块未启用。"}
	}
	feeds, err := r.deps.Info.ListFeeds(ctx)
	if err != nil {
		return nil, mapInfoError(err)
	}
	return map[string]any{"items": feeds, "count": len(feeds)}, nil
}

func (r *ToolRegistry) infoListArticles(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.Info == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "信息源模块未启用。"}
	}
	feedID := strings.TrimSpace(paramString(params, "feed_id"))
	platform := strings.TrimSpace(paramString(params, "platform"))
	query := paramString(params, "q")
	cursor := paramString(params, "cursor")
	limit := clamp(paramInt(params, "limit", 20), 1, 50)
	if feedID != "" {
		items, next, err := r.deps.Info.ListFeedArticles(ctx, feedID, query, cursor, limit)
		if err != nil {
			return nil, mapInfoError(err)
		}
		return map[string]any{"feed_id": feedID, "items": items, "next_cursor": next}, nil
	}
	items, next, err := r.deps.Info.ListTimeline(ctx, platform, "", query, cursor, limit)
	if err != nil {
		return nil, mapInfoError(err)
	}
	return map[string]any{"platform": platform, "items": items, "next_cursor": next}, nil
}

func (r *ToolRegistry) infoGetArticle(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.Info == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "信息源模块未启用。"}
	}
	articleID := int64(paramInt(params, "article_id", 0))
	if articleID <= 0 {
		return nil, invalidArgument("缺少 article_id。")
	}
	article, err := r.deps.Info.GetArticle(ctx, articleID)
	if err != nil {
		return nil, mapInfoError(err)
	}
	return article, nil
}

func (r *ToolRegistry) studyMaterialsOverview(ctx context.Context, _ string, _ map[string]any) (any, *ToolError) {
	if r.deps.StudyMaterials == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "学习资料模块未启用。"}
	}
	overview, err := r.deps.StudyMaterials.Overview(ctx)
	if err != nil {
		return nil, mapStudyMaterialsError(err)
	}
	return overview, nil
}

func (r *ToolRegistry) studyMaterialsCourses(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.StudyMaterials == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "学习资料模块未启用。"}
	}
	offset := paramInt(params, "offset", 0)
	if offset < 0 {
		offset = 0
	}
	limit := clamp(paramInt(params, "limit", 20), 1, 50)
	courses, hasMore, err := r.deps.StudyMaterials.ListCourses(
		ctx,
		paramString(params, "category"),
		paramString(params, "q"),
		offset,
		limit,
	)
	if err != nil {
		return nil, mapStudyMaterialsError(err)
	}
	return map[string]any{
		"courses": courses, "count": len(courses), "has_more": hasMore,
		"offset": offset, "limit": limit,
	}, nil
}

func (r *ToolRegistry) studyMaterialsEntries(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.StudyMaterials == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "学习资料模块未启用。"}
	}
	courseID := strings.TrimSpace(paramString(params, "course_id"))
	if courseID == "" {
		return nil, invalidArgument("缺少 course_id。")
	}
	entries, err := r.deps.StudyMaterials.ListEntries(ctx, courseID, paramString(params, "parent"))
	if err != nil {
		return nil, mapStudyMaterialsError(err)
	}
	return map[string]any{"course_id": courseID, "items": entries, "count": len(entries)}, nil
}

func (r *ToolRegistry) studyMaterialsEntry(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.StudyMaterials == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "学习资料模块未启用。"}
	}
	courseID := strings.TrimSpace(paramString(params, "course_id"))
	path := strings.TrimSpace(paramString(params, "path"))
	if courseID == "" || path == "" {
		return nil, invalidArgument("需要 course_id 与 path。")
	}
	entry, err := r.deps.StudyMaterials.GetEntry(ctx, courseID, path)
	if err != nil {
		return nil, mapStudyMaterialsError(err)
	}
	return entry, nil
}

func (r *ToolRegistry) studyMaterialsSearch(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.deps.StudyMaterials == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "学习资料模块未启用。"}
	}
	query := strings.TrimSpace(paramString(params, "q"))
	if query == "" {
		return nil, invalidArgument("缺少 q。")
	}
	result, err := r.deps.StudyMaterials.Search(
		ctx,
		query,
		paramString(params, "category"),
		clamp(paramInt(params, "limit", 20), 1, 50),
	)
	if err != nil {
		return nil, mapStudyMaterialsError(err)
	}
	return result, nil
}

var campusZone = time.FixedZone("CST", 8*3600)

func (r *ToolRegistry) syncEnabled(ctx context.Context, userID string) (bool, *ToolError) {
	if r.repo == nil {
		return false, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "同步模块未启用。"}
	}
	enabled, err := r.repo.SyncEnabled(ctx, userID)
	if err != nil {
		return false, internalError("读取同步状态失败。")
	}
	return enabled, nil
}

// appFallback 在服务端没有同步数据时，把同一模块的读取委托给 App 本地工具。
func (r *ToolRegistry) appFallback(ctx context.Context, userID, tool string, params map[string]any) (any, *ToolError) {
	if r.deps.AppTools == nil {
		return nil, &ToolError{
			Code:    ErrCodePermissionDenied,
			Message: "该账号未开通跨端同步，且 App 工具桥未启用。",
		}
	}
	return r.deps.AppTools.Invoke(ctx, userID, tool, params)
}

func (r *ToolRegistry) agendaListItems(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	enabled, toolErr := r.syncEnabled(ctx, userID)
	if toolErr != nil {
		return nil, toolErr
	}
	if !enabled {
		return r.appFallback(ctx, userID, "app_agenda_list", params)
	}
	from, err := parseAgendaTime(paramString(params, "from"), false)
	if err != nil {
		return nil, invalidArgument("from 时间格式应为 RFC3339 或 YYYY-MM-DD。")
	}
	to, err := parseAgendaTime(paramString(params, "to"), true)
	if err != nil {
		return nil, invalidArgument("to 时间格式应为 RFC3339 或 YYYY-MM-DD。")
	}
	itemType := strings.TrimSpace(paramString(params, "type"))
	if itemType != "" && itemType != "task" && itemType != "schedule" && itemType != "memo" && itemType != "course" {
		return nil, invalidArgument("type 必须是 task、schedule、memo 或 course。")
	}
	completed, hasCompleted := params["completed"].(bool)
	var completedPtr *bool
	if hasCompleted {
		completedPtr = &completed
	}
	items, err := r.repo.ListAgendaItems(ctx, userID, infra.AgendaItemQuery{
		Type:      itemType,
		From:      from,
		To:        to,
		Completed: completedPtr,
		Limit:     clamp(paramInt(params, "limit", 50), 1, 100),
	})
	if err != nil {
		return nil, internalError("读取清单失败。")
	}
	return map[string]any{"items": items, "count": len(items)}, nil
}

func (r *ToolRegistry) timetableList(ctx context.Context, userID string, _ map[string]any) (any, *ToolError) {
	enabled, toolErr := r.syncEnabled(ctx, userID)
	if toolErr != nil {
		return nil, toolErr
	}
	if !enabled {
		return r.appFallback(ctx, userID, "app_timetable_list", map[string]any{})
	}
	items, err := r.repo.ListTimetables(ctx, userID)
	if err != nil {
		return nil, internalError("读取课表列表失败。")
	}
	return map[string]any{"items": items, "count": len(items)}, nil
}

func (r *ToolRegistry) timetableCourses(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	enabled, toolErr := r.syncEnabled(ctx, userID)
	if toolErr != nil {
		return nil, toolErr
	}
	if !enabled {
		return r.appFallback(ctx, userID, "app_timetable_courses", params)
	}
	from, err := parseAgendaTime(paramString(params, "from"), false)
	if err != nil {
		return nil, invalidArgument("from 时间格式应为 RFC3339 或 YYYY-MM-DD。")
	}
	to, err := parseAgendaTime(paramString(params, "to"), true)
	if err != nil {
		return nil, invalidArgument("to 时间格式应为 RFC3339 或 YYYY-MM-DD。")
	}
	timetableID := strings.TrimSpace(paramString(params, "timetable_id"))
	items, err := r.repo.ListCourseItems(ctx, userID, infra.AgendaItemQuery{
		From:        from,
		To:          to,
		TimetableID: timetableID,
		Limit:       clamp(paramInt(params, "limit", 100), 1, 300),
	})
	if err != nil {
		return nil, internalError("读取课表课程失败。")
	}
	return map[string]any{
		"timetable_id": timetableID,
		"items":        items,
		"count":        len(items),
	}, nil
}

func parseAgendaTime(raw string, endOfDay bool) (*time.Time, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return nil, nil
	}
	if parsed, err := time.Parse(time.RFC3339, raw); err == nil {
		utc := parsed.UTC()
		return &utc, nil
	}
	if parsed, err := time.ParseInLocation("2006-01-02", raw, campusZone); err == nil {
		if endOfDay {
			parsed = parsed.Add(24 * time.Hour)
		}
		utc := parsed.UTC()
		return &utc, nil
	}
	return nil, fmt.Errorf("invalid time %q", raw)
}

func (r *ToolRegistry) latestSchoolTermKey(ctx context.Context) string {
	if r.deps.School == nil {
		return ""
	}
	terms, err := r.deps.School.ListTerms(ctx)
	if err != nil || len(terms) == 0 {
		return ""
	}
	return terms[0].TermKey
}

func (r *ToolRegistry) schoolTimetableSearch(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.repo == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "全校课表模块未启用。"}
	}
	termKey := strings.TrimSpace(paramString(params, "term_key"))
	if termKey == "" {
		termKey = r.latestSchoolTermKey(ctx)
	}
	if termKey == "" {
		return nil, invalidArgument("缺少 term_key，且服务端没有可用的全校课表学期。")
	}
	offset := paramInt(params, "offset", 0)
	if offset < 0 {
		offset = 0
	}
	query := infra.SchoolOfferingsQuery{
		TermKey:             termKey,
		Keyword:             paramString(params, "keyword"),
		CourseName:          paramString(params, "course_name"),
		Teacher:             paramString(params, "teacher"),
		TeachingClass:       paramString(params, "teaching_class"),
		OpenDepartment:      paramString(params, "open_department"),
		StudentCollege:      paramString(params, "student_college"),
		Grade:               paramString(params, "grade"),
		Major:               paramString(params, "major"),
		CourseCategory:      paramString(params, "course_category"),
		DepartmentOrCollege: paramString(params, "department_or_college"),
		OpenType:            paramString(params, "open_type"),
		CourseNature:        paramString(params, "course_nature"),
		Limit:               clamp(paramInt(params, "limit", 20), 1, 80),
		Offset:              offset,
	}
	items, total, err := r.repo.SearchSchoolCourseHeads(ctx, query)
	if err != nil {
		return nil, internalError("读取全校课表失败。")
	}
	return map[string]any{
		"term_key": termKey,
		"total":    total,
		"offset":   offset,
		"has_more": offset+len(items) < total,
		"items":    items,
	}, nil
}

func (r *ToolRegistry) schoolTimetableTerms(ctx context.Context, _ string, _ map[string]any) (any, *ToolError) {
	if r.deps.School == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "全校课表模块未启用。"}
	}
	terms, err := r.deps.School.ListTerms(ctx)
	if err != nil {
		return nil, internalError("读取学期列表失败。")
	}
	return map[string]any{"items": terms}, nil
}

func (r *ToolRegistry) schoolTimetableClassDetail(ctx context.Context, _ string, params map[string]any) (any, *ToolError) {
	if r.repo == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "全校课表模块未启用。"}
	}
	offeringID := strings.TrimSpace(paramString(params, "offering_id"))
	if offeringID == "" {
		return nil, invalidArgument("缺少 offering_id。")
	}
	termKey := strings.TrimSpace(paramString(params, "term_key"))
	if termKey == "" {
		termKey = r.latestSchoolTermKey(ctx)
	}
	if termKey == "" {
		return nil, invalidArgument("缺少 term_key，且服务端没有可用的全校课表学期。")
	}
	detail, err := r.repo.SchoolClassDetail(ctx, termKey, offeringID)
	if err != nil {
		return nil, internalError("读取教学班详情失败。")
	}
	if detail == nil {
		return nil, &ToolError{Code: ErrCodeNotFound, Message: "教学班不存在。"}
	}
	return detail, nil
}

func (r *ToolRegistry) classroomFilters(ctx context.Context, userID string, _ map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.FetchClassroomFilters(ctx, userID)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func gpaPointFor(score int) float64 {
	switch {
	case score >= 90:
		return 4.0
	case score >= 85:
		return 3.7
	case score >= 82:
		return 3.3
	case score >= 78:
		return 3.0
	case score >= 75:
		return 2.7
	case score >= 72:
		return 2.3
	case score >= 68:
		return 2.0
	case score >= 64:
		return 1.5
	case score >= 60:
		return 1.0
	default:
		return 0
	}
}

type scoreTermSummary struct {
	Year     int     `json:"year"`
	Semester int     `json:"semester"`
	Courses  int     `json:"courses"`
	Credits  float64 `json:"credits"`
	GPA      float64 `json:"gpa"`
}

// scoresSummary 按 App 的 4.0 绩点公式汇总成绩。
func (r *ToolRegistry) scoresSummary(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	year := paramInt(params, "year", 0)
	semester := paramInt(params, "semester", 0)
	result, err := r.deps.WHU.FetchScores(ctx, userID, year, semester)
	if err != nil {
		return nil, mapWhuError(err)
	}
	termCredits := map[int]map[int][2]float64{}
	termCourses := map[int]map[int]int{}
	totalPoints, totalCredits, weightedScoreSum := 0.0, 0.0, 0.0
	included := 0
	for _, item := range result.Items {
		if item.Score < 60 || item.Credit <= 0 {
			continue
		}
		point := gpaPointFor(item.Score)
		if termCredits[item.Year] == nil {
			termCredits[item.Year] = map[int][2]float64{}
			termCourses[item.Year] = map[int]int{}
		}
		acc := termCredits[item.Year][item.Semester]
		acc[0] += point * item.Credit
		acc[1] += item.Credit
		termCredits[item.Year][item.Semester] = acc
		termCourses[item.Year][item.Semester]++
		totalPoints += point * item.Credit
		totalCredits += item.Credit
		weightedScoreSum += float64(item.Score) * item.Credit
		included++
	}
	terms := make([]scoreTermSummary, 0)
	for year, byTerm := range termCredits {
		for semester, acc := range byTerm {
			gpa := 0.0
			if acc[1] > 0 {
				gpa = acc[0] / acc[1]
			}
			terms = append(terms, scoreTermSummary{
				Year: year, Semester: semester, Courses: termCourses[year][semester],
				Credits: acc[1], GPA: gpa,
			})
		}
	}
	for i := 0; i < len(terms); i++ {
		for j := i + 1; j < len(terms); j++ {
			left, right := terms[i], terms[j]
			if right.Year > left.Year || (right.Year == left.Year && right.Semester > left.Semester) {
				terms[i], terms[j] = terms[j], terms[i]
			}
		}
	}
	gpa := 0.0
	average := 0.0
	if totalCredits > 0 {
		gpa = totalPoints / totalCredits
		average = weightedScoreSum / totalCredits
	}
	return map[string]any{
		"course_count":  included,
		"total_credits": totalCredits,
		"gpa":           gpa,
		"average_score": average,
		"terms":         terms,
	}, nil
}

func (r *ToolRegistry) timetableImportPreview(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	year, semester := resolveTerm(params)
	includeDates := paramBool(params, "include_dates", true)
	firstWeekMonday := ""
	if includeDates && r.deps.School != nil {
		termKey := fmt.Sprintf("%d-%d-%d", year, year+1, semester)
		if terms, err := r.deps.School.ListTerms(ctx); err == nil {
			for _, term := range terms {
				if term.TermKey == termKey {
					firstWeekMonday = term.FirstWeekMonday
					break
				}
			}
		}
	}
	preview, err := r.deps.WHU.FetchTimetablePreview(ctx, userID, year, semester, firstWeekMonday)
	if err != nil {
		return nil, mapWhuError(err)
	}
	if !includeDates {
		for i := range preview.Occurrences {
			preview.Occurrences[i].Dates = nil
		}
	}
	return preview, nil
}

func (r *ToolRegistry) sportsProjects(ctx context.Context, userID string, _ map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsProjects(ctx, userID)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) sportsVenues(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsVenues(ctx, userID, strings.TrimSpace(paramString(params, "keyword")), paramInt(params, "venue_id", 0))
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) sportsAvailability(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsAvailability(
		ctx, userID,
		paramInt(params, "sports_type_id", 0),
		paramInt(params, "venue_id", 0),
		paramInt(params, "area_id", 0),
		strings.TrimSpace(paramString(params, "date")),
	)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) sportsOrders(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsOrders(
		ctx, userID,
		strings.TrimSpace(paramString(params, "order_no")),
		paramString(params, "sports_type_title"),
		paramString(params, "status"),
		paramInt(params, "page", 1),
		paramInt(params, "page_size", 10),
	)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) sportsRules(ctx context.Context, userID string, _ map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsRules(ctx, userID)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) sportsBulletins(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsBulletins(ctx, userID, paramInt(params, "page", 1), paramInt(params, "page_size", 10))
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) sportsBlacklist(ctx context.Context, userID string, _ map[string]any) (any, *ToolError) {
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	result, err := r.deps.WHU.SportsBlacklist(ctx, userID)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return result, nil
}

func (r *ToolRegistry) requireWrites() *ToolError {
	if r.allowWrites {
		return nil
	}
	return &ToolError{
		Code:    ErrCodePermissionDenied,
		Message: "写操作未在服务端启用（LUOTOPIA_OPENCLAW_ALLOW_WRITES=false）。",
	}
}

func writeConfirmationNeeded(action, orderNo string) map[string]any {
	return map[string]any{
		"requires_confirmation": true,
		"action":                action,
		"order_no":              orderNo,
		"message":               "写操作需要用户明确同意：请向用户复述操作与订单号，得到确认后以 confirm=true 再次调用。",
	}
}

func (r *ToolRegistry) sportsCancelOrder(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if err := r.requireWrites(); err != nil {
		return nil, err
	}
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	orderNo := strings.TrimSpace(paramString(params, "order_no"))
	if orderNo == "" {
		return nil, invalidArgument("缺少 order_no。")
	}
	if !paramBool(params, "confirm", false) {
		return writeConfirmationNeeded("取消运动场馆订单", orderNo), nil
	}
	result, err := r.deps.WHU.SportsCancelOrder(ctx, userID, orderNo, paramString(params, "remark"))
	if err != nil {
		return nil, mapWhuError(err)
	}
	return map[string]any{"ok": true, "action": "cancel_order", "order_no": orderNo, "result": result}, nil
}

func (r *ToolRegistry) sportsApplyRefund(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if err := r.requireWrites(); err != nil {
		return nil, err
	}
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	orderNo := strings.TrimSpace(paramString(params, "order_no"))
	if orderNo == "" {
		return nil, invalidArgument("缺少 order_no。")
	}
	if !paramBool(params, "confirm", false) {
		return writeConfirmationNeeded("申请运动场馆订单退款", orderNo), nil
	}
	result, err := r.deps.WHU.SportsApplyRefund(ctx, userID, orderNo, paramString(params, "remark"))
	if err != nil {
		return nil, mapWhuError(err)
	}
	return map[string]any{"ok": true, "action": "apply_refund", "order_no": orderNo, "result": result}, nil
}

func (r *ToolRegistry) sportsDeleteOrder(ctx context.Context, userID string, params map[string]any) (any, *ToolError) {
	if err := r.requireWrites(); err != nil {
		return nil, err
	}
	if r.deps.WHU == nil {
		return nil, &ToolError{Code: ErrCodeUpstreamUnavailable, Message: "WHU 抓取模块未启用。"}
	}
	orderNo := strings.TrimSpace(paramString(params, "order_no"))
	if orderNo == "" {
		return nil, invalidArgument("缺少 order_no。")
	}
	if !paramBool(params, "confirm", false) {
		return writeConfirmationNeeded("删除运动场馆订单记录", orderNo), nil
	}
	result, err := r.deps.WHU.SportsDeleteOrder(ctx, userID, orderNo)
	if err != nil {
		return nil, mapWhuError(err)
	}
	return map[string]any{"ok": true, "action": "delete_order", "order_no": orderNo, "result": result}, nil
}

type appOpenTarget struct {
	Path  string
	Title string
}

var appOpenTargets = map[string]appOpenTarget{
	"luojia_ecard":       {Path: "/campus/luojia-ecard", Title: "打开珞珈E卡"},
	"ecard_payment_code": {Path: "/campus/ecard-payment-code", Title: "打开E卡付款码"},
	"seat_reservation":   {Path: "/campus/seat-reservation", Title: "打开自习座位预约"},
	"sports_reservation": {Path: "/campus/sports-reservation", Title: "打开运动场馆预约"},
}

// appOpen 不解锁任何 WebView 能力，只返回 App 内页面的深链，由用户手动打开。
func (r *ToolRegistry) appOpen(_ context.Context, _ string, params map[string]any) (any, *ToolError) {
	target := strings.TrimSpace(paramString(params, "target"))
	entry, ok := appOpenTargets[target]
	if !ok {
		return nil, invalidArgument("target 必须是 luojia_ecard、ecard_payment_code、seat_reservation 或 sports_reservation。")
	}
	url := "luotopia://" + strings.TrimPrefix(entry.Path, "/")
	return map[string]any{
		"url":   url,
		"title": entry.Title,
		"instruction": "请在最终回复中以 Markdown 链接展示 url（例如 [打开珞珈E卡](luotopia://campus/luojia-ecard)）。" +
			"用户点击后会在 App 内打开对应页面；这些页面的实际交互（付款码、选座、下单支付）必须由用户在 App 内完成，不要声称已代为执行。",
	}, nil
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
		case ErrCodeInvalidArgument:
			return invalidArgument(whuErr.Message)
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

func paramBool(params map[string]any, key string, fallback bool) bool {
	if params == nil {
		return fallback
	}
	value, ok := params[key]
	if !ok || value == nil {
		return fallback
	}
	switch typed := value.(type) {
	case bool:
		return typed
	case string:
		return typed == "true" || typed == "1"
	case float64:
		return typed != 0
	default:
		return fallback
	}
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
