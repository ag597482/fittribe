package httpserver

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func browserCall(t *testing.T, s *Server, method, path, origin, mode, token string, body any) (*httptest.ResponseRecorder, map[string]any) {
	t.Helper()
	b, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest(method, path, bytes.NewReader(b))
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set("Origin", origin)
	if mode != "" {
		r.Header.Set("X-Auth-Mode", mode)
	}
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, r)
	out := map[string]any{}
	if w.Body.Len() > 0 {
		if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
	}
	return w, out
}
func TestBrowserBearerLifecycle(t *testing.T) {
	s := testServer(t)
	origin := "https://app.example.test"
	w, out := browserCall(t, s, "POST", "/api/v1/auth/signup", origin, "bearer", "", map[string]any{"phone": "9876543210", "password": "user-password-123", "display_name": "Web user"})
	token, _ := out["token"].(string)
	if w.Code != 201 || token == "" || len(w.Result().Cookies()) != 0 {
		t.Fatalf("bearer signup must return a token without cookies; status=%d token=%t cookies=%d", w.Code, token != "", len(w.Result().Cookies()))
	}
	w, _ = browserCall(t, s, "GET", "/api/v1/auth/status", origin, "bearer", token, nil)
	if w.Code != 200 || len(w.Result().Cookies()) != 0 {
		t.Fatal("bearer identity", w.Code)
	}
	w, out = browserCall(t, s, "POST", "/api/v1/auth/change-password", origin, "bearer", token, map[string]any{"current_password": "user-password-123", "new_password": "replacement-password-123"})
	replacement, _ := out["token"].(string)
	if w.Code != 200 || replacement == "" || replacement == token || len(w.Result().Cookies()) != 0 {
		t.Fatal("password change must replace bearer token without cookies", w.Code)
	}
	w, _ = browserCall(t, s, "GET", "/api/v1/auth/status", origin, "bearer", token, nil)
	if w.Code != 401 {
		t.Fatal("old token was not revoked", w.Code)
	}
	w, _ = browserCall(t, s, "GET", "/api/v1/auth/status", origin, "bearer", replacement, nil)
	if w.Code != 200 {
		t.Fatal("new token failed", w.Code)
	}
}
func TestBrowserBearerAdminAndCookieCompatibility(t *testing.T) {
	s := testServer(t)
	body := map[string]any{"admin_id": "owner", "password": "admin-password-123"}
	w, out := browserCall(t, s, "POST", "/api/v1/admin/auth/login", "https://admin.example.test", "bearer", "", body)
	token, _ := out["token"].(string)
	if w.Code != 200 || token == "" || len(w.Result().Cookies()) != 0 {
		t.Fatal("admin bearer response", w.Code)
	}
	w, _ = browserCall(t, s, "GET", "/api/v1/admin/me", "https://app.example.test", "bearer", token, nil)
	if w.Code != 403 {
		t.Fatal("user origin reached admin", w.Code)
	}
	w, _ = browserCall(t, s, "POST", "/api/v1/admin/auth/login", "https://evil.example", "bearer", "", body)
	if w.Code != 403 {
		t.Fatal("foreign origin accepted", w.Code)
	}
	w, out = browserCall(t, s, "POST", "/api/v1/admin/auth/login", "https://admin.example.test", "", "", body)
	if w.Code != 200 || out["token"] != nil || len(w.Result().Cookies()) != 1 {
		t.Fatal("legacy cookie login changed", w.Code)
	}
	r := httptest.NewRequest("GET", "/api/v1/admin/me", nil)
	r.Header.Set("Origin", "https://admin.example.test")
	r.Header.Set("X-Auth-Mode", "bearer")
	r.AddCookie(&http.Cookie{Name: "in_health_admin", Value: token})
	w = httptest.NewRecorder()
	s.Handler.ServeHTTP(w, r)
	if w.Code != 401 {
		t.Fatal("bearer mode must not fall back to cookies", w.Code)
	}
}
func TestBrowserBearerPreflight(t *testing.T) {
	s := testServer(t)
	r := httptest.NewRequest("OPTIONS", "/api/v1/auth/login", nil)
	r.Header.Set("Origin", "https://app.example.test")
	r.Header.Set("Access-Control-Request-Method", "POST")
	r.Header.Set("Access-Control-Request-Headers", "content-type,x-auth-mode,authorization")
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, r)
	if w.Code != 204 || !strings.Contains(strings.ToLower(w.Header().Get("Access-Control-Allow-Headers")), "x-auth-mode") {
		t.Fatal("missing bearer preflight support", w.Code)
	}
}
