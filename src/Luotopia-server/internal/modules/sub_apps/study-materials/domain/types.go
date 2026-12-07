package domain

import (
	"errors"
	"time"
)

var ErrNotFound = errors.New("study materials: not found")

type Overview struct {
	Categories  []Category `json:"categories"`
	CourseCount int        `json:"course_count"`
	FileCount   int64      `json:"file_count"`
	TotalBytes  int64      `json:"total_bytes"`
	UpdatedAt   *time.Time `json:"updated_at,omitempty"`
}

type Category struct {
	Key         string `json:"key"`
	CourseCount int    `json:"course_count"`
	FileCount   int64  `json:"file_count"`
}

type Course struct {
	ID         string    `json:"id"`
	Category   string    `json:"category"`
	Name       string    `json:"name"`
	Path       string    `json:"path"`
	Asset      string    `json:"asset"`
	FileCount  int       `json:"file_count"`
	TotalBytes int64     `json:"total_bytes"`
	Readme     string    `json:"readme,omitempty"`
	UpdatedAt  time.Time `json:"updated_at"`
}

type Entry struct {
	CourseID string `json:"-"`
	Path     string `json:"path"`
	Parent   string `json:"parent"`
	Name     string `json:"name"`
	IsDir    bool   `json:"is_dir"`
	Size     int64  `json:"size"`
	Ext      string `json:"ext"`
}

type SearchFile struct {
	CourseID   string `json:"course_id"`
	CourseName string `json:"course_name"`
	Category   string `json:"category"`
	Path       string `json:"path"`
	Name       string `json:"name"`
	Size       int64  `json:"size"`
	Ext        string `json:"ext"`
}

type SearchResult struct {
	Courses []Course     `json:"courses"`
	Files   []SearchFile `json:"files"`
	HasMore bool         `json:"has_more"`
}

// SyncState 记录课程上次成功同步时对应的发行资产版本。
type SyncState struct {
	CourseID       string
	AssetUpdatedAt time.Time
	AssetDigest    string
}

type SyncReport struct {
	Total   int           `json:"total"`
	Synced  int           `json:"synced"`
	Skipped int           `json:"skipped"`
	Deleted int           `json:"deleted"`
	Elapsed time.Duration `json:"-"`
}

// SourceCourse 是同步源中的一门课程。ID 取资产名去掉 .zip 后缀，稳定且为 ASCII。
type SourceCourse struct {
	ID          string
	Asset       string
	Category    string
	Name        string
	Path        string
	Size        int64
	UpdatedAt   time.Time
	Digest      string
	DownloadURL string
}
