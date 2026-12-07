package infra

import (
	"context"

	"github.com/openwhu/luotopia/server/internal/modules/info/app"
)

type CommunitySyncJob struct {
	service *app.Service
}

func NewCommunitySyncJob(service *app.Service) *CommunitySyncJob {
	return &CommunitySyncJob{service: service}
}

func (j *CommunitySyncJob) Name() string {
	return "info_community_sync"
}

func (j *CommunitySyncJob) Run(ctx context.Context) error {
	_, err := j.service.SyncCommunitySources(ctx)
	return err
}

type FetchJob struct {
	service *app.Service
}

func NewFetchJob(service *app.Service) *FetchJob {
	return &FetchJob{service: service}
}

func (j *FetchJob) Name() string {
	return "info_fetch_due"
}

func (j *FetchJob) Run(ctx context.Context) error {
	_, err := j.service.FetchDueSources(ctx)
	return err
}
