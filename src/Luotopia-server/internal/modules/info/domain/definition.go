package domain

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/url"
	"regexp"
	"strings"
)

const (
	MaxDefinitionBytes          = 32 * 1024
	MinFetchIntervalMinutes     = 15
	MaxFetchIntervalMinutes     = 7 * 24 * 60
	DefaultFetchIntervalMinutes = 60
)

var (
	idPattern            = regexp.MustCompile(`^[a-z][a-z0-9]*(?:[.-][a-z0-9]+)+$`)
	versionPattern       = regexp.MustCompile(`^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$`)
	xiaohongshuIDPattern = regexp.MustCompile(`^[0-9a-f]{24}$`)
)

var platformStrategies = map[Platform][]Strategy{
	PlatformWeChatMP:    {StrategyArchive},
	PlatformRSS:         {StrategyRSS},
	PlatformWHUNews:     {StrategyWHUNews},
	PlatformXiaohongshu: {StrategyXiaohongshu},
}

type SourceDefinition struct {
	SchemaVersion        int             `json:"schemaVersion"`
	ID                   string          `json:"id"`
	Version              string          `json:"version"`
	Name                 string          `json:"name"`
	Description          string          `json:"description"`
	Author               string          `json:"author"`
	License              string          `json:"license"`
	Platform             Platform        `json:"platform"`
	ExternalID           string          `json:"externalId"`
	Strategy             Strategy        `json:"strategy,omitempty"`
	StrategyConfig       json.RawMessage `json:"strategyConfig,omitempty"`
	FetchIntervalMinutes int             `json:"fetchIntervalMinutes"`
	Tags                 []string        `json:"tags"`
	WebsiteURL           string          `json:"websiteUrl"`
	Icon                 string          `json:"icon"`
}

func DefaultStrategy(platform Platform) (Strategy, bool) {
	strategies := platformStrategies[platform]
	if len(strategies) == 0 {
		return "", false
	}
	return strategies[0], true
}

func IsStrategySupported(platform Platform, strategy Strategy) bool {
	for _, candidate := range platformStrategies[platform] {
		if candidate == strategy {
			return true
		}
	}
	return false
}

func DecodeDefinition(raw []byte) (SourceDefinition, Strategy, error) {
	if len(raw) == 0 {
		return SourceDefinition{}, "", fmt.Errorf("源定义文件为空")
	}
	if len(raw) > MaxDefinitionBytes {
		return SourceDefinition{}, "", fmt.Errorf("源定义超过 %d 字节", MaxDefinitionBytes)
	}
	if err := checkDuplicateKeys(raw); err != nil {
		return SourceDefinition{}, "", err
	}

	var def SourceDefinition
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&def); err != nil {
		return SourceDefinition{}, "", fmt.Errorf("解析源定义失败: %w", err)
	}
	if _, err := decoder.Token(); err != io.EOF {
		return SourceDefinition{}, "", fmt.Errorf("源定义包含多余内容")
	}

	strategy, err := validateDefinition(&def)
	if err != nil {
		return SourceDefinition{}, "", err
	}
	return def, strategy, nil
}

func validateDefinition(def *SourceDefinition) (Strategy, error) {
	if def.SchemaVersion != 1 {
		return "", fmt.Errorf("不支持的 schemaVersion: %d", def.SchemaVersion)
	}
	if !idPattern.MatchString(def.ID) || strings.HasPrefix(def.ID, "luotopia.") {
		return "", fmt.Errorf("id 格式无效或使用了保留前缀: %s", def.ID)
	}
	if !versionPattern.MatchString(def.Version) {
		return "", fmt.Errorf("version 必须是 major.minor.patch: %s", def.Version)
	}
	if err := requireText("name", def.Name, 64); err != nil {
		return "", err
	}
	if err := limitText("description", def.Description, 512); err != nil {
		return "", err
	}
	if err := requireText("author", def.Author, 64); err != nil {
		return "", err
	}
	if err := requireText("license", def.License, 64); err != nil {
		return "", err
	}
	if err := limitText("icon", def.Icon, 256); err != nil {
		return "", err
	}
	if def.WebsiteURL != "" {
		if err := validateHTTPURL(def.WebsiteURL); err != nil {
			return "", fmt.Errorf("websiteUrl 无效: %w", err)
		}
	}
	if def.Tags == nil {
		def.Tags = []string{}
	}
	if len(def.Tags) > 10 {
		return "", fmt.Errorf("tags 最多 10 个")
	}
	seenTags := make(map[string]struct{}, len(def.Tags))
	for _, tag := range def.Tags {
		if err := requireText("tags[]", tag, 32); err != nil {
			return "", err
		}
		if _, ok := seenTags[tag]; ok {
			return "", fmt.Errorf("tags 重复: %s", tag)
		}
		seenTags[tag] = struct{}{}
	}

	switch def.Platform {
	case PlatformWeChatMP:
		if err := validateWeChatExternalID(def.ExternalID); err != nil {
			return "", err
		}
	case PlatformRSS:
		if err := validateHTTPURL(def.ExternalID); err != nil {
			return "", fmt.Errorf("externalId 必须是 RSS/Atom 地址: %w", err)
		}
	case PlatformWHUNews:
		if err := validateWHUNewsURL(def.ExternalID); err != nil {
			return "", fmt.Errorf("externalId 必须是武大新闻网栏目地址: %w", err)
		}
	case PlatformXiaohongshu:
		userID, err := normalizeXiaohongshuExternalID(def.ExternalID)
		if err != nil {
			return "", fmt.Errorf("externalId 必须是小红书用户 ID 或主页地址: %w", err)
		}
		def.ExternalID = userID
	case PlatformWeibo:
		return "", fmt.Errorf("平台 %s 暂未支持", def.Platform)
	default:
		return "", fmt.Errorf("未知平台: %s", def.Platform)
	}

	strategy, ok := DefaultStrategy(def.Platform)
	if !ok {
		return "", ErrUnsupportedStrategy
	}
	if def.Strategy != "" {
		if !IsStrategySupported(def.Platform, def.Strategy) {
			return "", fmt.Errorf("平台 %s 不支持策略 %s", def.Platform, def.Strategy)
		}
		strategy = def.Strategy
	}
	if !isEmptyStrategyConfig(def.StrategyConfig) {
		return "", fmt.Errorf("策略 %s 不接受 strategyConfig", strategy)
	}

	if def.FetchIntervalMinutes == 0 {
		def.FetchIntervalMinutes = DefaultFetchIntervalMinutes
	}
	if def.FetchIntervalMinutes < MinFetchIntervalMinutes || def.FetchIntervalMinutes > MaxFetchIntervalMinutes {
		return "", fmt.Errorf("fetchIntervalMinutes 必须在 %d 到 %d 之间", MinFetchIntervalMinutes, MaxFetchIntervalMinutes)
	}
	return strategy, nil
}

func validateWeChatExternalID(raw string) error {
	if raw == "" {
		return fmt.Errorf("externalId 不能为空")
	}
	if len(raw) > 256 {
		return fmt.Errorf("externalId 太长")
	}
	if strings.TrimSpace(raw) != raw || strings.ContainsAny(raw, " \t\r\n") {
		return fmt.Errorf("externalId 不能包含空白字符")
	}
	return nil
}

func normalizeXiaohongshuExternalID(raw string) (string, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "", fmt.Errorf("不能为空")
	}
	if xiaohongshuIDPattern.MatchString(raw) {
		return raw, nil
	}
	parsed, err := url.Parse(raw)
	if err != nil {
		return "", err
	}
	if parsed.Scheme != "https" || !strings.EqualFold(parsed.Hostname(), "www.xiaohongshu.com") {
		return "", fmt.Errorf("只支持 https://www.xiaohongshu.com/user/profile/<id>")
	}
	segments := strings.Split(strings.Trim(parsed.Path, "/"), "/")
	if len(segments) != 3 || segments[0] != "user" || segments[1] != "profile" {
		return "", fmt.Errorf("路径必须是 /user/profile/<id>")
	}
	userID := segments[2]
	if !xiaohongshuIDPattern.MatchString(userID) {
		return "", fmt.Errorf("用户 ID 格式无效")
	}
	return userID, nil
}

func validateWHUNewsURL(raw string) error {
	if err := validateHTTPURL(raw); err != nil {
		return err
	}
	parsed, err := url.Parse(raw)
	if err != nil {
		return err
	}
	if parsed.Scheme != "https" {
		return fmt.Errorf("只支持 https")
	}
	if !strings.EqualFold(parsed.Hostname(), "news.whu.edu.cn") {
		return fmt.Errorf("只允许 news.whu.edu.cn")
	}
	return nil
}

func validateHTTPURL(raw string) error {
	if len(raw) > 2048 {
		return fmt.Errorf("URL 太长")
	}
	parsed, err := url.Parse(raw)
	if err != nil {
		return err
	}
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return fmt.Errorf("只支持 http/https")
	}
	if parsed.Host == "" {
		return fmt.Errorf("缺少主机名")
	}
	if parsed.User != nil {
		return fmt.Errorf("不允许携带用户信息")
	}
	return nil
}

func isEmptyStrategyConfig(raw json.RawMessage) bool {
	trimmed := bytes.TrimSpace(raw)
	return len(trimmed) == 0 || bytes.Equal(trimmed, []byte("null")) || bytes.Equal(trimmed, []byte("{}"))
}

func requireText(field, value string, limit int) error {
	if value == "" {
		return fmt.Errorf("%s 不能为空", field)
	}
	return limitText(field, value, limit)
}

func limitText(field, value string, limit int) error {
	if len(value) > limit {
		return fmt.Errorf("%s 超过 %d 字符", field, limit)
	}
	return nil
}

func checkDuplicateKeys(raw []byte) error {
	decoder := json.NewDecoder(bytes.NewReader(raw))
	if err := walkJSON(decoder); err != nil {
		return err
	}
	if _, err := decoder.Token(); err != io.EOF {
		return fmt.Errorf("源定义包含多余内容")
	}
	return nil
}

func walkJSON(decoder *json.Decoder) error {
	token, err := decoder.Token()
	if err != nil {
		return fmt.Errorf("JSON 格式无效: %w", err)
	}
	delim, ok := token.(json.Delim)
	if !ok {
		return nil
	}
	switch delim {
	case '{':
		seen := make(map[string]struct{})
		for decoder.More() {
			keyToken, err := decoder.Token()
			if err != nil {
				return fmt.Errorf("JSON 格式无效: %w", err)
			}
			key, ok := keyToken.(string)
			if !ok {
				return fmt.Errorf("JSON 对象键无效")
			}
			if _, exists := seen[key]; exists {
				return fmt.Errorf("重复的 JSON 键: %s", key)
			}
			seen[key] = struct{}{}
			if err := walkJSON(decoder); err != nil {
				return err
			}
		}
		_, err = decoder.Token()
		return err
	case '[':
		for decoder.More() {
			if err := walkJSON(decoder); err != nil {
				return err
			}
		}
		_, err := decoder.Token()
		return err
	default:
		return fmt.Errorf("JSON 格式无效")
	}
}
