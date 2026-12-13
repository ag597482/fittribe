package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
	"inhealth/config"
	"inhealth/internal/platform"
	"log/slog"
	"net/http"
	"strings"
	"sync"
	"time"
)

type Config struct {
	Pool     *pgxpool.Pool
	Settings *config.AppConfig
	Logger   *slog.Logger
}
type Server struct {
	Pool    *pgxpool.Pool
	Config  *config.AppConfig
	Now     func() time.Time
	Handler http.Handler
	logger  *slog.Logger
	mu      sync.Mutex
	limits  map[string]rateEntry
}
type rateEntry struct {
	count int
	until time.Time
}

var modules []func(*Server, *gin.RouterGroup, *gin.RouterGroup)
var publicModules []func(*Server, *gin.RouterGroup)

func New(cfg Config) *Server {
	gin.SetMode(gin.ReleaseMode)
	if cfg.Logger == nil {
		cfg.Logger = slog.Default()
	}
	s := &Server{Pool: cfg.Pool, Config: cfg.Settings, Now: time.Now, logger: cfg.Logger, limits: map[string]rateEntry{}}
	r := gin.New()
	if e := r.SetTrustedProxies(cfg.Settings.HTTP.TrustedProxies); e != nil {
		panic("invalid proxy configuration")
	}
	r.Use(s.middleware(), gin.CustomRecoveryWithWriter(nil, func(c *gin.Context, _ any) {
		s.logger.Error("request panic", "request_id", c.GetString("request_id"))
		fail(c, problem(500, "INTERNAL_ERROR", "Request could not be completed"))
	}))
	r.NoRoute(func(c *gin.Context) { fail(c, notFound) })
	v := r.Group("/api/v1")
	for _, register := range publicModules {
		register(s, v)
	}
	v.GET("/health/live", func(c *gin.Context) {
		reply(c, 200, map[string]any{"status": "ok", "timezone": "Asia/Kolkata", "time": s.Now()})
	})
	v.GET("/health/ready", func(c *gin.Context) {
		if e := s.Pool.Ping(c.Request.Context()); e != nil {
			fail(c, e)
			return
		}
		reply(c, 200, map[string]any{"status": "ready"})
	})
	v.POST("/auth/signup", s.signup)
	v.POST("/auth/login", s.login)
	v.POST("/admin/auth/login", s.adminLogin)
	a := v.Group("", s.authenticate("user", true))
	a.GET("/auth/status", s.me)
	a.POST("/auth/change-password", s.changePassword)
	a.POST("/auth/logout", s.logout)
	a.POST("/auth/logout-all", s.logoutAll)
	a.DELETE("/auth/account", s.deleteAccount)
	u := v.Group("", s.authenticate("user", false))
	u.GET("/me", s.me)
	u.PATCH("/me", s.updateMe)
	admin := v.Group("/admin", s.authenticate("admin", false))
	admin.GET("/me", func(c *gin.Context) { reply(c, 200, map[string]any{"id": principal(c).ID, "role": "admin"}) })
	admin.POST("/auth/logout", s.logout)
	admin.GET("/users", s.users)
	admin.POST("/users/:id/password-reset", s.resetPassword)
	admin.POST("/users/:id/revoke-access", s.revokeUser)
	admin.POST("/users/:id/suspend", s.revokeUser)
	for _, register := range modules {
		register(s, u, admin)
	}
	s.Handler = r
	return s
}
func (s *Server) Close() {}
func (s *Server) middleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		c.Set("request_id", platform.NewID())
		c.Header("X-Request-ID", c.GetString("request_id"))
		c.Header("Cache-Control", "no-store")
		c.Header("X-Content-Type-Options", "nosniff")
		c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, 6*1024*1024)
		ctx, cancel := context.WithTimeout(c.Request.Context(), 30*time.Second)
		defer cancel()
		c.Request = c.Request.WithContext(ctx)
		origin := c.GetHeader("Origin")
		if origin != "" {
			allowed := false
			origins := s.Config.HTTP.AllowedOrigins
			if strings.HasPrefix(c.Request.URL.Path, "/api/v1/admin/") {
				origins = s.Config.HTTP.AdminOrigins
			} else if strings.HasPrefix(c.Request.URL.Path, "/api/v1/media/") || strings.HasPrefix(c.Request.URL.Path, "/api/v1/health/") {
				origins = append(append([]string{}, origins...), s.Config.HTTP.AdminOrigins...)
			}
			for _, o := range origins {
				if o == origin {
					allowed = true
				}
			}
			if !allowed {
				fail(c, problem(403, "ORIGIN_REJECTED", "Origin is not allowed"))
				return
			}
			c.Header("Vary", "Origin")
			c.Header("Access-Control-Allow-Origin", origin)
			c.Header("Access-Control-Allow-Credentials", "true")
			c.Header("Access-Control-Allow-Headers", "Authorization,Content-Type,X-Request-ID,X-Auth-Mode")
			c.Header("Access-Control-Allow-Methods", "GET,POST,PUT,PATCH,DELETE,OPTIONS")
		}
		if c.Request.Method == "OPTIONS" {
			c.AbortWithStatus(204)
			return
		}
		if strings.Contains(c.Request.URL.Path, "/auth/") || strings.HasSuffix(c.Request.URL.Path, "/password-reset") {
			key := c.ClientIP()
			s.mu.Lock()
			now := time.Now()
			for k, e := range s.limits {
				if e.until.Before(now) {
					delete(s.limits, k)
				}
			}
			entry := s.limits[key]
			if entry.until.IsZero() {
				entry.until = now.Add(time.Minute)
			}
			entry.count++
			s.limits[key] = entry
			blocked := entry.count > 40 || len(s.limits) > 10000
			s.mu.Unlock()
			if blocked {
				c.Header("Retry-After", "60")
				fail(c, problem(429, "RATE_LIMITED", "Try again later"))
				return
			}
		}
		c.Next()
	}
}
