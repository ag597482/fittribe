package httpserver

import (
	"bytes"
	"context"
	"encoding/json"
	"inhealth/config"
	"inhealth/internal/platform"
	"inhealth/internal/storage/postgres"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"testing"
	"time"
)

func testServer(t *testing.T) *Server {
	t.Helper()
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL required")
	}
	ctx := context.Background()
	base, e := postgres.Open(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	schema := "api_" + platform.NewID()[:8]
	_, e = base.Exec(ctx, "CREATE SCHEMA "+schema)
	if e != nil {
		t.Fatal(e)
	}
	u, _ := url.Parse(dsn)
	q := u.Query()
	q.Set("search_path", schema)
	u.RawQuery = q.Encode()
	p, e := postgres.Open(ctx, u.String())
	if e != nil {
		t.Fatal(e)
	}
	if e = postgres.Migrate(ctx, p); e != nil {
		t.Fatal(e)
	}
	hash, e := platform.HashPassword("admin-password-123")
	if e != nil {
		t.Fatal(e)
	}
	cfg := &config.AppConfig{}
	cfg.Admin.ID = "owner"
	cfg.Admin.PasswordHash = hash
	cfg.Admin.CredentialVersion = 1
	cfg.Auth.UserSigningKey = "user-signing-key-01234567890123456789"
	cfg.Auth.AdminSigningKey = "admin-signing-key-01234567890123456789"
	cfg.Media.Directory = t.TempDir()
	cfg.Media.SigningKey = "media-signing-key-01234567890123456789"
	cfg.Media.PublicBaseURL = "http://localhost:18081"
	cfg.HTTP.AllowedOrigins = []string{"https://app.example.test"}
	cfg.HTTP.AdminOrigins = []string{"https://admin.example.test"}
	s := New(Config{Pool: p, Settings: cfg})
	s.Now = func() time.Time { return time.Date(2026, 11, 6, 19, 30, 0, 0, platform.IST) }
	t.Cleanup(func() { s.Close(); p.Close(); base.Exec(ctx, "DROP SCHEMA "+schema+" CASCADE"); base.Close() })
	return s
}
func call(t *testing.T, s *Server, method, path, token string, body any) (int, map[string]any) {
	t.Helper()
	var b bytes.Buffer
	if body != nil {
		if e := json.NewEncoder(&b).Encode(body); e != nil {
			t.Fatal(e)
		}
	}
	req := httptest.NewRequest(method, path, &b)
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, req)
	out := map[string]any{}
	if w.Body.Len() > 0 {
		if e := json.Unmarshal(w.Body.Bytes(), &out); e != nil {
			t.Fatalf("invalid response %d %s", w.Code, w.Body.String())
		}
	}
	return w.Code, out
}
func signup(t *testing.T, s *Server, phone string) (string, string) {
	t.Helper()
	code, out := call(t, s, "POST", "/api/v1/auth/signup", "", map[string]any{"phone": phone, "password": "user-password-123", "display_name": "Test User"})
	if code != 201 {
		t.Fatalf("signup %d %v", code, out)
	}
	return out["token"].(string), out["user"].(map[string]any)["id"].(string)
}
func adminToken(t *testing.T, s *Server) string {
	t.Helper()
	code, out := call(t, s, "POST", "/api/v1/admin/auth/login", "", map[string]any{"admin_id": "owner", "password": "admin-password-123"})
	if code != 200 {
		t.Fatalf("admin login %d %v", code, out)
	}
	return out["token"].(string)
}
func TestPersistentAuthenticationAndReset(t *testing.T) {
	s := testServer(t)
	token, id := signup(t, s, "9876543210")
	if code, _ := call(t, s, "GET", "/api/v1/me", token, nil); code != 200 {
		t.Fatal(code)
	}
	s.Now = func() time.Time { return time.Date(2035, 1, 1, 0, 0, 0, 0, platform.IST) }
	if code, _ := call(t, s, "GET", "/api/v1/me", token, nil); code != 200 {
		t.Fatal("token expired", code)
	}
	if code, _ := call(t, s, "GET", "/api/v1/admin/users?phone=9876543210", token, nil); code != 403 {
		t.Fatal("user can access admin", code)
	}
	admin := adminToken(t, s)
	req := map[string]any{"admin_password": "admin-password-123", "temporary_password": "temporary-password-123", "expected_credential_version": 1, "reason": "support", "request_id": platform.NewID()}
	if code, out := call(t, s, "POST", "/api/v1/admin/users/"+id+"/password-reset", admin, req); code != 200 {
		t.Fatalf("reset %d %v", code, out)
	}
	if code, _ := call(t, s, "GET", "/api/v1/me", token, nil); code != 401 {
		t.Fatal("reset failed to revoke", code)
	}
	if code, _ := call(t, s, "POST", "/api/v1/admin/users/"+id+"/password-reset", admin, req); code != 200 {
		t.Fatal("reset retry", code)
	}
	code, out := call(t, s, "POST", "/api/v1/auth/login", "", map[string]any{"phone": "+919876543210", "password": "temporary-password-123"})
	if code != 200 {
		t.Fatal(out)
	}
	restricted := out["token"].(string)
	if code, _ = call(t, s, "GET", "/api/v1/me", restricted, nil); code != 403 {
		t.Fatal("restricted token escaped", code)
	}
	if code, out = call(t, s, "POST", "/api/v1/auth/change-password", restricted, map[string]any{"current_password": "temporary-password-123", "new_password": "replacement-password-123"}); code != 200 {
		t.Fatal(out)
	}
	newToken := out["token"].(string)
	if code, _ = call(t, s, "GET", "/api/v1/me", restricted, nil); code != 401 {
		t.Fatal("old restricted token", code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/auth/logout-all", newToken, map[string]any{}); code != 200 {
		t.Fatal(code)
	}
	if code, _ = call(t, s, "GET", "/api/v1/me", newToken, nil); code != 401 {
		t.Fatal("logout all", code)
	}
}
func TestPhoneAndCookieIsolation(t *testing.T) {
	s := testServer(t)
	token, _ := signup(t, s, "9876543210")
	for _, phone := range []string{"+14155552671", "123", "+91 1234567890"} {
		if code, _ := call(t, s, "POST", "/api/v1/auth/signup", "", map[string]any{"phone": phone, "password": "user-password-123", "display_name": "Test"}); code != 422 {
			t.Fatal("bad phone", phone, code)
		}
	}
	if code, _ := call(t, s, "POST", "/api/v1/auth/signup", "", map[string]any{"phone": "+91 98765 43210", "password": "user-password-123", "display_name": "Test"}); code != 409 {
		t.Fatal("duplicate phone", code)
	}
	r := httptest.NewRequest(http.MethodPost, "/api/v1/auth/logout-all", bytes.NewBufferString("{}"))
	r.Header.Set("Content-Type", "application/json")
	r.AddCookie(&http.Cookie{Name: "in_health_user", Value: token})
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, r)
	if w.Code != 403 {
		t.Fatal("cookie write without origin", w.Code)
	}
}

func TestBrowserPrincipalOriginIsolation(t *testing.T) {
	s := testServer(t)
	admin := adminToken(t, s)
	r := httptest.NewRequest("GET", "/api/v1/admin/users?phone=9876543210", nil)
	r.Header.Set("Origin", "https://app.example.test")
	r.AddCookie(&http.Cookie{Name: "in_health_admin", Value: admin})
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, r)
	if w.Code != 403 {
		t.Fatalf("user origin can exercise admin cookie: %d", w.Code)
	}
}
func TestRevokeRequiresVersion(t *testing.T) {
	s := testServer(t)
	_, uid := signup(t, s, "9876543210")
	a := adminToken(t, s)
	code, _ := call(t, s, "POST", "/api/v1/admin/users/"+uid+"/revoke-access", a, map[string]any{"reason": "support"})
	if code != 422 {
		t.Fatalf("missing version accepted: %d", code)
	}
}
