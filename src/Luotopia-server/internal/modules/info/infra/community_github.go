package infra

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"

	"github.com/openwhu/luotopia/server/internal/modules/info/app"
	"github.com/openwhu/luotopia/server/internal/modules/info/domain"
)

const githubAPIBase = "https://api.github.com"

type GitHubCommunityClient struct {
	owner  string
	repo   string
	branch string
	path   string
	token  string
	client *http.Client
}

func NewGitHubCommunityClient(owner, repo, branch, path, token string) *GitHubCommunityClient {
	return &GitHubCommunityClient{
		owner:  owner,
		repo:   repo,
		branch: branch,
		path:   strings.Trim(strings.TrimSpace(path), "/"),
		token:  token,
		client: &http.Client{Timeout: 30 * time.Second},
	}
}

type githubTreeResponse struct {
	Tree      []githubTreeEntry `json:"tree"`
	Truncated bool              `json:"truncated"`
}

type githubTreeEntry struct {
	Path string `json:"path"`
	Type string `json:"type"`
	SHA  string `json:"sha"`
	Size int64  `json:"size"`
}

type githubBlobResponse struct {
	Content  string `json:"content"`
	Encoding string `json:"encoding"`
}

func (c *GitHubCommunityClient) ListDefinitions(ctx context.Context) ([]app.CommunityFile, error) {
	if c.owner == "" || c.repo == "" {
		return nil, fmt.Errorf("社区源仓库未配置")
	}
	treeURL := fmt.Sprintf("%s/repos/%s/%s/git/trees/%s?recursive=1",
		githubAPIBase,
		url.PathEscape(c.owner),
		url.PathEscape(c.repo),
		url.PathEscape(c.branch),
	)
	var tree githubTreeResponse
	if err := c.getJSON(ctx, treeURL, &tree); err != nil {
		return nil, err
	}
	if tree.Truncated {
		return nil, fmt.Errorf("社区源仓库目录过大，Git Tree 响应被截断")
	}

	prefix := c.path + "/"
	entries := make([]githubTreeEntry, 0)
	for _, entry := range tree.Tree {
		if entry.Type != "blob" || !strings.HasPrefix(entry.Path, prefix) {
			continue
		}
		relative := strings.TrimPrefix(entry.Path, prefix)
		if relative == "" || !strings.HasSuffix(relative, ".json") {
			continue
		}
		parts := strings.Split(relative, "/")
		if len(parts) > 2 || (len(parts) == 2 && (parts[0] == "" || parts[1] == "")) {
			continue
		}
		entries = append(entries, entry)
	}
	if len(entries) > 500 {
		return nil, fmt.Errorf("inform-plugins 下的源定义超过 500 个")
	}
	sort.Slice(entries, func(i, j int) bool { return entries[i].Path < entries[j].Path })

	files := make([]app.CommunityFile, 0, len(entries))
	for _, entry := range entries {
		relative := strings.TrimPrefix(entry.Path, prefix)
		parts := strings.Split(relative, "/")
		directory := ""
		if len(parts) == 2 {
			directory = parts[0]
		}
		if entry.Size == 0 {
			files = append(files, app.CommunityFile{Path: entry.Path, Directory: directory, Invalid: "文件为空"})
			continue
		}
		if entry.Size > domain.MaxDefinitionBytes {
			files = append(files, app.CommunityFile{Path: entry.Path, Directory: directory, Invalid: fmt.Sprintf("文件超过 %d 字节", domain.MaxDefinitionBytes)})
			continue
		}
		data, err := c.getBlob(ctx, entry.SHA)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", entry.Path, err)
		}
		files = append(files, app.CommunityFile{Path: entry.Path, Directory: directory, Data: data})
	}
	return files, nil
}

func (c *GitHubCommunityClient) getBlob(ctx context.Context, sha string) ([]byte, error) {
	blobURL := fmt.Sprintf("%s/repos/%s/%s/git/blobs/%s",
		githubAPIBase,
		url.PathEscape(c.owner),
		url.PathEscape(c.repo),
		url.PathEscape(sha),
	)
	var blob githubBlobResponse
	if err := c.getJSON(ctx, blobURL, &blob); err != nil {
		return nil, err
	}
	if blob.Encoding != "base64" {
		return nil, fmt.Errorf("不支持的 blob 编码: %s", blob.Encoding)
	}
	data, err := base64.StdEncoding.DecodeString(blob.Content)
	if err != nil {
		return nil, fmt.Errorf("解码 blob 失败: %w", err)
	}
	if len(data) > domain.MaxDefinitionBytes {
		return nil, fmt.Errorf("文件超过 %d 字节", domain.MaxDefinitionBytes)
	}
	return data, nil
}

func (c *GitHubCommunityClient) getJSON(ctx context.Context, rawURL string, out any) error {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return err
	}
	request.Header.Set("Accept", "application/vnd.github+json")
	request.Header.Set("X-GitHub-Api-Version", "2022-11-28")
	request.Header.Set("User-Agent", "Luotopia-Server")
	if c.token != "" {
		request.Header.Set("Authorization", "Bearer "+c.token)
	}
	response, err := c.client.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 8<<20))
	if err != nil {
		return err
	}
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("github api %d: %s", response.StatusCode, truncateText(string(body), 300))
	}
	if err := json.Unmarshal(body, out); err != nil {
		return fmt.Errorf("解析 github 响应失败: %w", err)
	}
	return nil
}

func truncateText(value string, limit int) string {
	value = strings.TrimSpace(value)
	runes := []rune(value)
	if len(runes) <= limit {
		return value
	}
	return string(runes[:limit]) + "…"
}
