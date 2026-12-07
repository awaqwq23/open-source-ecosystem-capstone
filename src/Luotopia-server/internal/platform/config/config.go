package config

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/joho/godotenv"
)

type Config struct {
	Environment     string
	HTTP            HTTPConfig
	Database        DatabaseConfig
	Redis           RedisConfig
	Storage         StorageConfig
	Auth            AuthConfig
	Admin           AdminConfig
	Weather         WeatherConfig
	SchoolTimetable SchoolTimetableConfig
	CourseReview    CourseReviewConfig
	StudyMaterials  StudyMaterialsConfig
	Info            InfoConfig
	OpenClaw        OpenClawConfig
	SMS             SMSConfig
	Email           EmailConfig
}

type StudyMaterialsConfig struct {
	Enabled      bool
	RepoOwner    string
	RepoName     string
	ReleaseTag   string
	SyncInterval time.Duration
	Token        string
}

// OpenClawConfig 线 B（OpenClaw 委托）配置；VaultKey 为空时整个模块不启用。
type OpenClawConfig struct {
	// VaultKey AES-256-GCM 密钥（base64 标准编码，32 字节）。
	VaultKey string
	// ChannelToken Gateway channel 插件的长期凭证。
	ChannelToken string
	// ServiceToken 内部接口（薄转发工具、会话读取）的服务间凭证。
	ServiceToken string
	// SessionTTL WHU 会话托管有效期上限；0 表示不设上限，随 App 的会话一起失效。
	SessionTTL time.Duration
	// AllowWrites 是否允许写工具（场馆取消/退款/删除订单）。默认关闭。
	AllowWrites bool
}

type InfoConfig struct {
	CommunityRepoOwner    string
	CommunityRepoName     string
	CommunityBranch       string
	CommunityPath         string
	CommunityToken        string
	CommunitySyncInterval time.Duration
	ArchiveDSN            string
	FetchWorkers          int
	FetchBatchSize        int
	InitialSeedDays       int
	WHUSeedPages          int
}

type WeatherConfig struct {
	APIKey   string
	APIHost  string
	Location string
	CacheTTL time.Duration
}

type SchoolTimetableConfig struct {
}

// CourseReviewConfig 课程评价系统业务策略数值，均可缺省，不写死在数据库。
type CourseReviewConfig struct {
	// PointsPerReview 发一条评价奖励的积分。
	PointsPerReview int
	// AccessCostPerDay 兑换查询权限的每日积分单价。
	AccessCostPerDay int
	// MaxRedeemDays 单次兑换最长天数（0 表示不限制）。
	MaxRedeemDays int
}

type HTTPConfig struct {
	Address         string
	ReadTimeout     time.Duration
	WriteTimeout    time.Duration
	ShutdownTimeout time.Duration
}

type DatabaseConfig struct {
	URL string
}

type RedisConfig struct {
	URL string
}

type StorageConfig struct {
	Endpoint       string
	Bucket         string
	Region         string
	AccessKey      string
	SecretKey      string
	PublicBaseURL  string
	UseSSL         bool
	ForcePathStyle bool
}

type AuthConfig struct {
	AccessTokenSecret string
	AccessTokenTTL    time.Duration
	RefreshTokenTTL   time.Duration
}

type AdminConfig struct {
	Phone string
	Email string
}

type SMSConfig struct {
	TencentSecretID   string
	TencentSecretKey  string
	TencentRegion     string
	TencentAppID      string
	TencentSignName   string
	TencentTemplateID string
}

type EmailConfig struct {
	SMTPHost     string
	SMTPPort     string
	SMTPUsername string
	SMTPPassword string
	SMTPFrom     string
}

func Load() Config {
	loadDotEnv()

	return Config{
		Environment: requiredEnv("LUOTOPIA_ENV"),
		HTTP: HTTPConfig{
			Address:         requiredEnv("LUOTOPIA_HTTP_ADDR"),
			ReadTimeout:     requiredDurationEnv("LUOTOPIA_HTTP_READ_TIMEOUT"),
			WriteTimeout:    requiredDurationEnv("LUOTOPIA_HTTP_WRITE_TIMEOUT"),
			ShutdownTimeout: requiredDurationEnv("LUOTOPIA_HTTP_SHUTDOWN_TIMEOUT"),
		},
		Database: DatabaseConfig{URL: runtimeEndpointEnv("LUOTOPIA_DATABASE_URL")},
		Redis:    RedisConfig{URL: runtimeEndpointEnv("LUOTOPIA_REDIS_URL")},
		Storage: StorageConfig{
			Endpoint:       optionalEnv("LUOTOPIA_STORAGE_ENDPOINT", ""),
			Bucket:         optionalEnv("LUOTOPIA_STORAGE_BUCKET", ""),
			Region:         optionalEnv("LUOTOPIA_STORAGE_REGION", ""),
			AccessKey:      optionalEnv("LUOTOPIA_STORAGE_ACCESS_KEY", ""),
			SecretKey:      optionalEnv("LUOTOPIA_STORAGE_SECRET_KEY", ""),
			PublicBaseURL:  optionalEnv("LUOTOPIA_STORAGE_PUBLIC_BASE_URL", ""),
			UseSSL:         optionalBoolEnv("LUOTOPIA_STORAGE_USE_SSL", true),
			ForcePathStyle: optionalBoolEnv("LUOTOPIA_STORAGE_FORCE_PATH_STYLE", true),
		},
		Auth: AuthConfig{
			AccessTokenSecret: requiredEnv("LUOTOPIA_AUTH_ACCESS_TOKEN_SECRET"),
			AccessTokenTTL:    requiredDurationEnv("LUOTOPIA_AUTH_ACCESS_TOKEN_TTL"),
			RefreshTokenTTL:   requiredDurationEnv("LUOTOPIA_AUTH_REFRESH_TOKEN_TTL"),
		},
		Admin: AdminConfig{
			Phone: os.Getenv("LUOTOPIA_ADMIN_PHONE"),
			Email: os.Getenv("LUOTOPIA_ADMIN_EMAIL"),
		},
		Weather: WeatherConfig{
			APIKey:   declaredEnv("LUOTOPIA_WEATHER_API_KEY"),
			APIHost:  declaredEnv("LUOTOPIA_WEATHER_API_HOST"),
			Location: declaredEnv("LUOTOPIA_WEATHER_LOCATION"),
			CacheTTL: requiredDurationEnv("LUOTOPIA_WEATHER_CACHE_TTL"),
		},
		SchoolTimetable: SchoolTimetableConfig{},
		CourseReview: CourseReviewConfig{
			PointsPerReview:  optionalIntEnv("LUOTOPIA_COURSE_REVIEW_POINTS_PER_REVIEW", 100),
			AccessCostPerDay: optionalIntEnv("LUOTOPIA_COURSE_REVIEW_ACCESS_COST_PER_DAY", 3),
			MaxRedeemDays:    optionalIntEnv("LUOTOPIA_COURSE_REVIEW_MAX_REDEEM_DAYS", 90),
		},
		StudyMaterials: StudyMaterialsConfig{
			Enabled:      optionalBoolEnv("LUOTOPIA_STUDY_MATERIALS_ENABLED", true),
			RepoOwner:    optionalEnv("LUOTOPIA_STUDY_MATERIALS_REPO_OWNER", "openwhu"),
			RepoName:     optionalEnv("LUOTOPIA_STUDY_MATERIALS_REPO_NAME", "OpenWHU"),
			ReleaseTag:   optionalEnv("LUOTOPIA_STUDY_MATERIALS_RELEASE_TAG", "courses-latest"),
			SyncInterval: optionalDurationEnv("LUOTOPIA_STUDY_MATERIALS_SYNC_INTERVAL", 86400),
			Token:        optionalEnv("LUOTOPIA_STUDY_MATERIALS_GITHUB_TOKEN", ""),
		},
		OpenClaw: OpenClawConfig{
			VaultKey:     optionalEnv("LUOTOPIA_OPENCLAW_VAULT_KEY", ""),
			ChannelToken: optionalEnv("LUOTOPIA_OPENCLAW_CHANNEL_TOKEN", ""),
			ServiceToken: optionalEnv("LUOTOPIA_OPENCLAW_SERVICE_TOKEN", ""),
			SessionTTL:   optionalNonNegativeDurationEnv("LUOTOPIA_OPENCLAW_SESSION_TTL", 0),
			AllowWrites:  optionalBoolEnv("LUOTOPIA_OPENCLAW_ALLOW_WRITES", false),
		},
		Info: InfoConfig{
			CommunityRepoOwner:    optionalEnv("LUOTOPIA_INFO_COMMUNITY_REPO_OWNER", "Enchograph"),
			CommunityRepoName:     optionalEnv("LUOTOPIA_INFO_COMMUNITY_REPO_NAME", "luotopia-plugins"),
			CommunityBranch:       optionalEnv("LUOTOPIA_INFO_COMMUNITY_BRANCH", "main"),
			CommunityPath:         optionalEnv("LUOTOPIA_INFO_COMMUNITY_PATH", "inform-plugins"),
			CommunityToken:        optionalEnv("LUOTOPIA_INFO_COMMUNITY_TOKEN", ""),
			CommunitySyncInterval: optionalDurationEnv("LUOTOPIA_INFO_COMMUNITY_SYNC_INTERVAL", 900),
			ArchiveDSN:            optionalEnv("LUOTOPIA_INFO_ARCHIVE_DSN", ""),
			FetchWorkers:          optionalIntEnv("LUOTOPIA_INFO_FETCH_WORKERS", 2),
			FetchBatchSize:        optionalIntEnv("LUOTOPIA_INFO_FETCH_BATCH_SIZE", 100),
			InitialSeedDays:       optionalIntEnv("LUOTOPIA_INFO_INITIAL_SEED_DAYS", 30),
			WHUSeedPages:          optionalIntEnv("LUOTOPIA_INFO_WHU_SEED_PAGES", 3),
		},
		SMS: SMSConfig{
			TencentSecretID:   declaredEnv("LUOTOPIA_TENCENT_SMS_SECRET_ID"),
			TencentSecretKey:  declaredEnv("LUOTOPIA_TENCENT_SMS_SECRET_KEY"),
			TencentRegion:     requiredEnv("LUOTOPIA_TENCENT_SMS_REGION"),
			TencentAppID:      declaredEnv("LUOTOPIA_TENCENT_SMS_APP_ID"),
			TencentSignName:   declaredEnv("LUOTOPIA_TENCENT_SMS_SIGN_NAME"),
			TencentTemplateID: declaredEnv("LUOTOPIA_TENCENT_SMS_TEMPLATE_ID"),
		},
		Email: EmailConfig{
			SMTPHost:     declaredEnv("LUOTOPIA_SMTP_HOST"),
			SMTPPort:     requiredEnv("LUOTOPIA_SMTP_PORT"),
			SMTPUsername: declaredEnv("LUOTOPIA_SMTP_USERNAME"),
			SMTPPassword: declaredEnv("LUOTOPIA_SMTP_PASSWORD"),
			SMTPFrom:     declaredEnv("LUOTOPIA_SMTP_FROM"),
		},
	}
}

func loadDotEnv() {
	if err := godotenv.Load("configs/.env"); err == nil {
		return
	}
	if err := godotenv.Load(".env"); err == nil {
		return
	}
	panic("无法加载 .env 配置")
}

func declaredEnv(key string) string {
	value, ok := os.LookupEnv(key)
	if !ok {
		panic(fmt.Sprintf("缺少环境变量：%s", key))
	}
	return value
}

func requiredEnv(key string) string {
	value := declaredEnv(key)
	if value == "" {
		panic(fmt.Sprintf("环境变量 %s 不能为空", key))
	}
	return value
}

func optionalEnv(key string, fallback string) string {
	value := strings.TrimSpace(os.Getenv(key))
	if value == "" {
		return fallback
	}
	return value
}

func optionalBoolEnv(key string, fallback bool) bool {
	value := strings.TrimSpace(os.Getenv(key))
	if value == "" {
		return fallback
	}
	parsed, err := strconv.ParseBool(value)
	if err != nil {
		panic(fmt.Sprintf("环境变量 %s 必须是布尔值", key))
	}
	return parsed
}

func optionalIntEnv(key string, fallback int) int {
	value := strings.TrimSpace(os.Getenv(key))
	if value == "" {
		return fallback
	}
	parsed, err := strconv.Atoi(value)
	if err != nil {
		panic(fmt.Sprintf("环境变量 %s 必须是整数", key))
	}
	return parsed
}

func runtimeEndpointEnv(key string) string {
	value := declaredEnv(key)
	if os.Getenv("LUOTOPIA_RUNTIME") != "container" {
		return value
	}
	containerKey := strings.Replace(key, "LUOTOPIA_", "LUOTOPIA_CONTAINER_", 1)
	if containerValue := strings.TrimSpace(os.Getenv(containerKey)); containerValue != "" {
		return containerValue
	}
	return value
}

func parseCommaList(raw string) []string {
	if raw == "" {
		return nil
	}
	parts := strings.Split(raw, ",")
	result := make([]string, 0, len(parts))
	for _, p := range parts {
		if trimmed := strings.TrimSpace(p); trimmed != "" {
			result = append(result, trimmed)
		}
	}
	return result
}

func optionalDurationEnv(key string, fallbackSeconds int) time.Duration {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return time.Duration(fallbackSeconds) * time.Second
	}
	seconds, err := strconv.Atoi(raw)
	if err != nil || seconds <= 0 {
		panic(fmt.Sprintf("环境变量 %s 必须是正整数秒数", key))
	}
	return time.Duration(seconds) * time.Second
}

// optionalNonNegativeDurationEnv 允许 0，用于表达“不设上限”。
func optionalNonNegativeDurationEnv(key string, fallbackSeconds int) time.Duration {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return time.Duration(fallbackSeconds) * time.Second
	}
	seconds, err := strconv.Atoi(raw)
	if err != nil || seconds < 0 {
		panic(fmt.Sprintf("环境变量 %s 必须是非负整数秒数", key))
	}
	return time.Duration(seconds) * time.Second
}

func requiredDurationEnv(key string) time.Duration {
	raw := requiredEnv(key)
	if raw == "" {
		panic(fmt.Sprintf("缺少环境变量：%s", key))
	}

	seconds, err := strconv.Atoi(raw)
	if err != nil || seconds <= 0 {
		panic(fmt.Sprintf("环境变量 %s 必须是正整数秒数", key))
	}
	return time.Duration(seconds) * time.Second
}
