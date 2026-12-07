package app

import (
	"context"
	"errors"
	"log/slog"
	"strings"
	"sync"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
	"github.com/openwhu/luotopia/server/internal/platform/storage"
)

var (
	ErrStorageDisabled = errors.New("study materials: 对象存储未配置")
	ErrInvalidPath     = errors.New("study materials: 路径无效")
)

type Repository interface {
	Overview(ctx context.Context) (domain.Overview, error)
	ListCourses(ctx context.Context, category, query string, offset, limit int) ([]domain.Course, bool, error)
	GetCourse(ctx context.Context, id string) (domain.Course, error)
	ListEntries(ctx context.Context, courseID, parent string) ([]domain.Entry, error)
	GetEntry(ctx context.Context, courseID, path string) (domain.Entry, error)
	Search(ctx context.Context, query, category string, limit int) (domain.SearchResult, error)
	SyncStates(ctx context.Context) ([]domain.SyncState, error)
	ReplaceCourse(ctx context.Context, course domain.Course, entries []domain.Entry, state domain.SyncState) error
	DeleteCoursesExcept(ctx context.Context, keepIDs []string) (int64, error)
}

type ObjectStore interface {
	Put(ctx context.Context, object storage.Object) error
	Get(ctx context.Context, key string) (storage.Object, error)
}

type Service struct {
	repo    Repository
	store   ObjectStore
	source  Source
	logger  *slog.Logger
	syncMu  sync.Mutex
	syncing bool
}

func NewService(repo Repository, store ObjectStore, source Source, logger *slog.Logger) *Service {
	if logger == nil {
		logger = slog.Default()
	}
	return &Service{repo: repo, store: store, source: source, logger: logger}
}

func (s *Service) Overview(ctx context.Context) (domain.Overview, error) {
	return s.repo.Overview(ctx)
}

func (s *Service) ListCourses(ctx context.Context, category, query string, offset, limit int) ([]domain.Course, bool, error) {
	query = strings.TrimSpace(query)
	if len([]rune(query)) > 64 {
		query = string([]rune(query)[:64])
	}
	if offset < 0 {
		offset = 0
	}
	if limit <= 0 {
		limit = 20
	}
	if limit > 100 {
		limit = 100
	}
	return s.repo.ListCourses(ctx, strings.TrimSpace(category), query, offset, limit)
}

func (s *Service) GetCourse(ctx context.Context, id string) (domain.Course, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return domain.Course{}, domain.ErrNotFound
	}
	return s.repo.GetCourse(ctx, id)
}

func (s *Service) ListEntries(ctx context.Context, courseID, parent string) ([]domain.Entry, error) {
	parent = cleanRelativePath(parent)
	if parent == "" {
		parent = ""
	}
	return s.repo.ListEntries(ctx, courseID, parent)
}

func (s *Service) GetEntry(ctx context.Context, courseID, relPath string) (domain.Entry, error) {
	clean := cleanRelativePath(relPath)
	if clean == "" || clean != relPath {
		return domain.Entry{}, ErrInvalidPath
	}
	return s.repo.GetEntry(ctx, courseID, clean)
}

func (s *Service) Search(ctx context.Context, query, category string, limit int) (domain.SearchResult, error) {
	query = strings.TrimSpace(query)
	if query == "" {
		return domain.SearchResult{}, nil
	}
	if len([]rune(query)) > 64 {
		query = string([]rune(query)[:64])
	}
	if limit <= 0 {
		limit = 30
	}
	if limit > 100 {
		limit = 100
	}
	return s.repo.Search(ctx, query, strings.TrimSpace(category), limit)
}

// OpenEntry 返回课程内某个文件的存储对象，由 HTTP 层负责流式写出。
func (s *Service) OpenEntry(ctx context.Context, courseID, relPath string) (domain.Entry, storage.Object, error) {
	if s.store == nil {
		return domain.Entry{}, storage.Object{}, ErrStorageDisabled
	}
	clean := cleanRelativePath(relPath)
	if clean == "" || clean != relPath {
		return domain.Entry{}, storage.Object{}, ErrInvalidPath
	}
	entry, err := s.repo.GetEntry(ctx, courseID, clean)
	if err != nil {
		return domain.Entry{}, storage.Object{}, err
	}
	if entry.IsDir {
		return domain.Entry{}, storage.Object{}, ErrInvalidPath
	}
	object, err := s.store.Get(ctx, ObjectKey(courseID, entry.Path))
	if err != nil {
		return domain.Entry{}, storage.Object{}, err
	}
	return entry, object, nil
}

func ObjectKey(courseID, relPath string) string {
	return "study-materials/" + courseID + "/" + relPath
}

// cleanRelativePath 只接受以 / 分隔、无空段、无 . 或 .. 的相对路径。
func cleanRelativePath(raw string) string {
	raw = strings.ReplaceAll(strings.TrimSpace(raw), "\\", "/")
	raw = strings.TrimPrefix(raw, "/")
	if raw == "" {
		return ""
	}
	parts := strings.Split(raw, "/")
	for _, part := range parts {
		if part == "" || part == "." || part == ".." {
			return ""
		}
	}
	return strings.Join(parts, "/")
}

func (s *Service) Sync(ctx context.Context, force bool) (domain.SyncReport, error) {
	return s.syncAll(ctx, force)
}
