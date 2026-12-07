package infra

import (
	"context"
	"errors"
	"strings"
	"time"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
)

type GormRepository struct {
	db *gorm.DB
}

func NewGormRepository(db *gorm.DB) *GormRepository {
	return &GormRepository{db: db}
}

type courseModel struct {
	ID             string     `gorm:"primaryKey;column:id"`
	Category       string     `gorm:"column:category"`
	Name           string     `gorm:"column:name"`
	Path           string     `gorm:"column:path"`
	Asset          string     `gorm:"column:asset"`
	FileCount      int        `gorm:"column:file_count"`
	TotalBytes     int64      `gorm:"column:total_bytes"`
	ReadmeText     string     `gorm:"column:readme_text"`
	AssetUpdatedAt *time.Time `gorm:"column:asset_updated_at"`
	AssetDigest    string     `gorm:"column:asset_digest"`
	SyncedAt       time.Time  `gorm:"column:synced_at"`
	CreatedAt      time.Time  `gorm:"column:created_at"`
	UpdatedAt      time.Time  `gorm:"column:updated_at"`
}

func (courseModel) TableName() string { return "study_materials_courses" }

type entryModel struct {
	CourseID string `gorm:"column:course_id"`
	Path     string `gorm:"column:path"`
	Parent   string `gorm:"column:parent"`
	Name     string `gorm:"column:name"`
	IsDir    bool   `gorm:"column:is_dir"`
	Size     int64  `gorm:"column:size"`
	Ext      string `gorm:"column:ext"`
}

func (entryModel) TableName() string { return "study_materials_entries" }

type categoryAggregate struct {
	Category    string
	CourseCount int
	FileCount   int64
}

func (r *GormRepository) Overview(ctx context.Context) (domain.Overview, error) {
	var categories []categoryAggregate
	err := r.db.WithContext(ctx).Raw(`
SELECT category, COUNT(*) AS course_count, COALESCE(SUM(file_count), 0) AS file_count
FROM study_materials_courses
GROUP BY category
ORDER BY CASE category WHEN '专业课' THEN 0 WHEN '公共必修' THEN 1 WHEN '公共选修' THEN 2 ELSE 9 END, category
`).Scan(&categories).Error
	if err != nil {
		return domain.Overview{}, err
	}
	var totals struct {
		CourseCount int
		FileCount   int64
		TotalBytes  int64
		UpdatedAt   *time.Time
	}
	err = r.db.WithContext(ctx).Raw(`
SELECT COUNT(*) AS course_count,
       COALESCE(SUM(file_count), 0) AS file_count,
       COALESCE(SUM(total_bytes), 0) AS total_bytes,
       MAX(updated_at) AS updated_at
FROM study_materials_courses
`).Scan(&totals).Error
	if err != nil {
		return domain.Overview{}, err
	}
	overview := domain.Overview{
		Categories:  make([]domain.Category, 0, len(categories)),
		CourseCount: totals.CourseCount,
		FileCount:   totals.FileCount,
		TotalBytes:  totals.TotalBytes,
		UpdatedAt:   totals.UpdatedAt,
	}
	for _, item := range categories {
		overview.Categories = append(overview.Categories, domain.Category{
			Key:         item.Category,
			CourseCount: item.CourseCount,
			FileCount:   item.FileCount,
		})
	}
	return overview, nil
}

func (r *GormRepository) ListCourses(ctx context.Context, category, query string, offset, limit int) ([]domain.Course, bool, error) {
	tx := r.db.WithContext(ctx).Model(&courseModel{})
	if category != "" {
		tx = tx.Where("category = ?", category)
	}
	if query != "" {
		like := "%" + query + "%"
		tx = tx.Where("(name ILIKE ? OR path ILIKE ?)", like, like)
	}
	var rows []courseModel
	if err := tx.Order("category ASC, name ASC").Offset(offset).Limit(limit + 1).Find(&rows).Error; err != nil {
		return nil, false, err
	}
	hasMore := len(rows) > limit
	if hasMore {
		rows = rows[:limit]
	}
	courses := make([]domain.Course, 0, len(rows))
	for _, row := range rows {
		courses = append(courses, row.toDomain())
	}
	return courses, hasMore, nil
}

func (r *GormRepository) GetCourse(ctx context.Context, id string) (domain.Course, error) {
	var row courseModel
	err := r.db.WithContext(ctx).Where("id = ?", id).First(&row).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return domain.Course{}, domain.ErrNotFound
	}
	if err != nil {
		return domain.Course{}, err
	}
	return row.toDomain(), nil
}

func (r *GormRepository) ListEntries(ctx context.Context, courseID, parent string) ([]domain.Entry, error) {
	var rows []entryModel
	err := r.db.WithContext(ctx).
		Where("course_id = ? AND parent = ?", courseID, parent).
		Order("is_dir DESC, name ASC").
		Find(&rows).Error
	if err != nil {
		return nil, err
	}
	entries := make([]domain.Entry, 0, len(rows))
	for _, row := range rows {
		entries = append(entries, domain.Entry{
			CourseID: row.CourseID,
			Path:     row.Path,
			Parent:   row.Parent,
			Name:     row.Name,
			IsDir:    row.IsDir,
			Size:     row.Size,
			Ext:      row.Ext,
		})
	}
	return entries, nil
}

func (r *GormRepository) GetEntry(ctx context.Context, courseID, entryPath string) (domain.Entry, error) {
	var row entryModel
	err := r.db.WithContext(ctx).
		Where("course_id = ? AND path = ?", courseID, entryPath).
		First(&row).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return domain.Entry{}, domain.ErrNotFound
	}
	if err != nil {
		return domain.Entry{}, err
	}
	return domain.Entry{
		CourseID: row.CourseID,
		Path:     row.Path,
		Parent:   row.Parent,
		Name:     row.Name,
		IsDir:    row.IsDir,
		Size:     row.Size,
		Ext:      row.Ext,
	}, nil
}

func (r *GormRepository) Search(ctx context.Context, query, category string, limit int) (domain.SearchResult, error) {
	result := domain.SearchResult{Courses: []domain.Course{}, Files: []domain.SearchFile{}}
	like := "%" + query + "%"

	courseTx := r.db.WithContext(ctx).Model(&courseModel{}).
		Where("(name ILIKE ? OR path ILIKE ?)", like, like)
	if category != "" {
		courseTx = courseTx.Where("category = ?", category)
	}
	var courses []courseModel
	if err := courseTx.Order("category ASC, name ASC").Limit(8).Find(&courses).Error; err != nil {
		return domain.SearchResult{}, err
	}
	for _, row := range courses {
		result.Courses = append(result.Courses, row.toDomain())
	}

	var rows []struct {
		CourseID   string
		CourseName string
		Category   string
		Path       string
		Name       string
		Size       int64
		Ext        string
	}
	fileTx := r.db.WithContext(ctx).
		Table("study_materials_entries AS e").
		Select("e.course_id, c.name AS course_name, c.category, e.path, e.name, e.size, e.ext").
		Joins("JOIN study_materials_courses c ON c.id = e.course_id").
		Where("e.is_dir = ?", false).
		Where("(e.name ILIKE ? OR e.path ILIKE ?)", like, like)
	if category != "" {
		fileTx = fileTx.Where("c.category = ?", category)
	}
	if err := fileTx.Order("c.name ASC, e.path ASC").Limit(limit + 1).Scan(&rows).Error; err != nil {
		return domain.SearchResult{}, err
	}
	result.HasMore = len(rows) > limit
	if result.HasMore {
		rows = rows[:limit]
	}
	for _, row := range rows {
		result.Files = append(result.Files, domain.SearchFile{
			CourseID:   row.CourseID,
			CourseName: row.CourseName,
			Category:   row.Category,
			Path:       row.Path,
			Name:       row.Name,
			Size:       row.Size,
			Ext:        row.Ext,
		})
	}
	return result, nil
}

func (r *GormRepository) SyncStates(ctx context.Context) ([]domain.SyncState, error) {
	var rows []courseModel
	err := r.db.WithContext(ctx).
		Select("id, asset_updated_at, asset_digest").
		Where("asset_updated_at IS NOT NULL").
		Find(&rows).Error
	if err != nil {
		return nil, err
	}
	states := make([]domain.SyncState, 0, len(rows))
	for _, row := range rows {
		states = append(states, domain.SyncState{
			CourseID:       row.ID,
			AssetUpdatedAt: derefTime(row.AssetUpdatedAt),
			AssetDigest:    row.AssetDigest,
		})
	}
	return states, nil
}

func (r *GormRepository) ReplaceCourse(ctx context.Context, course domain.Course, entries []domain.Entry, state domain.SyncState) error {
	return r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		now := time.Now().UTC()
		model := courseModel{
			ID:             course.ID,
			Category:       course.Category,
			Name:           course.Name,
			Path:           course.Path,
			Asset:          course.Asset,
			FileCount:      course.FileCount,
			TotalBytes:     course.TotalBytes,
			ReadmeText:     course.Readme,
			AssetUpdatedAt: &state.AssetUpdatedAt,
			AssetDigest:    state.AssetDigest,
			SyncedAt:       now,
			UpdatedAt:      now,
		}
		if err := tx.Clauses(clause.OnConflict{
			Columns: []clause.Column{{Name: "id"}},
			DoUpdates: clause.AssignmentColumns([]string{
				"category", "name", "path", "asset", "file_count", "total_bytes",
				"readme_text", "asset_updated_at", "asset_digest", "synced_at", "updated_at",
			}),
		}).Create(&model).Error; err != nil {
			return err
		}
		if err := tx.Where("course_id = ?", course.ID).Delete(&entryModel{}).Error; err != nil {
			return err
		}
		const chunkSize = 1000
		for start := 0; start < len(entries); start += chunkSize {
			end := min(start+chunkSize, len(entries))
			batch := make([]entryModel, 0, end-start)
			for _, entry := range entries[start:end] {
				batch = append(batch, entryModel{
					CourseID: course.ID,
					Path:     entry.Path,
					Parent:   entry.Parent,
					Name:     entry.Name,
					IsDir:    entry.IsDir,
					Size:     entry.Size,
					Ext:      entry.Ext,
				})
			}
			if err := tx.Create(&batch).Error; err != nil {
				return err
			}
		}
		return nil
	})
}

func (r *GormRepository) DeleteCoursesExcept(ctx context.Context, keepIDs []string) (int64, error) {
	if len(keepIDs) == 0 {
		return 0, nil
	}
	var removed []string
	err := r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Model(&courseModel{}).
			Where("id NOT IN ?", keepIDs).
			Pluck("id", &removed).Error; err != nil {
			return err
		}
		if len(removed) == 0 {
			return nil
		}
		if err := tx.Where("course_id IN ?", removed).Delete(&entryModel{}).Error; err != nil {
			return err
		}
		return tx.Where("id IN ?", removed).Delete(&courseModel{}).Error
	})
	if err != nil {
		return 0, err
	}
	return int64(len(removed)), nil
}

func (m courseModel) toDomain() domain.Course {
	return domain.Course{
		ID:         m.ID,
		Category:   m.Category,
		Name:       m.Name,
		Path:       m.Path,
		Asset:      m.Asset,
		FileCount:  m.FileCount,
		TotalBytes: m.TotalBytes,
		Readme:     strings.TrimSpace(m.ReadmeText),
		UpdatedAt:  m.UpdatedAt,
	}
}

func derefTime(value *time.Time) time.Time {
	if value == nil {
		return time.Time{}
	}
	return *value
}
