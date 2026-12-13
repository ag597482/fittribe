package main

import (
	"inhealth/config"
	"inhealth/internal/app"
	"log/slog"
	"os"
)

func main() {
	cfg, err := config.Load(os.Getenv)
	if err != nil {
		slog.Error("configuration failed", "reason", err)
		os.Exit(1)
	}
	logger, err := app.NewLogger(os.Stdout, cfg.App.LogLevel)
	if err != nil {
		slog.Error("logger configuration failed")
		os.Exit(1)
	}
	if err = app.Run(cfg, logger); err != nil {
		logger.Error("API stopped", "reason", err)
		os.Exit(1)
	}
}
