package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
	"strings"
)

func (s *Server) report(c *gin.Context) {
	var in struct {
		UserID  string `json:"reported_user_id"`
		Reason  string `json:"reason_code"`
		Details string `json:"details"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if !platform.ValidID(in.UserID) || len(strings.TrimSpace(in.Reason)) < 1 || len(in.Reason) > 50 || len(in.Details) > 2000 {
		fail(c, invalid("Invalid report fields"))
		return
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		if in.UserID == p.ID {
			return nil, invalid("Cannot report yourself")
		}
		var related bool
		e := tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM peer_connections WHERE $1 IN(user_a_id,user_b_id) AND $2 IN(user_a_id,user_b_id))", p.ID, in.UserID).Scan(&related)
		if e != nil {
			return nil, e
		}
		if !related {
			return nil, notFound
		}
		m, e := one(ctx, tx, "INSERT INTO abuse_reports(reporter_id,reported_user_id,reason_code,details) VALUES($1,$2,$3,$4) RETURNING id,status,created_at", p.ID, in.UserID, in.Reason, in.Details)
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "report.created", "report", str(m, "id"), c.GetString("request_id"), nil)
		}
		return m, e
	})
}
func (s *Server) reports(c *gin.Context) {
	limit, cursor, e := page(c)
	if e != nil {
		fail(c, e)
		return
	}
	rows, e := query(c.Request.Context(), s.Pool, "SELECT * FROM abuse_reports WHERE ($1='' OR id>NULLIF($1,'')::uuid) ORDER BY id LIMIT $2", cursor, limit+1)
	if e != nil {
		fail(c, e)
		return
	}
	if e = audit(c.Request.Context(), s.Pool, principal(c), "", "report.reviewed", "report", "", c.GetString("request_id"), map[string]any{"count": len(rows)}); e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, list(rows, limit))
}
func (s *Server) resolveReport(c *gin.Context) {
	rid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	var in struct {
		Status string `json:"status"`
	}
	if e = decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if in.Status != "resolved" && in.Status != "dismissed" {
		fail(c, invalid("status must be resolved or dismissed"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := one(ctx, tx, "UPDATE abuse_reports SET status=$2,resolved_by_admin_id=$3,resolved_at=$4 WHERE id=$1 RETURNING id,status,resolved_at", rid, in.Status, p.ID, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, "", "report.resolved", "report", rid, c.GetString("request_id"), nil)
		}
		return m, e
	})
}
