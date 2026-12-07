package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	adminapp "github.com/openwhu/luotopia/server/internal/backend/admin/app"
	admininfra "github.com/openwhu/luotopia/server/internal/backend/admin/infra"
	admintransport "github.com/openwhu/luotopia/server/internal/backend/admin/transport"
	authapp "github.com/openwhu/luotopia/server/internal/modules/account/auth/app"
	authinfra "github.com/openwhu/luotopia/server/internal/modules/account/auth/infra"
	authtransport "github.com/openwhu/luotopia/server/internal/modules/account/auth/transport"
	syncapp "github.com/openwhu/luotopia/server/internal/modules/agenda-sync/app"
	syncinfra "github.com/openwhu/luotopia/server/internal/modules/agenda-sync/infra"
	synctransport "github.com/openwhu/luotopia/server/internal/modules/agenda-sync/transport"
	infoapp "github.com/openwhu/luotopia/server/internal/modules/info/app"
	infoinfra "github.com/openwhu/luotopia/server/internal/modules/info/infra"
	infotransport "github.com/openwhu/luotopia/server/internal/modules/info/transport"
	openclawapp "github.com/openwhu/luotopia/server/internal/modules/openclaw/app"
	openclawinfra "github.com/openwhu/luotopia/server/internal/modules/openclaw/infra"
	openclawtransport "github.com/openwhu/luotopia/server/internal/modules/openclaw/transport"
	openclawwhu "github.com/openwhu/luotopia/server/internal/modules/openclaw/whufetch"
	hotapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/hot_update/app"
	hotinfra "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/hot_update/infra"
	hottransport "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/hot_update/transport"
	notiapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/notification/app"
	notiinfra "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/notification/infra"
	notitransport "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/notification/transport"
	pullapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/pull/app"
	pulltransport "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/pull/transport"
	statsapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/user-stats/app"
	statsinfra "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/user-stats/infra"
	weatherapp "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/weather/app"
	weatherinfra "github.com/openwhu/luotopia/server/internal/modules/push-and-pull/weather/infra"
	coursereviewapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/app"
	coursereviewinfra "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/infra"
	coursereviewtransport "github.com/openwhu/luotopia/server/internal/modules/sub_apps/course_review/transport"
	schoolapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/app"
	schoolinfra "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/infra"
	schooltransport "github.com/openwhu/luotopia/server/internal/modules/sub_apps/school_timetable/transport"
	studymaterialsapp "github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/app"
	studymaterialsinfra "github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/infra"
	studymaterialstransport "github.com/openwhu/luotopia/server/internal/modules/sub_apps/study-materials/transport"
	weathercache "github.com/openwhu/luotopia/server/internal/platform/cache"
	"github.com/openwhu/luotopia/server/internal/platform/config"
	"github.com/openwhu/luotopia/server/internal/platform/database"
	httpserver "github.com/openwhu/luotopia/server/internal/platform/http"
	"github.com/openwhu/luotopia/server/internal/platform/logger"
	"github.com/openwhu/luotopia/server/internal/platform/scheduler"
	"github.com/openwhu/luotopia/server/internal/platform/storage"
	"github.com/redis/go-redis/v9"
	"gorm.io/gorm"
)

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	cfg := config.Load()
	log := logger.New(cfg.Environment)

	server := httpserver.New(cfg.HTTP, log)
	server.RegisterHealth()
	server.RegisterRouteGroups()

	db := openDB(cfg, log)
	rdb := openRedis(cfg, log)
	weatherSvc := newWeatherService(cfg, rdb)
	schoolTimetableSvc := newSchoolTimetableService(cfg, db, log)

	registerAuth(server, cfg, log, db, rdb)
	registerSync(server, cfg, db)
	registerPull(server, cfg, db, weatherSvc, schoolTimetableSvc)
	registerAdmin(server, cfg, db, weatherSvc, schoolTimetableSvc)
	registerSchoolTimetableAPI(server, schoolTimetableSvc)
	courseReviewSvc := registerCourseReviewAPI(server, cfg, db)
	infoSvc := registerInfo(ctx, server, cfg, log, db)
	studyMaterialsSvc := registerStudyMaterials(ctx, server, cfg, log, db)
	registerOpenClaw(server, cfg, log, db, weatherSvc, schoolTimetableSvc, courseReviewSvc, infoSvc, studyMaterialsSvc)
	registerNotificationAPI(server, cfg, db)
	registerHotUpdateAPI(server, cfg, db)
	registerWeatherRefresh(ctx, cfg, weatherSvc, log)

	// Graceful shutdown
	sigCtx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	go func() {
		<-sigCtx.Done()
		log.Info("正在关闭服务...")
		cancel()
	}()

	if err := server.ListenAndServe(ctx); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Error("服务启动失败", slog.String("error", err.Error()))
		os.Exit(1)
	}
}

func openDB(cfg config.Config, log *slog.Logger) *gorm.DB {
	if cfg.Database.URL == "" {
		log.Error("缺少数据库连接配置", slog.String("env", "LUOTOPIA_DATABASE_URL"))
		os.Exit(1)
	}
	db, err := database.OpenPostgres(cfg.Database.URL)
	if err != nil {
		log.Error("数据库连接失败", slog.String("error", err.Error()))
		os.Exit(1)
	}
	sqlDB, err := db.DB()
	if err != nil {
		log.Error("数据库句柄获取失败", slog.String("error", err.Error()))
		os.Exit(1)
	}
	if err := sqlDB.PingContext(context.Background()); err != nil {
		log.Error("数据库连接不可用", slog.String("error", err.Error()))
		os.Exit(1)
	}
	return db
}

func openRedis(cfg config.Config, log *slog.Logger) *redis.Client {
	if cfg.Redis.URL == "" {
		return nil
	}
	options, err := redis.ParseURL(cfg.Redis.URL)
	if err != nil {
		log.Warn("Redis 配置无效，缓存功能不可用", slog.String("error", err.Error()))
		return nil
	}
	client := redis.NewClient(options)
	if err := client.Ping(context.Background()).Err(); err != nil {
		log.Warn("Redis 连接失败，缓存功能不可用", slog.String("error", err.Error()))
		return nil
	}
	return client
}

func registerSync(server *httpserver.Server, cfg config.Config, db *gorm.DB) {
	service := syncapp.NewService(syncinfra.NewGormRepository(db))
	synctransport.NewHandler(service, cfg.Auth.AccessTokenSecret).Register(server.ClientAPI())
}

func registerAuth(server *httpserver.Server, cfg config.Config, log *slog.Logger, db *gorm.DB, rdb *redis.Client) {
	users := authinfra.NewGormUserRepository(db)

	var codes authapp.VerificationCodeStore
	if rdb != nil {
		codes = authinfra.NewRedisVerificationCodeStore(rdb)
	} else {
		log.Error("缺少 Redis 连接，验证码功能不可用")
		os.Exit(1)
	}

	service := authapp.NewService(authapp.ServiceConfig{
		Users:           users,
		Codes:           codes,
		Sender:          authinfra.CompositeVerificationSender{SMS: authinfra.NewTencentSMSSender(cfg.SMS), Email: authinfra.NewSMTPSender(cfg.Email), Logger: log},
		Hasher:          authinfra.Argon2idPasswordHasher{},
		Tokens:          authinfra.NewJWTIssuer(cfg.Auth.AccessTokenSecret, cfg.Auth.AccessTokenTTL),
		SessionDuration: cfg.Auth.RefreshTokenTTL,
	})
	authtransport.NewHandler(service, cfg.Auth.AccessTokenSecret).Register(server.ClientAPI())
}

func registerAdmin(server *httpserver.Server, cfg config.Config, db *gorm.DB, weatherSvc *weatherapp.Service, schoolTimetableSvc *schoolapp.Service) {
	if db == nil {
		return
	}
	notiRepo := notiinfra.NewGormRepository(db)
	notiSvc := notiapp.NewService(notiRepo)

	hotRepo := hotinfra.NewGormRepository(db)
	hotSvc := hotapp.NewService(hotRepo)

	adminRepo := admininfra.NewGormRepository(db)
	identityRepo := authinfra.NewGormUserRepository(db)
	service := adminapp.NewService("0.1.0", db, adminRepo, identityRepo, cfg.Admin.Phone, cfg.Admin.Email, notiSvc, hotSvc, weatherSvc, "scripts")
	admintransport.NewHandler(service, cfg.Auth.AccessTokenSecret).Register(server.AdminAPI())
	if schoolTimetableSvc != nil {
		schooltransport.NewHandler(schoolTimetableSvc).RegisterAdmin(server.AdminAPI())
	}
	admintransport.NewWebHandler().Register(server.AdminWeb())
}

func registerPull(server *httpserver.Server, cfg config.Config, db *gorm.DB, weatherSvc *weatherapp.Service, schoolTimetableSvc *schoolapp.Service) {
	if db == nil {
		return
	}

	// Notification
	notiSvc := notiapp.NewService(notiinfra.NewGormRepository(db))

	// Hot update
	hotSvc := hotapp.NewService(hotinfra.NewGormRepository(db))

	// Sync checker (adapter from syncinfra)
	syncRepo := syncinfra.NewGormRepository(db)
	syncChecker := syncCheckAdapter{repo: syncRepo}

	// Stats
	statsSvc := statsapp.NewService(statsinfra.NewGormRepository(db))

	// Pull orchestrator
	svc := pullapp.NewService(weatherSvc, notiSvc, hotSvc, syncChecker, statsSvc, schoolTimetableSvc)
	authMW := httpserver.AuthMiddleware(cfg.Auth.AccessTokenSecret)
	pulltransport.NewHandler(svc, authMW).Register(server.ClientAPI())
}

func registerSchoolTimetableAPI(server *httpserver.Server, schoolTimetableSvc *schoolapp.Service) {
	if schoolTimetableSvc == nil {
		return
	}
	schooltransport.NewHandler(schoolTimetableSvc).RegisterClient(server.ClientAPI())
}

func registerCourseReviewAPI(server *httpserver.Server, cfg config.Config, db *gorm.DB) *coursereviewapp.Service {
	if db == nil {
		return nil
	}
	repo := coursereviewinfra.NewGormRepository(db)
	svc := coursereviewapp.NewService(coursereviewapp.ServiceConfig{
		Repo:             repo,
		PointsPerReview:  cfg.CourseReview.PointsPerReview,
		AccessCostPerDay: cfg.CourseReview.AccessCostPerDay,
		MaxRedeemDays:    cfg.CourseReview.MaxRedeemDays,
	})
	coursereviewtransport.NewHandler(svc, cfg.Auth.AccessTokenSecret).Register(server.ClientAPI())
	return svc
}

// registerOpenClaw 注册线 B（OpenClaw 委托）模块：会话托管、channel 面与内部工具面。
func registerOpenClaw(server *httpserver.Server, cfg config.Config, log *slog.Logger, db *gorm.DB, weatherSvc *weatherapp.Service, schoolTimetableSvc *schoolapp.Service, courseReviewSvc *coursereviewapp.Service, infoSvc *infoapp.Service, studyMaterialsSvc *studymaterialsapp.Service) {
	if db == nil || cfg.OpenClaw.VaultKey == "" {
		log.Warn("OpenClaw 线 B 未启用：缺少数据库连接或 LUOTOPIA_OPENCLAW_VAULT_KEY")
		return
	}
	cipher, err := openclawinfra.NewCipher(cfg.OpenClaw.VaultKey)
	if err != nil {
		log.Error("OpenClaw vault 密钥无效", slog.String("error", err.Error()))
		return
	}
	repo := openclawinfra.NewRepository(db)
	vault := openclawapp.NewVaultService(repo, cipher, cfg.OpenClaw.SessionTTL, log)
	conv := openclawapp.NewConversationService(repo, openclawapp.NewDeltaHub())
	appToolHub := openclawapp.NewAppToolHub()
	appTools := openclawapp.NewAppToolService(repo, appToolHub, log)
	notiSvc := notiapp.NewService(notiinfra.NewGormRepository(db))
	tools := openclawapp.NewToolRegistry(openclawapp.ToolDeps{
		Weather:        weatherSvc,
		Notifications:  notiSvc,
		School:         schoolTimetableSvc,
		CourseReview:   courseReviewSvc,
		Info:           infoSvc,
		StudyMaterials: studyMaterialsSvc,
		AppTools:       appTools,
		WHU:            openclawwhu.NewClient(vault),
	}, repo, log, cfg.OpenClaw.AllowWrites)

	userGroup := server.ClientAPI().Group("/openclaw", httpserver.AuthMiddleware(cfg.Auth.AccessTokenSecret))
	openclawtransport.NewUserHandler(vault, conv).Register(userGroup)
	openclawtransport.NewAppToolHandler(appTools, vault, appToolHub).Register(userGroup)

	if cfg.OpenClaw.ChannelToken != "" {
		openclawtransport.NewChannelHandler(conv, repo, cfg.OpenClaw.ChannelToken).Register(server.ClientAPI().Group("/openclaw"))
	} else {
		log.Warn("OpenClaw channel 面未启用：缺少 LUOTOPIA_OPENCLAW_CHANNEL_TOKEN")
	}
	if cfg.OpenClaw.ServiceToken != "" {
		openclawtransport.NewInternalHandler(vault, tools, appTools, cfg.OpenClaw.ServiceToken).Register(server.InternalAPI())
	} else {
		log.Warn("OpenClaw 内部工具面未启用：缺少 LUOTOPIA_OPENCLAW_SERVICE_TOKEN")
	}
	log.Info("OpenClaw 线 B 已启用")
}

func registerNotificationAPI(server *httpserver.Server, cfg config.Config, db *gorm.DB) {
	if db == nil {
		return
	}
	svc := notiapp.NewService(notiinfra.NewGormRepository(db))
	notitransport.NewHandler(svc, cfg.Auth.AccessTokenSecret).Register(server.ClientAPI())
}

func registerHotUpdateAPI(server *httpserver.Server, cfg config.Config, db *gorm.DB) {
	if db == nil {
		return
	}
	svc := hotapp.NewService(hotinfra.NewGormRepository(db))
	hottransport.NewHandler(svc, "scripts").Register(server.ClientAPI())
}

func newWeatherService(cfg config.Config, rdb *redis.Client) *weatherapp.Service {
	if rdb == nil || cfg.Weather.APIKey == "" || cfg.Weather.APIHost == "" {
		return nil
	}
	apiClient := weatherinfra.NewQWeatherClient(cfg.Weather.APIKey, cfg.Weather.APIHost, cfg.Weather.Location)
	return weatherapp.NewService(weathercache.NewRedisStore(rdb), apiClient, cfg.Weather.CacheTTL)
}

func newSchoolTimetableService(cfg config.Config, db *gorm.DB, log *slog.Logger) *schoolapp.Service {
	if db == nil {
		return nil
	}
	repo := schoolinfra.NewGormRepository(db)
	store, err := newObjectStore(cfg.Storage)
	if err != nil {
		log.Error("全校课表 bundle 存储配置无效", slog.String("error", err.Error()))
		os.Exit(1)
	}
	if store == nil {
		log.Warn("全校课表 CDN bundle 未启用：大批量同步将无法下发完整数据包")
		return schoolapp.NewService(repo)
	}
	return schoolapp.NewServiceWithBundleStore(repo, store)
}

func newObjectStore(cfg config.StorageConfig) (*storage.S3Store, error) {
	if cfg.Endpoint == "" && cfg.Bucket == "" && cfg.AccessKey == "" && cfg.SecretKey == "" && cfg.PublicBaseURL == "" {
		return nil, nil
	}
	if cfg.Endpoint == "" || cfg.Bucket == "" || cfg.AccessKey == "" || cfg.SecretKey == "" || cfg.PublicBaseURL == "" {
		return nil, errors.New("对象存储需要同时配置 endpoint、bucket、access key、secret key 和 public base url")
	}
	return storage.NewS3Store(storage.S3Config{
		Endpoint: cfg.Endpoint, Bucket: cfg.Bucket, Region: cfg.Region,
		AccessKey: cfg.AccessKey, SecretKey: cfg.SecretKey, PublicBaseURL: cfg.PublicBaseURL,
		UseSSL: cfg.UseSSL, ForcePathStyle: cfg.ForcePathStyle,
	})
}

func registerWeatherRefresh(ctx context.Context, cfg config.Config, weatherSvc *weatherapp.Service, log *slog.Logger) {
	if weatherSvc == nil {
		log.Warn("天气功能未启用：缺少 Redis、API Key 或 API Host")
		return
	}

	// Initial fetch
	go func() {
		if err := weatherSvc.FetchAndCache(ctx); err != nil {
			log.Warn("天气首次刷新失败", slog.String("error", err.Error()))
		}
	}()

	// Periodic refresh
	sched := scheduler.NewTickerScheduler()
	sched.RegisterWithInterval(weatherinfra.NewRefreshJob(weatherSvc), cfg.Weather.CacheTTL)
	go func() {
		if err := sched.Start(ctx); err != nil {
			log.Error("天气调度器异常", slog.String("error", err.Error()))
		}
	}()
	log.Info("天气定时刷新已启动", slog.Duration("interval", cfg.Weather.CacheTTL))
}

func registerInfo(ctx context.Context, server *httpserver.Server, cfg config.Config, log *slog.Logger, db *gorm.DB) *infoapp.Service {
	if db == nil {
		log.Warn("信息源模块未启用：缺少数据库连接")
		return nil
	}
	repo := infoinfra.NewGormRepository(db)

	var archive infoapp.ArchiveReader
	if cfg.Info.ArchiveDSN != "" {
		store, err := infoinfra.NewArchiveStore(ctx, cfg.Info.ArchiveDSN)
		if err != nil {
			log.Warn("信息源归档库不可用", slog.String("error", err.Error()))
		} else {
			archive = store
		}
	}

	var community infoapp.CommunityClient
	if cfg.Info.CommunityRepoOwner != "" && cfg.Info.CommunityRepoName != "" {
		community = infoinfra.NewGitHubCommunityClient(
			cfg.Info.CommunityRepoOwner,
			cfg.Info.CommunityRepoName,
			cfg.Info.CommunityBranch,
			cfg.Info.CommunityPath,
			cfg.Info.CommunityToken,
		)
	}

	service := infoapp.NewService(infoapp.ServiceConfig{
		Repository:      repo,
		Community:       community,
		Archive:         archive,
		RSSFetcher:      infoinfra.NewRSSFetcher(),
		WHUFetcher:      infoinfra.NewWHUNewsFetcher(cfg.Info.WHUSeedPages),
		Logger:          log,
		FetchWorkers:    cfg.Info.FetchWorkers,
		FetchBatchSize:  cfg.Info.FetchBatchSize,
		InitialSeedDays: cfg.Info.InitialSeedDays,
	})
	infotransport.NewHandler(service).Register(server.ClientAPI())

	sched := scheduler.NewTickerScheduler()
	if community != nil {
		_ = sched.RegisterWithInterval(infoinfra.NewCommunitySyncJob(service), cfg.Info.CommunitySyncInterval)
		go func() {
			if _, err := service.SyncCommunitySources(ctx); err != nil {
				log.Warn("社区信息源首次同步失败", slog.String("error", err.Error()))
			}
		}()
	}
	_ = sched.RegisterWithInterval(infoinfra.NewFetchJob(service), time.Minute)
	go func() {
		if err := sched.Start(ctx); err != nil {
			log.Error("信息源调度器异常", slog.String("error", err.Error()))
		}
	}()

	go func() {
		timer := time.NewTimer(15 * time.Second)
		defer timer.Stop()
		select {
		case <-ctx.Done():
			return
		case <-timer.C:
		}
		if _, err := service.FetchDueSources(ctx); err != nil {
			log.Warn("信息源首次抓取失败", slog.String("error", err.Error()))
		}
	}()

	log.Info("信息源模块已启动",
		slog.Bool("community", community != nil),
		slog.Bool("archive", archive != nil),
		slog.Duration("community_sync_interval", cfg.Info.CommunitySyncInterval),
	)
	return service
}

func registerStudyMaterials(ctx context.Context, server *httpserver.Server, cfg config.Config, log *slog.Logger, db *gorm.DB) *studymaterialsapp.Service {
	settings := cfg.StudyMaterials
	if db == nil || !settings.Enabled {
		log.Warn("学习资料模块未启用")
		return nil
	}
	store, err := newObjectStore(cfg.Storage)
	if err != nil {
		log.Error("学习资料对象存储配置无效", slog.String("error", err.Error()))
		return nil
	}
	if store == nil {
		log.Warn("学习资料模块未启用：缺少对象存储配置")
		return nil
	}
	repo := studymaterialsinfra.NewGormRepository(db)
	source := studymaterialsinfra.NewGitHubReleaseSource(
		settings.RepoOwner, settings.RepoName, settings.ReleaseTag, settings.Token)
	service := studymaterialsapp.NewService(repo, store, source, log)
	studymaterialstransport.NewHandler(service).Register(server.ClientAPI())

	sched := scheduler.NewTickerScheduler()
	_ = sched.RegisterWithInterval(studymaterialsinfra.NewSyncJob(service), settings.SyncInterval)
	go func() {
		if err := sched.Start(ctx); err != nil {
			log.Error("学习资料调度器异常", slog.String("error", err.Error()))
		}
	}()
	go func() {
		timer := time.NewTimer(30 * time.Second)
		defer timer.Stop()
		select {
		case <-ctx.Done():
			return
		case <-timer.C:
		}
		report, err := service.Sync(ctx, false)
		if err != nil {
			log.Warn("学习资料首次同步失败", slog.String("error", err.Error()))
			return
		}
		log.Info("学习资料首次同步完成",
			slog.Int("total", report.Total),
			slog.Int("synced", report.Synced),
			slog.Int("skipped", report.Skipped),
			slog.Int("deleted", report.Deleted),
			slog.Duration("elapsed", report.Elapsed),
		)
	}()

	log.Info("学习资料模块已启动",
		slog.String("repo", settings.RepoOwner+"/"+settings.RepoName),
		slog.String("release", settings.ReleaseTag),
		slog.Duration("sync_interval", settings.SyncInterval),
	)
	return service
}

// syncCheckAdapter adapts syncinfra.GormRepository to pullapp.SyncChecker
type syncCheckAdapter struct {
	repo *syncinfra.GormRepository
}

func (a syncCheckAdapter) IsSyncEnabledForUser(ctx context.Context, userID string) (bool, error) {
	return a.repo.IsSyncAllowed(ctx, userID)
}

func (a syncCheckAdapter) LatestSyncCursor(ctx context.Context, userID string) (int64, error) {
	return a.repo.LatestChangeID(ctx, userID)
}
