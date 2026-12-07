package infra

import (
	"context"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/app"
	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

var _ app.Repository = (*GormRepository)(nil)

type GormRepository struct {
	db *gorm.DB
}

func NewGormRepository(db *gorm.DB) *GormRepository {
	return &GormRepository{db: db}
}

func (r *GormRepository) UpsertCommunitySources(ctx context.Context, sources []domain.Source, seenIDs []string, now time.Time) (int, error) {
	err := r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		for _, source := range sources {
			model := sourceToModel(source)
			if model.CreatedAt.IsZero() {
				model.CreatedAt = now
			}
			model.UpdatedAt = now
			err := tx.Clauses(clause.OnConflict{
				Columns: []clause.Column{{Name: "id"}},
				DoUpdates: clause.AssignmentColumns([]string{
					"origin", "visibility", "platform", "strategy", "external_id",
					"name", "description", "author", "license", "website_url", "icon",
					"tags", "definition", "definition_hash", "enabled",
					"fetch_interval_seconds", "updated_at",
				}),
			}).Create(&model).Error
			if err != nil {
				return err
			}
		}

		query := tx.Model(&sourceModel{}).
			Where("origin = ? AND visibility = ?", string(domain.OriginCommunity), string(domain.VisibilityPublic))
		if len(seenIDs) > 0 {
			query = query.Where("id NOT IN ?", seenIDs)
		}
		return query.Updates(map[string]any{
			"enabled":    false,
			"updated_at": now,
		}).Error
	})
	if err != nil {
		return 0, err
	}
	return len(sources), nil
}

func (r *GormRepository) ClaimDueSources(ctx context.Context, limit int, now time.Time) ([]domain.Source, error) {
	var models []sourceModel
	err := r.db.WithContext(ctx).Raw(`
UPDATE info_sources
SET next_fetch_at = ?::timestamptz + make_interval(secs => fetch_interval_seconds),
    last_fetched_at = ?,
    updated_at = ?
WHERE id IN (
  SELECT id FROM info_sources
  WHERE enabled = TRUE AND next_fetch_at <= ?
  ORDER BY next_fetch_at ASC
  LIMIT ?
  FOR UPDATE SKIP LOCKED
)
RETURNING id, origin, visibility, owner_user_id, platform, strategy, external_id, name,
          description, author, license, website_url, icon, tags, definition,
          definition_hash, enabled, fetch_interval_seconds, next_fetch_at, cursor,
          last_fetched_at, last_success_at, last_item_published_at, last_error,
          consecutive_failures, created_at, updated_at
`, now, now, now, now, limit).Scan(&models).Error
	if err != nil {
		return nil, err
	}
	sources := make([]domain.Source, 0, len(models))
	for _, model := range models {
		sources = append(sources, model.toDomain())
	}
	return sources, nil
}

func (r *GormRepository) FinishSourceFetch(ctx context.Context, sourceID string, cursor string, success bool, errMessage string, nextFetchAt time.Time, now time.Time, watermark *time.Time) error {
	updates := map[string]any{
		"cursor":        cursor,
		"last_error":    errMessage,
		"next_fetch_at": nextFetchAt,
		"updated_at":    now,
	}
	if success {
		updates["last_success_at"] = now
		updates["consecutive_failures"] = 0
		if watermark != nil {
			updates["last_item_published_at"] = gorm.Expr(
				"GREATEST(COALESCE(last_item_published_at, 'epoch'::timestamptz), ?)",
				*watermark,
			)
		}
	} else {
		updates["consecutive_failures"] = gorm.Expr("consecutive_failures + 1")
	}
	return r.db.WithContext(ctx).Model(&sourceModel{}).Where("id = ?", sourceID).Updates(updates).Error
}

func (r *GormRepository) StartFetchRun(ctx context.Context, sourceID string, trigger string, startedAt time.Time) (int64, error) {
	model := fetchRunModel{
		SourceID:  sourceID,
		Trigger:   trigger,
		Status:    "running",
		StartedAt: startedAt,
	}
	if err := r.db.WithContext(ctx).Create(&model).Error; err != nil {
		return 0, err
	}
	return model.ID, nil
}

func (r *GormRepository) FinishFetchRun(ctx context.Context, runID int64, status string, fetched int, newCount int, errMessage string, finishedAt time.Time) error {
	return r.db.WithContext(ctx).Model(&fetchRunModel{}).Where("id = ?", runID).Updates(map[string]any{
		"status":        status,
		"items_fetched": fetched,
		"items_new":     newCount,
		"error":         errMessage,
		"finished_at":   finishedAt,
	}).Error
}

func (r *GormRepository) UpsertArticles(ctx context.Context, sourceID string, items []domain.Item, fetchedAt time.Time) (int, error) {
	if len(items) == 0 {
		return 0, nil
	}
	models := make([]articleModel, 0, len(items))
	for _, item := range items {
		model, err := articleToModel(sourceID, item, fetchedAt)
		if err != nil {
			return 0, err
		}
		models = append(models, model)
	}
	result := r.db.WithContext(ctx).Clauses(clause.OnConflict{
		Columns:   []clause.Column{{Name: "source_id"}, {Name: "guid"}},
		DoNothing: true,
	}).CreateInBatches(&models, 100)
	if result.Error != nil {
		return 0, result.Error
	}
	return int(result.RowsAffected), nil
}
