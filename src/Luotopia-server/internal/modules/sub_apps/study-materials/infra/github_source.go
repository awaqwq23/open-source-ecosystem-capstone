package infra

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
)

type GitHubReleaseSource struct {
	owner          string
	repo           string
	tag            string
	token          string
	client         *http.Client
	downloadClient *http.Client
}

func NewGitHubReleaseSource(owner, repo, tag, token string) *GitHubReleaseSource {
	return &GitHubReleaseSource{
		owner:          owner,
		repo:           repo,
		tag:            tag,
		token:          token,
		client:         &http.Client{Timeout: 60 * time.Second},
		downloadClient: &http.Client{Timeout: 10 * time.Minute},
	}
}

type manifestAsset struct {
	Asset    string `json:"asset"`
	Path     string `json:"path"`
	Category string `json:"category"`
	Name     string `json:"name"`
}

type releaseManifest struct {
	Courses []manifestAsset `json:"courses"`
}

type assetMeta struct {
	Size     int64
	ETag     string
	Modified time.Time
}

// Courses 直接读取 release 的 manifest.json，并对每个课程资产发 HEAD 获取大小与 ETag。
// 不调用 GitHub REST API，避免与信息源模块共用 IP 的 60 次/小时配额。
func (s *GitHubReleaseSource) Courses(ctx context.Context) ([]domain.SourceCourse, error) {
	if s.owner == "" || s.repo == "" || s.tag == "" {
		return nil, fmt.Errorf("资料仓库未配置")
	}
	manifestURL := fmt.Sprintf("https://github.com/%s/%s/releases/download/%s/manifest.json",
		url.PathEscape(s.owner), url.PathEscape(s.repo), url.PathEscape(s.tag))
	body, err := s.download(ctx, manifestURL, 8<<20)
	if err != nil {
		return nil, fmt.Errorf("下载 manifest.json 失败: %w", err)
	}
	var manifest releaseManifest
	if err := json.Unmarshal(body, &manifest); err != nil {
		return nil, fmt.Errorf("解析 manifest.json 失败: %w", err)
	}
	if len(manifest.Courses) == 0 {
		return nil, fmt.Errorf("manifest.json 没有课程")
	}

	courses := make([]domain.SourceCourse, len(manifest.Courses))
	sem := make(chan struct{}, 6)
	var wait sync.WaitGroup
	var mu sync.Mutex
	valid := 0
	for index, item := range manifest.Courses {
		index, item := index, item
		wait.Add(1)
		go func() {
			defer wait.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			downloadURL := s.assetURL(item.Asset)
			meta, _ := s.headAsset(ctx, downloadURL)
			mu.Lock()
			defer mu.Unlock()
			digest := meta.ETag
			if meta.Size <= 0 {
				// HEAD 失败或缺少长度时保留课程，交由下载阶段暴露问题；空 digest 不会命中跳过逻辑。
				digest = ""
			} else {
				valid++
				if digest == "" {
					digest = fmt.Sprintf("size:%d", meta.Size)
				}
			}
			courses[index] = domain.SourceCourse{
				ID:          strings.TrimSuffix(item.Asset, ".zip"),
				Asset:       item.Asset,
				Category:    item.Category,
				Name:        item.Name,
				Path:        item.Path,
				Size:        meta.Size,
				UpdatedAt:   meta.Modified,
				Digest:      digest,
				DownloadURL: downloadURL,
			}
		}()
	}
	wait.Wait()
	if valid == 0 {
		return nil, fmt.Errorf("未能读取任何课程资产大小")
	}
	results := courses[:0]
	for _, course := range courses {
		if course.Asset != "" {
			results = append(results, course)
		}
	}
	return results, nil
}

func (s *GitHubReleaseSource) assetURL(asset string) string {
	return fmt.Sprintf("https://github.com/%s/%s/releases/download/%s/%s",
		url.PathEscape(s.owner), url.PathEscape(s.repo), url.PathEscape(s.tag), url.PathEscape(asset))
}

func (s *GitHubReleaseSource) headAsset(ctx context.Context, rawURL string) (assetMeta, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodHead, rawURL, nil)
	if err != nil {
		return assetMeta{}, err
	}
	request.Header.Set("User-Agent", "Luotopia-Server")
	if s.token != "" {
		request.Header.Set("Authorization", "Bearer "+s.token)
	}
	response, err := s.client.Do(request)
	if err != nil {
		return assetMeta{}, err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return assetMeta{}, fmt.Errorf("HTTP %d", response.StatusCode)
	}
	meta := assetMeta{Size: response.ContentLength}
	meta.ETag = strings.Trim(response.Header.Get("ETag"), `"`)
	if modified, err := http.ParseTime(response.Header.Get("Last-Modified")); err == nil {
		meta.Modified = modified
	}
	return meta, nil
}

func (s *GitHubReleaseSource) Open(ctx context.Context, course domain.SourceCourse) (io.ReadCloser, error) {
	if course.DownloadURL == "" {
		return nil, fmt.Errorf("课程 %s 缺少下载地址", course.Path)
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, course.DownloadURL, nil)
	if err != nil {
		return nil, err
	}
	request.Header.Set("Accept", "application/octet-stream")
	request.Header.Set("User-Agent", "Luotopia-Server")
	if s.token != "" {
		request.Header.Set("Authorization", "Bearer "+s.token)
	}
	response, err := s.downloadClient.Do(request)
	if err != nil {
		return nil, err
	}
	if response.StatusCode != http.StatusOK {
		response.Body.Close()
		return nil, fmt.Errorf("下载课程包失败: HTTP %d", response.StatusCode)
	}
	return response.Body, nil
}

func (s *GitHubReleaseSource) download(ctx context.Context, rawURL string, limit int64) ([]byte, error) {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return nil, err
	}
	request.Header.Set("User-Agent", "Luotopia-Server")
	if s.token != "" {
		request.Header.Set("Authorization", "Bearer "+s.token)
	}
	response, err := s.downloadClient.Do(request)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("HTTP %d", response.StatusCode)
	}
	return io.ReadAll(io.LimitReader(response.Body, limit+1))
}
