package infra

import (
	"context"
	"database/sql"
	"errors"
	"time"
)

// 本文件只读查询 agenda-sync 模块物化后的清单与课表数据，供 OpenClaw 原生模块工具使用。
// 不修改同步模块的任何写入路径。

type AgendaItemRow struct {
	ID           string     `json:"id" gorm:"column:id"`
	Type         string     `json:"type" gorm:"column:type"`
	Title        string     `json:"title" gorm:"column:title"`
	Notes        string     `json:"notes" gorm:"column:notes"`
	Location     string     `json:"location" gorm:"column:location"`
	IsCompleted  bool       `json:"is_completed" gorm:"column:is_completed"`
	CompletedAt  *time.Time `json:"completed_at,omitempty" gorm:"column:completed_at"`
	SortOrder    float64    `json:"sort_order" gorm:"column:sort_order"`
	SourceKind   string     `json:"source_kind" gorm:"column:source_kind"`
	SourceRef    string     `json:"source_ref" gorm:"column:source_ref"`
	UpdatedAt    time.Time  `json:"updated_at" gorm:"column:updated_at"`
	StartAt      *time.Time `json:"start_at,omitempty" gorm:"column:start_at"`
	EndAt        *time.Time `json:"end_at,omitempty" gorm:"column:end_at"`
	DeadlineAt   *time.Time `json:"deadline_at,omitempty" gorm:"column:deadline_at"`
	TimetableID  string     `json:"timetable_id,omitempty" gorm:"column:timetable_id"`
	Instructor   string     `json:"instructor,omitempty" gorm:"column:instructor"`
	CourseNature string     `json:"course_nature,omitempty" gorm:"column:course_nature"`
	WeekMeta     string     `json:"week_meta,omitempty" gorm:"column:week_meta"`
}

type TimetableRow struct {
	ID        string    `json:"id" gorm:"column:id"`
	Name      string    `json:"name" gorm:"column:name"`
	Source    string    `json:"source" gorm:"column:source"`
	TermLabel string    `json:"term_label" gorm:"column:term_label"`
	UpdatedAt time.Time `json:"updated_at" gorm:"column:updated_at"`
	Selected  bool      `json:"selected" gorm:"column:selected"`
}

type AgendaItemQuery struct {
	Type             string
	From             *time.Time
	To               *time.Time
	Completed        *bool
	Limit            int
	TimetableID      string
	CoursesOnly      bool
}

func (r *Repository) SyncEnabled(ctx context.Context, userID string) (bool, error) {
	var enabled sql.NullBool
	row := r.db.WithContext(ctx).
		Table("sync_user_allowlist").
		Select("enabled").
		Where("user_id = ?", userID).
		Limit(1).
		Row()
	if err := row.Scan(&enabled); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return false, nil
		}
		return false, err
	}
	return enabled.Valid && enabled.Bool, nil
}

func (r *Repository) ListAgendaItems(ctx context.Context, userID string, query AgendaItemQuery) ([]AgendaItemRow, error) {
	limit := query.Limit
	if limit <= 0 {
		limit = 50
	}
	if limit > 100 {
		limit = 100
	}
	conditions := "a.user_id = ? AND a.deleted_at IS NULL"
	args := []any{userID}
	if query.Type != "" {
		conditions += " AND a.type = ?"
		args = append(args, query.Type)
	}
	if query.Completed != nil {
		conditions += " AND a.is_completed = ?"
		args = append(args, *query.Completed)
	}
	if query.TimetableID != "" {
		conditions += " AND c.timetable_id = ?"
		args = append(args, query.TimetableID)
	}
	if query.CoursesOnly {
		conditions += " AND a.type = 'course'"
	}
	raw := `
		SELECT a.id, a.type, a.title, a.notes, a.location, a.is_completed, a.completed_at,
			a.sort_order, a.source_kind, a.source_ref, a.updated_at,
			COALESCE(s.start_at, c.start_at) AS start_at,
			COALESCE(s.end_at, c.end_at) AS end_at,
			t.deadline_at AS deadline_at,
			COALESCE(c.timetable_id, '') AS timetable_id,
			COALESCE(c.instructor, '') AS instructor,
			COALESCE(c.course_nature, '') AS course_nature,
			COALESCE(c.week_meta, '') AS week_meta
		FROM sync_agenda_items a
		LEFT JOIN sync_schedule_item_details s ON s.user_id = a.user_id AND s.item_id = a.id
		LEFT JOIN sync_task_item_details t ON t.user_id = a.user_id AND t.item_id = a.id
		LEFT JOIN sync_course_item_details c ON c.user_id = a.user_id AND c.item_id = a.id
		WHERE ` + conditions + `
		ORDER BY COALESCE(s.start_at, c.start_at, t.deadline_at, a.updated_at) ASC
		LIMIT ?`
	args = append(args, limit)
	var rows []AgendaItemRow
	if err := r.db.WithContext(ctx).Raw(raw, args...).Scan(&rows).Error; err != nil {
		return nil, err
	}
	return filterAgendaRows(rows, query.From, query.To), nil
}

func filterAgendaRows(rows []AgendaItemRow, from, to *time.Time) []AgendaItemRow {
	if from == nil && to == nil {
		return rows
	}
	result := make([]AgendaItemRow, 0, len(rows))
	for _, row := range rows {
		if row.StartAt != nil && row.EndAt != nil {
			if (from == nil || row.EndAt.After(*from)) && (to == nil || row.StartAt.Before(*to)) {
				result = append(result, row)
				continue
			}
		}
		if row.DeadlineAt != nil {
			if (from == nil || !row.DeadlineAt.Before(*from)) && (to == nil || !row.DeadlineAt.After(*to)) {
				result = append(result, row)
				continue
			}
		}
		if row.StartAt == nil && row.DeadlineAt == nil {
			if (from == nil || !row.UpdatedAt.Before(*from)) && (to == nil || !row.UpdatedAt.After(*to)) {
				result = append(result, row)
			}
		}
	}
	return result
}

func (r *Repository) ListTimetables(ctx context.Context, userID string) ([]TimetableRow, error) {
	raw := `
		SELECT t.id, t.name, t.source, t.term_label, t.updated_at,
			EXISTS(
				SELECT 1 FROM sync_selected_course_timetables s
				WHERE s.user_id = t.user_id AND s.timetable_id = t.id
			) AS selected
		FROM sync_course_timetables t
		WHERE t.user_id = ? AND t.deleted_at IS NULL
		ORDER BY t.created_at ASC`
	var rows []TimetableRow
	if err := r.db.WithContext(ctx).Raw(raw, userID).Scan(&rows).Error; err != nil {
		return nil, err
	}
	return rows, nil
}

func (r *Repository) ListCourseItems(ctx context.Context, userID string, query AgendaItemQuery) ([]AgendaItemRow, error) {
	query.CoursesOnly = true
	return r.ListAgendaItems(ctx, userID, query)
}
