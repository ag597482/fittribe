package httpserver

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"github.com/gin-gonic/gin"
	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5"
	"github.com/nyaruka/phonenumbers/v2"
	"inhealth/internal/platform"
	"net/http"
	"strings"
)

const userColumns = "id,display_name,phone_e164,status,must_change_password,credential_version,timezone,unit_system,notification_enabled,created_at,updated_at"

func phone(v string) (string, error) {
	num, e := phonenumbers.Parse(strings.TrimSpace(v), "IN")
	if e != nil || !phonenumbers.IsValidNumberForRegion(num, "IN") {
		return "", invalid("Use a valid Indian mobile number")
	}
	// Some Indian ranges match both fixed-line and mobile numbering patterns.
	// Reject definite non-mobile types without rejecting these valid mobiles.
	kind := phonenumbers.GetNumberType(num)
	if kind != phonenumbers.MOBILE && kind != phonenumbers.FIXED_LINE_OR_MOBILE {
		return "", invalid("Use a valid Indian mobile number")
	}
	return phonenumbers.Format(num, phonenumbers.E164), nil
}

type claims struct {
	Kind    string `json:"kind"`
	Version int64  `json:"credential_version"`
	Purpose string `json:"purpose"`
	jwt.RegisteredClaims
}

func (s *Server) issue(p Principal) (string, error) {
	key := s.Config.Auth.UserSigningKey
	if p.Kind == "admin" {
		key = s.Config.Auth.AdminSigningKey
	}
	c := claims{Kind: p.Kind, Version: p.Version, Purpose: p.Purpose, RegisteredClaims: jwt.RegisteredClaims{Issuer: "in-health", Subject: p.ID, Audience: jwt.ClaimStrings{"in-health-" + p.Kind}, IssuedAt: jwt.NewNumericDate(s.Now())}}
	return jwt.NewWithClaims(jwt.SigningMethodHS256, c).SignedString([]byte(key))
}
func (s *Server) check(ctx context.Context, q DB, p Principal, lock bool) error {
	if p.Kind == "admin" {
		if p.ID != s.Config.Admin.ID || p.Version != s.Config.Admin.CredentialVersion {
			return unauthorized
		}
		return nil
	}
	if p.Kind != "user" || !platform.ValidID(p.ID) {
		return unauthorized
	}
	suffix := ""
	if lock {
		suffix = " FOR UPDATE"
	}
	var status string
	var version int64
	var restricted bool
	e := q.QueryRow(ctx, "SELECT status,credential_version,must_change_password FROM users WHERE id=$1"+suffix, p.ID).Scan(&status, &version, &restricted)
	if e == pgx.ErrNoRows {
		return unauthorized
	}
	if e != nil {
		return e
	}
	if status != "active" || version != p.Version {
		return unauthorized
	}
	if restricted && p.Purpose != "password_change" {
		return unauthorized
	}
	return nil
}
func (s *Server) authenticate(kind string, allowRestricted bool) gin.HandlerFunc {
	return func(c *gin.Context) {
		raw := strings.TrimPrefix(c.GetHeader("Authorization"), "Bearer ")
		cookieAuth := false
		if raw == "" {
			if c.GetHeader("X-Auth-Mode") == "bearer" {
				fail(c, unauthorized)
				return
			}
			var e error
			raw, e = c.Cookie("in_health_" + kind)
			if e != nil {
				fail(c, unauthorized)
				return
			}
			cookieAuth = true
		}
		if cookieAuth && methodWrite(c.Request.Method) && c.GetHeader("Origin") == "" {
			fail(c, problem(403, "CSRF_REJECTED", "Browser writes require an allowed Origin"))
			return
		}
		parsed := &claims{}
		token, e := jwt.ParseWithClaims(raw, parsed, func(t *jwt.Token) (any, error) {
			if parsed.Kind == "admin" {
				return []byte(s.Config.Auth.AdminSigningKey), nil
			}
			if parsed.Kind == "user" {
				return []byte(s.Config.Auth.UserSigningKey), nil
			}
			return nil, unauthorized
		}, jwt.WithValidMethods([]string{"HS256"}), jwt.WithIssuer("in-health"), jwt.WithTimeFunc(s.Now))
		if e != nil || !token.Valid || parsed.Subject == "" || len(parsed.Audience) != 1 || parsed.Audience[0] != "in-health-"+parsed.Kind || (parsed.Purpose != "full" && parsed.Purpose != "password_change") {
			fail(c, unauthorized)
			return
		}
		if parsed.Kind != kind {
			fail(c, problem(403, "FORBIDDEN", "Wrong account type"))
			return
		}
		p := Principal{parsed.Subject, parsed.Kind, parsed.Purpose, parsed.Version}
		if e = s.check(c.Request.Context(), s.Pool, p, false); e != nil {
			fail(c, e)
			return
		}
		if !allowRestricted && p.Purpose != "full" {
			fail(c, problem(403, "PASSWORD_CHANGE_REQUIRED", "Choose a new password to continue"))
			return
		}
		c.Set("principal", p)
		if cookieAuth {
			s.setCookie(c, kind, raw, 180*24*60*60)
		}
		c.Next()
	}
}
func (s *Server) setCookie(c *gin.Context, kind, token string, maxAge int) {
	http.SetCookie(c.Writer, &http.Cookie{Name: "in_health_" + kind, Value: token, Path: "/api/v1", HttpOnly: true, Secure: s.Config.HTTP.CookieSecure, SameSite: http.SameSiteStrictMode, MaxAge: maxAge})
}
func (s *Server) authResponse(c *gin.Context, p Principal, user map[string]any) (map[string]any, error) {
	token, e := s.issue(p)
	if e != nil {
		return nil, e
	}
	out := map[string]any{"must_change_password": p.Purpose == "password_change", "user": user}
	if c.GetHeader("Origin") != "" && c.GetHeader("X-Auth-Mode") != "bearer" {
		s.setCookie(c, p.Kind, token, 180*24*60*60)
	} else {
		out["token"] = token
	}
	return out, nil
}
func (s *Server) signup(c *gin.Context) {
	var in struct {
		Phone    string `json:"phone"`
		Password string `json:"password"`
		Name     string `json:"display_name"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	p, e := phone(in.Phone)
	if e != nil {
		fail(c, e)
		return
	}
	in.Name = strings.TrimSpace(in.Name)
	if len(in.Name) < 1 || len(in.Name) > 100 {
		fail(c, invalid("Name must contain 1 to 100 characters"))
		return
	}
	h, e := platform.HashPassword(in.Password)
	if e != nil {
		fail(c, invalid(e.Error()))
		return
	}
	ctx := c.Request.Context()
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		fail(c, e)
		return
	}
	defer tx.Rollback(ctx)
	u, e := one(ctx, tx, "INSERT INTO users(display_name,phone_e164,password_hash) VALUES($1,$2,$3) RETURNING "+userColumns, in.Name, p, h)
	if e != nil {
		fail(c, e)
		return
	}
	actor := Principal{str(u, "id"), "user", "full", 1}
	if e = audit(ctx, tx, actor, actor.ID, "user.created", "user", actor.ID, c.GetString("request_id"), nil); e != nil {
		fail(c, e)
		return
	}
	if e = tx.Commit(ctx); e != nil {
		fail(c, e)
		return
	}
	out, e := s.authResponse(c, actor, u)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 201, out)
}
func (s *Server) login(c *gin.Context) {
	var in struct {
		Phone    string `json:"phone"`
		Password string `json:"password"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	p, e := phone(in.Phone)
	if e != nil {
		fail(c, unauthorized)
		return
	}
	ctx := c.Request.Context()
	u, e := one(ctx, s.Pool, "SELECT "+userColumns+",password_hash FROM users WHERE phone_e164=$1", p)
	if e != nil || !platform.CheckPassword(str(u, "password_hash"), in.Password) || str(u, "status") != "active" {
		fail(c, unauthorized)
		return
	}
	delete(u, "password_hash")
	purpose := "full"
	if boolean(u, "must_change_password") {
		purpose = "password_change"
	}
	actor := Principal{str(u, "id"), "user", purpose, integer(u, "credential_version")}
	if e = audit(ctx, s.Pool, actor, actor.ID, "auth.login", "user", actor.ID, c.GetString("request_id"), nil); e != nil {
		fail(c, e)
		return
	}
	out, e := s.authResponse(c, actor, u)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, out)
}
func (s *Server) adminLogin(c *gin.Context) {
	var in struct {
		ID       string `json:"admin_id"`
		Password string `json:"password"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if in.ID != s.Config.Admin.ID || !platform.CheckPassword(s.Config.Admin.PasswordHash, in.Password) {
		fail(c, unauthorized)
		return
	}
	p := Principal{in.ID, "admin", "full", s.Config.Admin.CredentialVersion}
	if e := audit(c.Request.Context(), s.Pool, p, "", "auth.login", "admin", "", c.GetString("request_id"), nil); e != nil {
		fail(c, e)
		return
	}
	out, e := s.authResponse(c, p, map[string]any{"id": p.ID, "role": "admin"})
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, out)
}
func digest(v string) string { b := sha256.Sum256([]byte(v)); return hex.EncodeToString(b[:]) }
