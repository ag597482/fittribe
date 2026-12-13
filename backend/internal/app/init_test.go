package app

import (
	"context"
	"io"
	"log/slog"
	"net"
	"net/http"
	"testing"
	"time"
)

func TestStartStopsAndClosesResources(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	closed := 0
	a := &App{logger: slog.New(slog.NewTextHandler(io.Discard, nil)), httpServer: &http.Server{Addr: "127.0.0.1:0", Handler: http.HandlerFunc(func(http.ResponseWriter, *http.Request) {})}, cleanup: []func(){func() { closed++ }}}
	done := make(chan error, 1)
	go func() { done <- a.Start(ctx) }()
	cancel()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(time.Second):
		t.Fatal("shutdown did not finish")
	}
	a.Close()
	if closed != 1 {
		t.Fatalf("cleanup called %d times", closed)
	}
}
func TestStartReportsOccupiedPortAndClosesResources(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	closed := false
	a := &App{logger: slog.New(slog.NewTextHandler(io.Discard, nil)), httpServer: &http.Server{Addr: listener.Addr().String()}, cleanup: []func(){func() { closed = true }}}
	if err = a.Start(context.Background()); err == nil {
		t.Fatal("expected listener failure")
	}
	if !closed {
		t.Fatal("resources not closed")
	}
}
func TestLoggerLevel(t *testing.T) {
	if _, err := NewLogger(io.Discard, "invalid"); err == nil {
		t.Fatal("invalid level accepted")
	}
	logger, err := NewLogger(io.Discard, "warn")
	if err != nil {
		t.Fatal(err)
	}
	if logger.Enabled(context.Background(), slog.LevelInfo) {
		t.Fatal("logger ignored configured level")
	}
}
