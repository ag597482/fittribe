// Package app owns startup, migration and shutdown for the separate API and worker processes.
package app

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"inhealth/config"
	"inhealth/internal/httpserver"
	"inhealth/internal/storage/postgres"
)

type App struct {
	httpServer *http.Server
	logger     *slog.Logger
	cleanup    []func()
	closeOnce  sync.Once
}

func NewLogger(output io.Writer, configuredLevel string) (*slog.Logger, error) {
	var level slog.Level
	if err := level.UnmarshalText([]byte(configuredLevel)); err != nil {
		return nil, errors.New("invalid application log level")
	}
	return slog.New(slog.NewJSONHandler(output, &slog.HandlerOptions{Level: level})), nil
}
func Run(cfg *config.AppConfig, logger *slog.Logger) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	application, err := NewApp(ctx, cfg, logger)
	if err != nil {
		return err
	}
	return application.Start(ctx)
}
func openDatabase(ctx context.Context, cfg *config.AppConfig) (*pgxpool.Pool, error) {
	startup, cancel := context.WithTimeout(ctx, 60*time.Second)
	defer cancel()
	pool, err := postgres.Open(startup, cfg.Postgres.URL)
	if err != nil {
		return nil, errors.New("database connection failed; check DATABASE_URL and network access")
	}
	if err = postgres.Migrate(startup, pool); err != nil {
		pool.Close()
		return nil, errors.New("database migration failed; check migration history and database permissions")
	}
	return pool, nil
}
func NewApp(ctx context.Context, cfg *config.AppConfig, logger *slog.Logger) (*App, error) {
	pool, err := openDatabase(ctx, cfg)
	if err != nil {
		return nil, err
	}
	if logger == nil {
		logger = slog.Default()
	}
	server := httpserver.New(httpserver.Config{Pool: pool, Settings: cfg, Logger: logger})
	application := &App{logger: logger, cleanup: []func(){pool.Close, server.Close}}
	application.httpServer = &http.Server{Addr: cfg.App.ListenAddr, Handler: server.Handler, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 30 * time.Second, WriteTimeout: 30 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 * 1024}
	return application, nil
}
func (a *App) Close() {
	a.closeOnce.Do(func() {
		for i := len(a.cleanup) - 1; i >= 0; i-- {
			a.cleanup[i]()
		}
	})
}
func (a *App) Start(ctx context.Context) error {
	defer a.Close()
	failure := make(chan error, 1)
	go func() { failure <- a.httpServer.ListenAndServe() }()
	a.logger.Info("FitTribe API started", "listen", a.httpServer.Addr)
	select {
	case err := <-failure:
		if !errors.Is(err, http.ErrServerClosed) {
			return errors.New("HTTP listener stopped unexpectedly")
		}
		return nil
	case <-ctx.Done():
		shutdown, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		if err := a.httpServer.Shutdown(shutdown); err != nil {
			_ = a.httpServer.Close()
			return errors.New("HTTP shutdown deadline exceeded")
		}
		// Wait for the listener goroutine before releasing its dependencies.
		<-failure
		return nil
	}
}

// RunWorker runs only the durable generation worker. The API never spawns it.
func RunWorker(cfg *config.AppConfig, logger *slog.Logger) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	pool, err := openDatabase(ctx, cfg)
	if err != nil {
		return err
	}
	defer pool.Close()
	if logger == nil {
		logger = slog.Default()
	}
	logger.Info("FitTribe worker started", "image_provider_enabled", cfg.Image.Enabled)
	err = httpserver.RunWorker(ctx, pool, cfg, logger)
	if errors.Is(err, context.Canceled) && ctx.Err() != nil {
		return nil
	}
	return err
}
