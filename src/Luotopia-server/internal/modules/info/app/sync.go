package app

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"log/slog"
	"path"
	"strings"

	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

type SyncResult struct {
	Files    int
	Imported int
	Invalid  int
	Errors   []string
}

func (s *Service) SyncCommunitySources(ctx context.Context) (SyncResult, error) {
	if s.community == nil {
		return SyncResult{}, domain.ErrCommunityDisabled
	}
	files, err := s.community.ListDefinitions(ctx)
	if err != nil {
		return SyncResult{}, err
	}

	now := s.clock()
	result := SyncResult{Files: len(files)}
	sources := make([]domain.Source, 0, len(files))
	seenIDs := make([]string, 0, len(files))
	seenIdentity := make(map[string]string, len(files))

	for _, file := range files {
		if file.Invalid != "" {
			result.Invalid++
			result.addError(fmt.Sprintf("%s: %s", file.Path, file.Invalid))
			continue
		}
		def, strategy, err := domain.DecodeDefinition(file.Data)
		if err != nil {
			result.Invalid++
			result.addError(fmt.Sprintf("%s: %s", file.Path, err.Error()))
			continue
		}
		segments := strings.Split(path.Clean(file.Path), "/")
		if len(segments) < 2 {
			result.Invalid++
			result.addError(fmt.Sprintf("%s: 必须放在 inform-plugins/<platform>/ 下", file.Path))
			continue
		}
		channel := segments[len(segments)-2]
		fileID := strings.TrimSuffix(segments[len(segments)-1], path.Ext(segments[len(segments)-1]))
		if fileID != def.ID {
			result.Invalid++
			result.addError(fmt.Sprintf("%s: 文件名必须等于 id %s", file.Path, def.ID))
			continue
		}
		if channel != string(def.Platform) {
			result.Invalid++
			result.addError(fmt.Sprintf("%s: 目录名必须等于 platform %s", file.Path, def.Platform))
			continue
		}
		identity := string(def.Platform) + "|" + def.ExternalID
		if existingID, ok := seenIdentity[identity]; ok {
			result.Invalid++
			result.addError(fmt.Sprintf("%s: 与 %s 重复声明了同一信息源", file.Path, existingID))
			continue
		}
		seenIdentity[identity] = def.ID

		sum := sha256.Sum256(file.Data)
		definition := append([]byte(nil), file.Data...)
		sources = append(sources, domain.Source{
			ID:                   def.ID,
			Origin:               domain.OriginCommunity,
			Visibility:           domain.VisibilityPublic,
			Platform:             def.Platform,
			Strategy:             strategy,
			ExternalID:           def.ExternalID,
			Name:                 def.Name,
			Description:          def.Description,
			Author:               def.Author,
			License:              def.License,
			WebsiteURL:           def.WebsiteURL,
			Icon:                 def.Icon,
			Tags:                 def.Tags,
			Definition:           definition,
			DefinitionHash:       hex.EncodeToString(sum[:]),
			Enabled:              true,
			FetchIntervalSeconds: def.FetchIntervalMinutes * 60,
			NextFetchAt:          now,
		})
		seenIDs = append(seenIDs, def.ID)
		result.Imported++
	}

	if _, err := s.repo.UpsertCommunitySources(ctx, sources, seenIDs, now); err != nil {
		return result, err
	}
	s.log.Info("社区信息源同步完成",
		slog.Int("files", result.Files),
		slog.Int("imported", result.Imported),
		slog.Int("invalid", result.Invalid),
	)
	for _, message := range result.Errors {
		s.log.Warn("社区源定义无效", slog.String("detail", message))
	}
	return result, nil
}

func (r *SyncResult) addError(message string) {
	if len(r.Errors) >= 20 {
		return
	}
	r.Errors = append(r.Errors, message)
}
