package infra

import (
	"context"
	"encoding/json"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/openclaw/domain"
	"gorm.io/gorm"
)

type appToolModel struct {
	UserID     string          `gorm:"column:user_id;primaryKey"`
	Tool       string          `gorm:"column:tool;primaryKey"`
	Descriptor json.RawMessage `gorm:"column:descriptor;type:jsonb"`
	UpdatedAt  time.Time       `gorm:"column:updated_at"`
}

func (appToolModel) TableName() string { return "openclaw_app_tools" }

// ReplaceAppTools 以整份目录覆盖用户的 App 工具描述。
func (r *Repository) ReplaceAppTools(ctx context.Context, userID string, tools []domain.AppToolDescriptor) error {
	now := time.Now().UTC()
	return r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Where("user_id = ?", userID).Delete(&appToolModel{}).Error; err != nil {
			return err
		}
		if len(tools) == 0 {
			return nil
		}
		models := make([]appToolModel, 0, len(tools))
		for _, descriptor := range tools {
			payload, err := json.Marshal(descriptor)
			if err != nil {
				return err
			}
			models = append(models, appToolModel{
				UserID:     userID,
				Tool:       descriptor.Name,
				Descriptor: payload,
				UpdatedAt:  now,
			})
		}
		return tx.CreateInBatches(&models, 64).Error
	})
}

func (r *Repository) ListAppTools(ctx context.Context, userID string) ([]domain.AppToolDescriptor, error) {
	var models []appToolModel
	err := r.db.WithContext(ctx).
		Where("user_id = ?", userID).
		Order("tool ASC").
		Find(&models).Error
	if err != nil {
		return nil, err
	}
	result := make([]domain.AppToolDescriptor, 0, len(models))
	for _, model := range models {
		var descriptor domain.AppToolDescriptor
		if err := json.Unmarshal(model.Descriptor, &descriptor); err != nil {
			continue
		}
		result = append(result, descriptor)
	}
	return result, nil
}

func (r *Repository) GetAppTool(ctx context.Context, userID, name string) (domain.AppToolDescriptor, bool, error) {
	var model appToolModel
	err := r.db.WithContext(ctx).
		Where("user_id = ? AND tool = ?", userID, name).
		Take(&model).Error
	if err == gorm.ErrRecordNotFound {
		return domain.AppToolDescriptor{}, false, nil
	}
	if err != nil {
		return domain.AppToolDescriptor{}, false, err
	}
	var descriptor domain.AppToolDescriptor
	if err := json.Unmarshal(model.Descriptor, &descriptor); err != nil {
		return domain.AppToolDescriptor{}, false, nil
	}
	return descriptor, true, nil
}
