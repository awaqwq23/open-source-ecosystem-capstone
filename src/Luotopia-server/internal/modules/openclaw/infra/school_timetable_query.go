package infra

import (
	"context"
	"encoding/json"
	"strings"
)

// 本文件只读查询 school_timetable_entities（全校课表数据集），供 OpenClaw 工具使用。
// 不修改该模块的任何写入路径。

type SchoolOfferingsQuery struct {
	TermKey             string
	Keyword             string
	CourseName          string
	Teacher             string
	TeachingClass       string
	OpenDepartment      string
	StudentCollege      string
	Grade               string
	Major               string
	CourseCategory      string
	DepartmentOrCollege string
	OpenType            string
	CourseNature        string
	Limit               int
	Offset              int
}

type SchoolCourseHeadRow struct {
	ID                  string `json:"id" gorm:"column:id"`
	TermKey             string `json:"term_key" gorm:"column:term_key"`
	CourseID            string `json:"course_id" gorm:"column:course_id"`
	CourseNo            string `json:"course_no" gorm:"column:course_no"`
	CourseName          string `json:"course_name" gorm:"column:course_name"`
	OpenCollege         string `json:"open_college" gorm:"column:open_college"`
	Credits             string `json:"credits" gorm:"column:credits"`
	CourseNature        string `json:"course_nature" gorm:"column:course_nature"`
	CourseCategory      string `json:"course_category" gorm:"column:course_category"`
	OpenType            string `json:"open_type" gorm:"column:open_type"`
	TeachingClassCount  int    `json:"teaching_class_count" gorm:"column:teaching_class_count"`
	TeacherSummary      string `json:"teacher_summary" gorm:"column:teacher_summary"`
	WeekdaySummary      string `json:"weekday_summary" gorm:"column:weekday_summary"`
}

func (r *Repository) likePattern(value string) string {
	return "%" + strings.TrimSpace(value) + "%"
}

// SearchSchoolCourseHeads 按课程头（term_course_id）聚合检索，语义对齐客户端 SQLite 查询。
func (r *Repository) SearchSchoolCourseHeads(ctx context.Context, q SchoolOfferingsQuery) ([]SchoolCourseHeadRow, int, error) {
	conditions := []string{
		"o.entity_type = 'offering'",
		"o.term_key = ?",
	}
	args := []any{q.TermKey}

	if keyword := strings.TrimSpace(q.Keyword); keyword != "" {
		pattern := r.likePattern(keyword)
		conditions = append(conditions, `(
			c.payload_json->>'course_name' ILIKE ? OR c.payload_json->>'course_no' ILIKE ? OR
			o.payload_json->>'search_text' ILIKE ? OR o.payload_json->>'open_college' ILIKE ? OR
			o.payload_json->>'teaching_class_name' ILIKE ? OR o.payload_json->>'course_nature' ILIKE ? OR
			o.payload_json->>'course_category' ILIKE ?
		)`)
		for i := 0; i < 7; i++ {
			args = append(args, pattern)
		}
	}

	advanced := []string{}
	addLike := func(expr, value string) {
		value = strings.TrimSpace(value)
		if value == "" {
			return
		}
		advanced = append(advanced, expr+" ILIKE ?")
		args = append(args, r.likePattern(value))
	}
	addEquals := func(expr, value string) {
		value = strings.TrimSpace(value)
		if value == "" {
			return
		}
		advanced = append(advanced, expr+" = ?")
		args = append(args, value)
	}
	addLike("cc_sub.payload_json->>'course_name'", q.CourseName)
	addLike("t.payload_json->>'name'", q.Teacher)
	addLike("sub.payload_json->>'teaching_class_name'", q.TeachingClass)
	addEquals("sub.payload_json->>'open_college'", q.OpenDepartment)
	addEquals("aud.payload_json->>'plan_college'", q.StudentCollege)
	addLike("aud.payload_json->>'grade'", q.Grade)
	addLike("aud.payload_json->>'major'", q.Major)
	addEquals("sub.payload_json->>'course_category'", q.CourseCategory)
	if departmentOrCollege := strings.TrimSpace(q.DepartmentOrCollege); departmentOrCollege != "" {
		advanced = append(advanced, "(sub.payload_json->>'open_college' = ? OR aud.payload_json->>'plan_college' = ?)")
		args = append(args, departmentOrCollege, departmentOrCollege)
	}
	addEquals("sub.payload_json->>'open_type'", q.OpenType)
	addEquals("sub.payload_json->>'course_nature'", q.CourseNature)

	if len(advanced) > 0 {
		conditions = append(conditions, `EXISTS (
			SELECT 1
			FROM school_timetable_entities sub
			JOIN school_timetable_entities cc_sub
				ON cc_sub.entity_type = 'course' AND cc_sub.entity_id = sub.payload_json->>'course_id'
			LEFT JOIN school_timetable_entities aud
				ON aud.entity_type = 'audience' AND aud.payload_json->>'offering_id' = sub.entity_id
			LEFT JOIN school_timetable_entities ot
				ON ot.entity_type = 'offering_teacher' AND ot.payload_json->>'offering_id' = sub.entity_id
			LEFT JOIN school_timetable_entities t
				ON t.entity_type = 'teacher' AND t.entity_id = ot.payload_json->>'teacher_id'
			WHERE sub.entity_type = 'offering' AND sub.term_key = o.term_key
				AND sub.payload_json->>'term_course_id' = o.payload_json->>'term_course_id'
				AND `+strings.Join(advanced, " AND ")+`
		)`)
	}

	from := `
		FROM school_timetable_entities o
		JOIN school_timetable_entities c
			ON c.entity_type = 'course' AND c.entity_id = o.payload_json->>'course_id'
		LEFT JOIN (
			SELECT ot.payload_json->>'offering_id' AS offering_id, t.payload_json->>'name' AS teacher_name
			FROM school_timetable_entities ot
			JOIN school_timetable_entities t
				ON t.entity_type = 'teacher' AND t.entity_id = ot.payload_json->>'teacher_id'
			WHERE ot.entity_type = 'offering_teacher'
		) tt ON tt.offering_id = o.entity_id
		LEFT JOIN (
			SELECT m.payload_json->>'offering_id' AS offering_id,
				NULLIF(m.payload_json->>'weekday_label', '') AS weekday_label
			FROM school_timetable_entities m
			WHERE m.entity_type = 'meeting'
		) mm ON mm.offering_id = o.entity_id AND mm.weekday_label IS NOT NULL
	`
	where := " WHERE " + strings.Join(conditions, " AND ")

	if q.Limit <= 0 || q.Limit > 80 {
		q.Limit = 80
	}
	if q.Offset < 0 {
		q.Offset = 0
	}

	orderArgs := []any{}
	order := "teaching_class_count DESC, course_name ASC"
	if keyword := strings.TrimSpace(q.Keyword); keyword != "" {
		order = `CASE
			WHEN c.payload_json->>'course_name' = ? OR c.payload_json->>'course_no' = ? THEN 0
			WHEN c.payload_json->>'course_name' ILIKE ? OR c.payload_json->>'course_no' ILIKE ? THEN 1
			ELSE 2
		END, teaching_class_count DESC, course_name ASC`
		orderArgs = append(orderArgs, keyword, keyword, keyword+"%", keyword+"%")
	}

	query := `
		SELECT
			o.payload_json->>'term_course_id' AS id,
			o.term_key AS term_key,
			o.payload_json->>'course_id' AS course_id,
			COALESCE(c.payload_json->>'course_no', '') AS course_no,
			COALESCE(c.payload_json->>'course_name', '') AS course_name,
			COALESCE(o.payload_json->>'open_college', '') AS open_college,
			COALESCE(c.payload_json->>'credits', '') AS credits,
			COALESCE(o.payload_json->>'course_nature', '') AS course_nature,
			COALESCE(o.payload_json->>'course_category', '') AS course_category,
			COALESCE(o.payload_json->>'open_type', '') AS open_type,
			COUNT(*) AS teaching_class_count,
			COALESCE(string_agg(DISTINCT tt.teacher_name, '、'), '') AS teacher_summary,
			COALESCE(string_agg(DISTINCT mm.weekday_label, '、'), '') AS weekday_summary
		` + from + where + `
		GROUP BY o.entity_id, o.term_key, o.payload_json->>'term_course_id', o.payload_json->>'course_id',
			c.payload_json->>'course_no', c.payload_json->>'course_name',
			o.payload_json->>'open_college', c.payload_json->>'credits',
			o.payload_json->>'course_nature', o.payload_json->>'course_category', o.payload_json->>'open_type'
		ORDER BY ` + order + `
		LIMIT ? OFFSET ?`
	queryArgs := append(append(append([]any{}, args...), orderArgs...), q.Limit, q.Offset)

	var rows []SchoolCourseHeadRow
	if err := r.db.WithContext(ctx).Raw(query, queryArgs...).Scan(&rows).Error; err != nil {
		return nil, 0, err
	}

	countQuery := `SELECT COUNT(DISTINCT o.payload_json->>'term_course_id') ` + from + where
	var total int64
	if err := r.db.WithContext(ctx).Raw(countQuery, args...).Scan(&total).Error; err != nil {
		return nil, 0, err
	}
	return rows, int(total), nil
}

type schoolTeacherRow struct {
	Role    string `gorm:"column:role"`
	Title   string `gorm:"column:title"`
	Ordinal int    `gorm:"column:ordinal"`
	Name    string `gorm:"column:name"`
}

// SchoolClassDetail 返回教学班详情（课头、教师、排课、面向对象）。
func (r *Repository) SchoolClassDetail(ctx context.Context, termKey, offeringID string) (map[string]any, error) {
	var offeringPayload string
	if err := r.db.WithContext(ctx).Raw(
		`SELECT payload_json FROM school_timetable_entities WHERE entity_type = 'offering' AND entity_id = ? AND term_key = ?`,
		offeringID, termKey,
	).Scan(&offeringPayload).Error; err != nil {
		return nil, err
	}
	if offeringPayload == "" {
		return nil, nil
	}
	var offering map[string]any
	if err := json.Unmarshal([]byte(offeringPayload), &offering); err != nil {
		return nil, err
	}

	var coursePayload string
	if courseID, _ := offering["course_id"].(string); courseID != "" {
		_ = r.db.WithContext(ctx).Raw(
			`SELECT payload_json FROM school_timetable_entities WHERE entity_type = 'course' AND entity_id = ?`,
			courseID,
		).Scan(&coursePayload).Error
	}
	var course map[string]any
	if coursePayload != "" {
		_ = json.Unmarshal([]byte(coursePayload), &course)
	}

	var teachers []schoolTeacherRow
	_ = r.db.WithContext(ctx).Raw(`
		SELECT COALESCE(ot.payload_json->>'role', '') AS role,
			COALESCE(ot.payload_json->>'title', '') AS title,
			COALESCE((ot.payload_json->>'ordinal')::int, 0) AS ordinal,
			COALESCE(t.payload_json->>'name', '') AS name
		FROM school_timetable_entities ot
		JOIN school_timetable_entities t
			ON t.entity_type = 'teacher' AND t.entity_id = ot.payload_json->>'teacher_id'
		WHERE ot.entity_type = 'offering_teacher' AND ot.payload_json->>'offering_id' = ?
		ORDER BY role ASC, ordinal ASC
	`, offeringID).Scan(&teachers).Error

	meetings := r.payloadList(ctx, "meeting", offeringID)
	audiences := r.payloadList(ctx, "audience", offeringID)

	result := map[string]any{
		"term_key":  termKey,
		"offering":  offering,
		"course":    course,
		"teachers":  teachers,
		"meetings":  meetings,
		"audiences": audiences,
	}
	return result, nil
}

func (r *Repository) payloadList(ctx context.Context, entityType, offeringID string) []map[string]any {
	var payloads []string
	_ = r.db.WithContext(ctx).Raw(
		`SELECT payload_json FROM school_timetable_entities WHERE entity_type = ? AND payload_json->>'offering_id' = ?`,
		entityType, offeringID,
	).Scan(&payloads).Error
	result := make([]map[string]any, 0, len(payloads))
	for _, payload := range payloads {
		var item map[string]any
		if err := json.Unmarshal([]byte(payload), &item); err == nil {
			result = append(result, item)
		}
	}
	return result
}
