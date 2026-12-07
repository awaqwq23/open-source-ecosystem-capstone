package app

import (
	"context"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type FetchSummary struct {
	Sources     int
	Succeeded   int
	Failed      int
	ArticlesNew int
}

const (
	maxImportPagesPerRun = 3
	maxRSSItemsPerRun    = 200
	maxBackoff           = 6 * time.Hour
)

func (s *Service) FetchDueSources(ctx context.Context) (FetchSummary, error) {
	now := s.clock()
	limit := s.workers * 8
	if limit <= 0 {
		limit = 8
	}
	sources, err := s.repo.ClaimDueSources(ctx, limit, now)
	if err != nil {
		return FetchSummary{}, err
	}

	summary := FetchSummary{Sources: len(sources)}
	if len(sources) == 0 {
		return summary, nil
	}

	var (
		wg  sync.WaitGroup
		mu  sync.Mutex
		sem = make(chan struct{}, s.workers)
	)
	for _, source := range sources {
		wg.Add(1)
		sem <- struct{}{}
		go func(source domain.Source) {
			defer wg.Done()
			defer func() { <-sem }()
			ok, newCount := s.fetchOne(ctx, source)
			mu.Lock()
			if ok {
				summary.Succeeded++
			} else {
				summary.Failed++
			}
			summary.ArticlesNew += newCount
			mu.Unlock()
		}(source)
	}
	wg.Wait()

	s.log.Info("信息源抓取完成",
		slog.Int("sources", summary.Sources),
		slog.Int("succeeded", summary.Succeeded),
		slog.Int("failed", summary.Failed),
		slog.Int("new_articles", summary.ArticlesNew),
	)
	return summary, nil
}

func (s *Service) fetchOne(ctx context.Context, source domain.Source) (bool, int) {
	startedAt := s.clock()
	runID, err := s.repo.StartFetchRun(ctx, source.ID, "schedule", startedAt)
	if err != nil {
		s.log.Warn("创建抓取记录失败", slog.String("source", source.ID), slog.String("error", err.Error()))
	}

	cursor := source.Cursor
	var fetched, newCount int
	var fetchErr error
	switch {
	case source.Platform == domain.PlatformWeChatMP && source.Strategy == domain.StrategyArchive:
		cursor, fetched, newCount, fetchErr = s.importArchive(ctx, source)
	case source.Platform == domain.PlatformRSS && source.Strategy == domain.StrategyRSS:
		cursor, fetched, newCount, fetchErr = s.fetchRSS(ctx, source)
	default:
		fetchErr = fmt.Errorf("%w: %s/%s", domain.ErrUnsupportedStrategy, source.Platform, source.Strategy)
	}

	finishedAt := s.clock()
	if fetchErr != nil {
		nextAt := s.nextAttempt(source, finishedAt)
		message := truncateRunes(fetchErr.Error(), 1000)
		if err := s.repo.FinishSourceFetch(ctx, source.ID, cursor, false, message, nextAt, finishedAt); err != nil {
			s.log.Warn("更新信息源失败状态出错", slog.String("source", source.ID), slog.String("error", err.Error()))
		}
		if runID > 0 {
			_ = s.repo.FinishFetchRun(ctx, runID, "failed", fetched, newCount, message, finishedAt)
		}
		s.log.Warn("信息源抓取失败",
			slog.String("source", source.ID),
			slog.String("platform", string(source.Platform)),
			slog.String("error", message),
		)
		return false, 0
	}

	nextAt := finishedAt.Add(s.fetchInterval(source))
	if err := s.repo.FinishSourceFetch(ctx, source.ID, cursor, true, "", nextAt, finishedAt); err != nil {
		s.log.Warn("更新信息源成功状态出错", slog.String("source", source.ID), slog.String("error", err.Error()))
	}
	if runID > 0 {
		_ = s.repo.FinishFetchRun(ctx, runID, "success", fetched, newCount, "", finishedAt)
	}
	return true, newCount
}

func (s *Service) importArchive(ctx context.Context, source domain.Source) (string, int, int, error) {
	if s.archive == nil {
		return source.Cursor, 0, 0, domain.ErrArchiveDisabled
	}
	cursor := source.Cursor
	fetched, newCount := 0, 0
	for page := 0; page < maxImportPagesPerRun; page++ {
		result, err := s.archive.FetchWeChatArticles(ctx, source.ExternalID, cursor, s.batchSize)
		if err != nil {
			return cursor, fetched, newCount, err
		}
		items := s.prepareItems(result.Items)
		if len(items) > 0 {
			created, err := s.repo.UpsertArticles(ctx, source.ID, items, s.clock())
			if err != nil {
				return cursor, fetched, newCount, err
			}
			fetched += len(items)
			newCount += created
		}
		if result.NextCursor != "" {
			cursor = result.NextCursor
		}
		if !result.HasMore {
			break
		}
		if result.NextCursor == "" {
			return cursor, fetched, newCount, fmt.Errorf("归档分页缺少游标")
		}
	}
	return cursor, fetched, newCount, nil
}

func (s *Service) fetchRSS(ctx context.Context, source domain.Source) (string, int, int, error) {
	if s.rssFetcher == nil {
		return source.Cursor, 0, 0, domain.ErrRSSDisabled
	}
	result, err := s.rssFetcher.Fetch(ctx, source, source.Cursor, maxRSSItemsPerRun)
	if err != nil {
		return source.Cursor, 0, 0, err
	}
	items := s.prepareItems(result.Items)
	created := 0
	if len(items) > 0 {
		created, err = s.repo.UpsertArticles(ctx, source.ID, items, s.clock())
		if err != nil {
			return source.Cursor, 0, 0, err
		}
	}
	cursor := result.NextCursor
	if cursor == "" {
		cursor = source.Cursor
	}
	return cursor, len(items), created, nil
}

func (s *Service) fetchInterval(source domain.Source) time.Duration {
	interval := time.Duration(source.FetchIntervalSeconds) * time.Second
	if interval <= 0 {
		return time.Hour
	}
	return interval
}

func (s *Service) nextAttempt(source domain.Source, now time.Time) time.Time {
	interval := s.fetchInterval(source)
	failures := source.ConsecutiveFailures + 1
	if failures > 6 {
		failures = 6
	}
	backoff := interval
	for attempt := 1; attempt < failures; attempt++ {
		backoff *= 2
		if backoff >= maxBackoff {
			backoff = maxBackoff
			break
		}
	}
	if backoff < interval {
		backoff = interval
	}
	return now.Add(backoff)
}
