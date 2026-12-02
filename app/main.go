package main

import (
	"context"
	"crypto/tls"
	"embed"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	"github.com/awslabs/aurora-dsql-connectors/go/pgx/dsql"
	"github.com/awslabs/aurora-dsql-connectors/go/pgx/occretry"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

const version = "1.1.0"

//go:embed web/index.html web/architecture.svg
var webFS embed.FS

type config struct {
	region       string
	dsqlEndpoint string
	databaseURL  string
	redisAddr    string
	redisURL     string
	redisTLS     bool
	port         string
	sessionTTL   time.Duration
	logLevel     slog.Level
}

func (c config) storageLabel() string {
	if c.databaseURL != "" {
		return "postgres"
	}
	return "aurora-dsql"
}

func (c config) cacheLabel() string {
	if c.redisURL != "" {
		return "redis"
	}
	return "elasticache-serverless"
}

func loadConfig() (config, error) {
	cfg := config{
		region:       env("APP_REGION", env("AWS_REGION", env("AWS_DEFAULT_REGION", "local"))),
		dsqlEndpoint: env("DSQL_ENDPOINT", ""),
		databaseURL:  env("DATABASE_URL", ""),
		redisAddr:    env("REDIS_ADDR", ""),
		redisURL:     env("REDIS_URL", ""),
		redisTLS:     envBool("REDIS_TLS", true),
		port:         env("PORT", "8080"),
		sessionTTL:   envDuration("SESSION_TTL", 30*time.Minute),
		logLevel:     parseLevel(env("LOG_LEVEL", "info")),
	}

	if cfg.dsqlEndpoint == "" && cfg.databaseURL == "" {
		return cfg, errors.New("DSQL_ENDPOINT ou DATABASE_URL est requis")
	}
	if cfg.redisAddr == "" && cfg.redisURL == "" {
		return cfg, errors.New("REDIS_ADDR ou REDIS_URL est requis")
	}
	return cfg, nil
}

func main() {
	cfg, err := loadConfig()
	if err != nil {
		slog.Error("configuration invalide", "error", err)
		os.Exit(1)
	}

	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: cfg.logLevel}))
	slog.SetDefault(logger)

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	pool, err := openPool(ctx, cfg)
	if err != nil {
		logger.Error("creation du pool de base de donnees impossible", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	if err := waitForDatabase(ctx, pool, logger); err != nil {
		logger.Error("base de donnees indisponible", "error", err)
		os.Exit(1)
	}

	rdb, err := openRedis(cfg)
	if err != nil {
		logger.Error("configuration Redis invalide", "error", err)
		os.Exit(1)
	}
	defer rdb.Close()

	store := &Store{
		db:         occretry.New(pool, occretry.DefaultConfig()),
		cache:      rdb,
		region:     cfg.region,
		storage:    cfg.storageLabel(),
		cacheLabel: cfg.cacheLabel(),
		sessionTTL: cfg.sessionTTL,
		logger:     logger,
	}

	// Le schema est idempotent : chaque region peut le creer au demarrage.
	if err := store.EnsureSchema(ctx); err != nil {
		logger.Error("initialisation du schema impossible", "error", err)
		os.Exit(1)
	}

	api := &API{store: store, logger: logger, region: cfg.region}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", api.index)
	mux.HandleFunc("GET /architecture.svg", api.architecture)
	mux.HandleFunc("GET /api/v1", api.endpoints)
	mux.HandleFunc("GET /healthz", api.health)
	mux.HandleFunc("GET /readyz", api.ready)
	mux.HandleFunc("GET /api/v1/info", api.info)
	mux.HandleFunc("POST /api/v1/accounts", api.createAccount)
	mux.HandleFunc("GET /api/v1/accounts/{id}", api.getAccount)
	mux.HandleFunc("POST /api/v1/transfers", api.createTransfer)
	mux.HandleFunc("GET /api/v1/transfers/{id}", api.getTransfer)
	mux.HandleFunc("POST /api/v1/sessions", api.createSession)
	mux.HandleFunc("GET /api/v1/sessions/{id}", api.getSession)

	srv := &http.Server{
		Addr:              ":" + cfg.port,
		Handler:           requestLogger(logger, cfg.region, withRecovery(mux)),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	go func() {
		logger.Info("api demarree",
			"port", cfg.port,
			"region", cfg.region,
			"storage", cfg.storageLabel(),
			"cache", cfg.cacheLabel(),
			"version", version,
		)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("serveur HTTP arrete", "error", err)
			stop()
		}
	}()

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		logger.Error("arret gracieux incomplet", "error", err)
	}
	logger.Info("api arretee")
}

func openPool(ctx context.Context, cfg config) (*pgxpool.Pool, error) {
	if cfg.databaseURL != "" {
		return pgxpool.New(ctx, cfg.databaseURL)
	}
	return dsql.NewPool(ctx, dsql.Config{
		Host:     cfg.dsqlEndpoint,
		Region:   cfg.region,
		User:     "admin",
		Database: "postgres",
	})
}

func openRedis(cfg config) (*redis.Client, error) {
	if cfg.redisURL != "" {
		opts, err := redis.ParseURL(cfg.redisURL)
		if err != nil {
			return nil, err
		}
		return redis.NewClient(opts), nil
	}

	opts := &redis.Options{Addr: cfg.redisAddr}
	if cfg.redisTLS {
		opts.TLSConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	return redis.NewClient(opts), nil
}

func waitForDatabase(ctx context.Context, pool *pgxpool.Pool, logger *slog.Logger) error {
	var lastErr error
	for attempt := 1; attempt <= 30; attempt++ {
		pingCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
		lastErr = pool.Ping(pingCtx)
		cancel()
		if lastErr == nil {
			return nil
		}
		if attempt == 1 {
			logger.Warn("base de donnees pas encore prete, nouvelle tentative", "error", lastErr)
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(time.Duration(min(attempt, 5)) * time.Second):
		}
	}
	return lastErr
}

func env(key, fallback string) string {
	if v, ok := os.LookupEnv(key); ok && v != "" {
		return v
	}
	return fallback
}

func envBool(key string, fallback bool) bool {
	v, ok := os.LookupEnv(key)
	if !ok || v == "" {
		return fallback
	}
	b, err := strconv.ParseBool(v)
	if err != nil {
		return fallback
	}
	return b
}

func envDuration(key string, fallback time.Duration) time.Duration {
	v, ok := os.LookupEnv(key)
	if !ok || v == "" {
		return fallback
	}
	d, err := time.ParseDuration(v)
	if err != nil {
		return fallback
	}
	return d
}

func parseLevel(v string) slog.Level {
	switch v {
	case "debug":
		return slog.LevelDebug
	case "warn":
		return slog.LevelWarn
	case "error":
		return slog.LevelError
	default:
		return slog.LevelInfo
	}
}
