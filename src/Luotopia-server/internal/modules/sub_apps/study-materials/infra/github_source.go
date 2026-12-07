package infra

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/domain"
)

const githubAPIBase = "https://api.github.com"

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

type releaseAsset struct {
	Name               string    `json:"name"`
	Size               int64     `json:"size"`
	UpdatedAt          time.Time `json:"updated_at"`
	Digest             string    `json:"digest"`
	BrowserDownloadURL string    `json:"browser_download_url"`
}

type releaseResponse struct {
	TagName   string         `json:"tag_name"`
	UpdatedAt time.Time      `json:"updated_at"`
	Assets    []releaseAsset `json:"assets"`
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

func (s *GitHubReleaseSource) Courses(ctx context.Context) ([]domain.SourceCourse, error) {
	if s.owner == "" || s.repo == "" || s.tag == "" {
		return nil, fmt.Errorf("资料仓库未配置")
	}
	releaseURL := fmt.Sprintf("%s/repos/%s/%s/releases/tags/%s",
		githubAPIBase,
		url.PathEscape(s.owner),
		url.PathEscape(s.repo),
		url.PathEscape(s.tag),
	)
	var release releaseResponse
	if err := s.getJSON(ctx, releaseURL, &release); err != nil {
		return nil, fmt.Errorf("读取资料发行版失败: %w", err)
	}

	assetByName := make(map[string]releaseAsset, len(release.Assets))
	for _, asset := range release.Assets {
		assetByName[asset.Name] = asset
	}
	manifestAsset, ok := assetByName["manifest.json"]
	if !ok {
		return nil, fmt.Errorf("发行版缺少 manifest.json")
	}
	body, err := s.download(ctx, manifestAsset.BrowserDownloadURL, 8<<20)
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

	courses := make([]domain.SourceCourse, 0, len(manifest.Courses))
	for _, item := range manifest.Courses {
		asset, ok := assetByName[item.Asset]
		if !ok || asset.Size == 0 {
			continue
		}
		digest := strings.TrimSpace(asset.Digest)
		if digest == "" {
			digest = fmt.Sprintf("size:%d", asset.Size)
		}
		courses = append(courses, domain.SourceCourse{
			ID:          strings.TrimSuffix(item.Asset, ".zip"),
			Asset:       item.Asset,
			Category:    item.Category,
			Name:        item.Name,
			Path:        item.Path,
			Size:        asset.Size,
			UpdatedAt:   asset.UpdatedAt,
			Digest:      digest,
			DownloadURL: asset.BrowserDownloadURL,
		})
	}
	return courses, nil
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

func (s *GitHubReleaseSource) getJSON(ctx context.Context, rawURL string, out any) error {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return err
	}
	request.Header.Set("Accept", "application/vnd.github+json")
	request.Header.Set("X-GitHub-Api-Version", "2022-11-28")
	request.Header.Set("User-Agent", "Luotopia-Server")
	if s.token != "" {
		request.Header.Set("Authorization", "Bearer "+s.token)
	}
	response, err := s.client.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 8<<20))
	if err != nil {
		return err
	}
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("github api %d: %s", response.StatusCode, truncate(string(body), 300))
	}
	return json.Unmarshal(body, out)
}

func truncate(text string, limit int) string {
	if len(text) <= limit {
		return text
	}
	return text[:limit]
}
