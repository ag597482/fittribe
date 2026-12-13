package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
	"strings"
)

func (s *Server) me(c *gin.Context) {
	u, e := one(c.Request.Context(), s.Pool, "SELECT "+userColumns+" FROM users WHERE id=$1", principal(c).ID)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, u)
}
func (s *Server) updateMe(c *gin.Context) {
	var in struct {
		Name          *string `json:"display_name"`
		Notifications *bool   `json:"notification_enabled"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if in.Name != nil {
		v := strings.TrimSpace(*in.Name)
		in.Name = &v
		if len(v) < 1 || len(v) > 100 {
			fail(c, invalid("Invalid display name"))
			return
		}
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		u, e := one(ctx, tx, "UPDATE users SET display_name=COALESCE($2,display_name),notification_enabled=COALESCE($3,notification_enabled),updated_at=$4 WHERE id=$1 RETURNING "+userColumns, p.ID, in.Name, in.Notifications, s.Now())
		if e != nil {
			return nil, e
		}
		return u, audit(ctx, tx, p, p.ID, "user.updated", "user", p.ID, c.GetString("request_id"), map[string]any{"changed_fields": []string{"profile_preferences"}})
	})
}
func (s *Server) logout(c *gin.Context) {
	p := principal(c)
	s.setCookie(c, p.Kind, "", -1)
	u := ""
	if p.Kind == "user" {
		u = p.ID
	}
	if e := audit(c.Request.Context(), s.Pool, p, u, "auth.local_logout", p.Kind, u, c.GetString("request_id"), nil); e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, map[string]any{"logged_out": true, "server_tokens_revoked": false})
}
func (s *Server) logoutAll(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		_, e := tx.Exec(ctx, "UPDATE users SET credential_version=credential_version+1,updated_at=$2 WHERE id=$1", p.ID, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "auth.tokens_revoked", "user", p.ID, c.GetString("request_id"), nil)
		}
		if e == nil {
			s.setCookie(c, "user", "", -1)
		}
		return map[string]any{"logged_out": true, "server_tokens_revoked": true}, e
	})
}
func (s *Server) changePassword(c *gin.Context) {
	var in struct {
		Current string `json:"current_password"`
		New     string `json:"new_password"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	hash, e := platform.HashPassword(in.New)
	if e != nil {
		fail(c, invalid(e.Error()))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		var old string
		if e := tx.QueryRow(ctx, "SELECT password_hash FROM users WHERE id=$1", p.ID).Scan(&old); e != nil {
			return nil, e
		}
		if !platform.CheckPassword(old, in.Current) {
			return nil, problem(403, "INVALID_PASSWORD", "Current password is incorrect")
		}
		if in.Current == in.New {
			return nil, invalid("Choose a different password")
		}
		u, e := one(ctx, tx, "UPDATE users SET password_hash=$2,must_change_password=false,credential_version=credential_version+1,updated_at=$3 WHERE id=$1 RETURNING "+userColumns, p.ID, hash, s.Now())
		if e != nil {
			return nil, e
		}
		if e = audit(ctx, tx, p, p.ID, "user.password_changed", "user", p.ID, c.GetString("request_id"), nil); e != nil {
			return nil, e
		}
		p.Version = integer(u, "credential_version")
		p.Purpose = "full"
		return s.authResponse(c, p, u)
	})
}
func (s *Server) users(c *gin.Context) {
	p, e := phone(c.Query("phone"))
	if e != nil {
		fail(c, e)
		return
	}
	u, e := one(c.Request.Context(), s.Pool, "SELECT id,display_name,status,credential_version,must_change_password FROM users WHERE phone_e164=$1", p)
	if e != nil {
		fail(c, e)
		return
	}
	if e = audit(c.Request.Context(), s.Pool, principal(c), str(u, "id"), "user.lookup", "user", str(u, "id"), c.GetString("request_id"), nil); e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, u)
}
func (s *Server) resetPassword(c *gin.Context) {
	uid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	var in struct {
		AdminPassword string `json:"admin_password"`
		Temporary     string `json:"temporary_password"`
		Version       int64  `json:"expected_credential_version"`
		Reason        string `json:"reason"`
		RequestID     string `json:"request_id"`
	}
	if e = decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if !platform.ValidID(in.RequestID) || len(strings.TrimSpace(in.Reason)) < 1 || len(in.Reason) > 500 {
		fail(c, invalid("request_id and bounded reason are required"))
		return
	}
	if !platform.CheckPassword(s.Config.Admin.PasswordHash, in.AdminPassword) {
		fail(c, problem(403, "INVALID_PASSWORD", "Administrator password is incorrect"))
		return
	}
	hash, e := platform.HashPassword(in.Temporary)
	if e != nil {
		fail(c, invalid(e.Error()))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		_, e := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", p.ID+in.RequestID)
		if e != nil {
			return nil, e
		}
		prior, e := one(ctx, tx, "SELECT entity_id FROM event_logs WHERE actor_type='admin' AND actor_id=$1 AND event_type='user.password_reset' AND request_id=$2", p.ID, in.RequestID)
		if e == nil {
			if str(prior, "entity_id") != uid {
				return nil, conflict
			}
			return map[string]any{"reset": true, "user_id": uid}, nil
		}
		if e != notFound {
			return nil, e
		}
		var v int64
		if e = tx.QueryRow(ctx, "SELECT credential_version FROM users WHERE id=$1 FOR UPDATE", uid).Scan(&v); e != nil {
			return nil, e
		}
		if v != in.Version {
			return nil, conflict
		}
		_, e = tx.Exec(ctx, "UPDATE users SET password_hash=$2,must_change_password=true,credential_version=credential_version+1,updated_at=$3 WHERE id=$1", uid, hash, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, uid, "user.password_reset", "user", uid, in.RequestID, map[string]any{"reason": in.Reason})
		}
		return map[string]any{"reset": true, "user_id": uid}, e
	})
}
func (s *Server) revokeUser(c *gin.Context) {
	uid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	var in struct {
		Reason  string `json:"reason"`
		Version int64  `json:"expected_credential_version"`
	}
	if e = decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if len(strings.TrimSpace(in.Reason)) < 1 || len(in.Reason) > 500 {
		fail(c, invalid("reason is required"))
		return
	}
	if strings.HasSuffix(c.Request.URL.Path, "/revoke-access") && in.Version < 1 {
		fail(c, invalid("expected_credential_version is required"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		var v int64
		if e := tx.QueryRow(ctx, "SELECT credential_version FROM users WHERE id=$1 FOR UPDATE", uid).Scan(&v); e != nil {
			return nil, e
		}
		if in.Version != 0 && in.Version != v {
			return nil, conflict
		}
		suspend := strings.HasSuffix(c.Request.URL.Path, "/suspend")
		_, e := tx.Exec(ctx, "UPDATE users SET credential_version=credential_version+1,status=CASE WHEN $2 THEN 'suspended' ELSE status END,updated_at=$3 WHERE id=$1", uid, suspend, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, uid, "auth.tokens_revoked", "user", uid, c.GetString("request_id"), map[string]any{"reason": in.Reason, "suspended": suspend})
		}
		return map[string]any{"revoked": true}, e
	})
}
