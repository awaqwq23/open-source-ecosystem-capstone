package app

import (
	"archive/zip"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path"
	"sort"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
	"github.com/openwhu/luotopia/server/internal/platform/storage"
)

const (
	maxZipBytes    = int64(512 << 20)
	maxFileBytes   = int64(256 << 20)
	maxCourseBytes = int64(4 << 30)
	maxCourseFiles = 20000
	maxReadmeBytes = 32 << 10
)

type Source interface {
	Courses(ctx context.Context) ([]domain.SourceCourse, error)
	Open(ctx context.Context, course domain.SourceCourse) (io.ReadCloser, error)
}

func (s *Service) syncAll(ctx context.Context, force bool) (domain.SyncReport, error) {
	report := domain.SyncReport{}
	if s.source == nil {
		return report, errors.New("study materials: 同步源未配置")
	}
	if s.store == nil {
		return report, ErrStorageDisabled
	}
	if !s.syncMu.TryLock() {
		return report, errors.New("study materials: 同步正在进行中")
	}
	defer s.syncMu.Unlock()

	started := time.Now()
	states, err := s.repo.SyncStates(ctx)
	if err != nil {
		return report, err
	}
	stateByCourse := make(map[string]domain.SyncState, len(states))
	for _, state := range states {
		stateByCourse[state.CourseID] = state
	}

	courses, err := s.source.Courses(ctx)
	if err != nil {
		return report, err
	}
	if len(courses) == 0 {
		return report, errors.New("study materials: 同步源没有课程")
	}
	// 小课程优先：首次全量同步耗时长，若中途重启，先完成的小课程能保留下来。
	sort.Slice(courses, func(i, j int) bool {
		if courses[i].Size != courses[j].Size {
			return courses[i].Size < courses[j].Size
		}
		return courses[i].Path < courses[j].Path
	})

	report.Total = len(courses)
	keep := make([]string, 0, len(courses))
	var syncErr error
	for index, course := range courses {
		if err := ctx.Err(); err != nil {
			return report, errors.Join(syncErr, err)
		}
		keep = append(keep, course.ID)
		if !force {
			if state, ok := stateByCourse[course.ID]; ok &&
				state.AssetDigest != "" && state.AssetDigest == course.Digest &&
				state.AssetUpdatedAt.Equal(course.UpdatedAt) {
				report.Skipped++
				continue
			}
		}
		if err := s.syncCourse(ctx, course); err != nil {
			syncErr = errors.Join(syncErr, fmt.Errorf("%s: %w", course.Path, err))
			s.logger.Warn("学习资料课程同步失败",
				"course", course.Path, "error", err.Error())
			continue
		}
		report.Synced++
		s.logger.Info("学习资料课程同步完成",
			"course", course.Path,
			"progress", fmt.Sprintf("%d/%d", index+1, len(courses)))
	}

	if syncErr == nil {
		deleted, err := s.repo.DeleteCoursesExcept(ctx, keep)
		if err != nil {
			syncErr = errors.Join(syncErr, err)
		}
		report.Deleted = int(deleted)
	}
	report.Elapsed = time.Since(started)
	return report, syncErr
}

func (s *Service) syncCourse(ctx context.Context, course domain.SourceCourse) error {
	reader, err := s.source.Open(ctx, course)
	if err != nil {
		return err
	}
	defer reader.Close()

	temp, err := os.CreateTemp("", "luotopia-materials-*.zip")
	if err != nil {
		return err
	}
	defer os.Remove(temp.Name())
	defer temp.Close()

	written, err := io.Copy(temp, io.LimitReader(reader, maxZipBytes+1))
	if err != nil {
		return err
	}
	if written > maxZipBytes {
		return fmt.Errorf("课程包超过 %d MiB 上限", maxZipBytes>>20)
	}

	zr, err := zip.NewReader(temp, written)
	if err != nil {
		return fmt.Errorf("课程包不是有效的 zip: %w", err)
	}

	entries, fileCount, totalBytes, readme, err := s.extractCourse(ctx, zr, course)
	if err != nil {
		return err
	}

	return s.repo.ReplaceCourse(ctx, domain.Course{
		ID:         course.ID,
		Category:   course.Category,
		Name:       course.Name,
		Path:       course.Path,
		Asset:      course.Asset,
		FileCount:  fileCount,
		TotalBytes: totalBytes,
		Readme:     readme,
		UpdatedAt:  time.Now().UTC(),
	}, entries, domain.SyncState{
		CourseID:       course.ID,
		AssetUpdatedAt: course.UpdatedAt,
		AssetDigest:    course.Digest,
	})
}

func (s *Service) extractCourse(ctx context.Context, zr *zip.Reader, course domain.SourceCourse) ([]domain.Entry, int, int64, string, error) {
	prefix := strings.TrimSuffix(course.Path, "/") + "/"
	dirs := make(map[string]struct{})
	files := make(map[string]domain.Entry)
	var totalBytes int64
	var readme string

	for _, file := range zr.File {
		if err := ctx.Err(); err != nil {
			return nil, 0, 0, "", err
		}
		name := strings.ReplaceAll(file.Name, "\\", "/")
		if !strings.HasPrefix(name, prefix) {
			continue
		}
		rel := cleanRelativePath(strings.TrimSuffix(strings.TrimPrefix(name, prefix), "/"))
		if rel == "" || isJunkPath(rel) {
			continue
		}
		if file.FileInfo().IsDir() {
			dirs[rel] = struct{}{}
			continue
		}
		if len(files) >= maxCourseFiles {
			return nil, 0, 0, "", fmt.Errorf("课程包文件数超过 %d", maxCourseFiles)
		}
		if int64(file.UncompressedSize64) > maxFileBytes {
			return nil, 0, 0, "", fmt.Errorf("文件 %s 超过 %d MiB", rel, maxFileBytes>>20)
		}
		totalBytes += int64(file.UncompressedSize64)
		if totalBytes > maxCourseBytes {
			return nil, 0, 0, "", fmt.Errorf("课程解压体积超过 %d GiB", maxCourseBytes>>30)
		}

		content, err := file.Open()
		if err != nil {
			return nil, 0, 0, "", fmt.Errorf("读取 %s 失败: %w", rel, err)
		}
		if err := s.store.Put(ctx, storage.Object{
			Key:         ObjectKey(course.ID, rel),
			ContentType: domain.ContentType(rel),
			Size:        int64(file.UncompressedSize64),
			Body:        content,
		}); err != nil {
			return nil, 0, 0, "", fmt.Errorf("上传 %s 失败: %w", rel, err)
		}

		files[rel] = domain.Entry{
			Path:   rel,
			Parent: parentPath(rel),
			Name:   path.Base(rel),
			Size:   int64(file.UncompressedSize64),
			Ext:    strings.ToLower(strings.TrimPrefix(path.Ext(rel), ".")),
		}
		if readme == "" && parentPath(rel) == "" && strings.EqualFold(path.Base(rel), "README.md") {
			readme = readLimitedText(file, maxReadmeBytes)
		}
	}

	entries := make([]domain.Entry, 0, len(dirs)+len(files))
	for _, file := range files {
		for _, ancestor := range ancestorDirs(file.Path) {
			dirs[ancestor] = struct{}{}
		}
		entries = append(entries, file)
	}
	for dir := range dirs {
		entries = append(entries, domain.Entry{
			Path:   dir,
			Parent: parentPath(dir),
			Name:   path.Base(dir),
			IsDir:  true,
		})
	}
	sort.Slice(entries, func(i, j int) bool {
		if entries[i].IsDir != entries[j].IsDir {
			return entries[i].IsDir
		}
		return entries[i].Path < entries[j].Path
	})
	return entries, len(files), totalBytes, readme, nil
}

func readLimitedText(file *zip.File, limit int64) string {
	reader, err := file.Open()
	if err != nil {
		return ""
	}
	defer reader.Close()
	data, err := io.ReadAll(io.LimitReader(reader, limit))
	if err != nil {
		return ""
	}
	text := strings.TrimPrefix(string(data), "\ufeff")
	return strings.ToValidUTF8(text, "")
}

func isJunkPath(rel string) bool {
	for _, segment := range strings.Split(rel, "/") {
		switch segment {
		case "__MACOSX", ".DS_Store", "Thumbs.db":
			return true
		}
	}
	return false
}

func parentPath(rel string) string {
	if index := strings.LastIndex(rel, "/"); index >= 0 {
		return rel[:index]
	}
	return ""
}

func ancestorDirs(rel string) []string {
	parts := strings.Split(rel, "/")
	if len(parts) <= 1 {
		return nil
	}
	ancestors := make([]string, 0, len(parts)-1)
	for index := 1; index < len(parts); index++ {
		ancestors = append(ancestors, strings.Join(parts[:index], "/"))
	}
	return ancestors
}
