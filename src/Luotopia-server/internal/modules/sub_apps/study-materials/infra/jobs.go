package infra

import (
	"context"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/app"
)

type SyncJob struct {
	service *app.Service
}

func NewSyncJob(service *app.Service) *SyncJob {
	return &SyncJob{service: service}
}

func (j *SyncJob) Name() string {
	return "study_materials_sync"
}

func (j *SyncJob) Run(ctx context.Context) error {
	_, err := j.service.Sync(ctx, false)
	return err
}
