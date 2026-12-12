package httpserver

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
	"strings"
	"time"
)

func init() {
	modules = append(modules, func(s *Server, u, a *gin.RouterGroup) {
		if s.Config.App.MVPOnly {
			return
		}
		u.POST("/peer-invites", s.invite)
		u.DELETE("/peer-invites/:id", s.revokeInvite)
		u.POST("/peer-invites/redeem", s.redeemInvite)
		u.GET("/peer-connections", s.connections)
		u.POST("/peer-connections/:id/accept", s.decideConnection)
		u.POST("/peer-connections/:id/reject", s.decideConnection)
		u.DELETE("/peer-connections/:id", s.decideConnection)
		u.PUT("/peer-connections/:id/sharing", s.share)
		u.GET("/peers/:id/progress", s.peerProgress)
		u.PUT("/blocks/:id", s.block)
		u.DELETE("/blocks/:id", s.block)
		u.POST("/reports", s.report)
		a.GET("/reports", s.reports)
		a.PATCH("/reports/:id", s.resolveReport)
	})
}
func secretToken() (string, error) {
	b := make([]byte, 32)
	_, e := rand.Read(b)
	return hex.EncodeToString(b), e
}
func peerPair(a, b string) (string, string) {
	a, b = strings.ToLower(a), strings.ToLower(b)
	if a > b {
		return b, a
	}
	return a, b
}
func peerLock(ctx context.Context, q DB, a, b string) error {
	a, b = peerPair(a, b)
	_, e := q.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", a+":"+b)
	return e
}
func blocked(ctx context.Context, q DB, a, b string) (bool, error) {
	var yes bool
	e := q.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM user_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1))", a, b).Scan(&yes)
	return yes, e
}
func (s *Server) invite(c *gin.Context) {
	var in struct{}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	raw, e := secretToken()
	if e != nil {
		fail(c, e)
		return
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		var n int
		if e := tx.QueryRow(ctx, "SELECT count(*) FROM peer_invites WHERE inviter_id=$1 AND redeemed_at IS NULL AND revoked_at IS NULL AND expires_at>$2", p.ID, s.Now()).Scan(&n); e != nil {
			return nil, e
		}
		if n >= 20 {
			return nil, problem(429, "INVITE_LIMIT", "Revoke an unused invitation before creating another")
		}
		m, e := one(ctx, tx, "INSERT INTO peer_invites(inviter_id,token_hash,expires_at) VALUES($1,$2,$3) RETURNING id,expires_at", p.ID, digest(raw), s.Now().AddDate(0, 0, 7))
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "peer.invite_created", "peer_invite", str(m, "id"), c.GetString("request_id"), nil)
			m["token"] = raw
		}
		return m, e
	})
}
func (s *Server) revokeInvite(c *gin.Context) {
	iid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := one(ctx, tx, "UPDATE peer_invites SET revoked_at=COALESCE(revoked_at,$3) WHERE id=$1 AND inviter_id=$2 RETURNING id,revoked_at", iid, p.ID, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "peer.invite_revoked", "peer_invite", iid, c.GetString("request_id"), nil)
		}
		return m, e
	})
}
func (s *Server) redeemInvite(c *gin.Context) {
	var in struct {
		Token string `json:"token"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if len(in.Token) != 64 {
		fail(c, invalid("Invalid invitation token"))
		return
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := one(ctx, tx, "SELECT id,inviter_id,expires_at,redeemed_at,revoked_at FROM peer_invites WHERE token_hash=$1 FOR UPDATE", digest(in.Token))
		if e != nil {
			return nil, notFound
		}
		end, _ := platform.ParseTime(str(m, "expires_at"))
		if m["redeemed_at"] != nil || m["revoked_at"] != nil || !end.After(s.Now()) {
			return nil, problem(410, "INVITE_EXPIRED", "Invitation is expired or already used")
		}
		owner := str(m, "inviter_id")
		if owner == p.ID {
			return nil, invalid("Cannot invite yourself")
		}
		if e = peerLock(ctx, tx, p.ID, owner); e != nil {
			return nil, e
		}
		b, e := blocked(ctx, tx, p.ID, owner)
		if e != nil {
			return nil, e
		}
		if b {
			return nil, notFound
		}
		var active bool
		if e = tx.QueryRow(ctx, "SELECT status='active' FROM users WHERE id=$1", owner).Scan(&active); e != nil {
			return nil, e
		}
		if !active {
			return nil, notFound
		}
		a, bid := peerPair(owner, p.ID)
		existing, e := one(ctx, tx, "SELECT id,status FROM peer_connections WHERE user_a_id=$1 AND user_b_id=$2 FOR UPDATE", a, bid)
		var out map[string]any
		if e == notFound {
			out, e = one(ctx, tx, "INSERT INTO peer_connections(user_a_id,user_b_id,requested_by,status) VALUES($1,$2,$3,'pending') RETURNING id,status,requested_by", a, bid, p.ID)
		} else if e == nil {
			if str(existing, "status") == "accepted" || str(existing, "status") == "pending" {
				return nil, conflict
			}
			out, e = one(ctx, tx, "UPDATE peer_connections SET requested_by=$2,status='pending',accepted_at=NULL WHERE id=$1 RETURNING id,status,requested_by", str(existing, "id"), p.ID)
		}
		if e != nil {
			return nil, e
		}
		_, e = tx.Exec(ctx, "UPDATE peer_invites SET redeemed_by=$2,redeemed_at=$3 WHERE id=$1", str(m, "id"), p.ID, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "peer.invite_redeemed", "peer_connection", str(out, "id"), c.GetString("request_id"), nil)
		}
		return out, e
	})
}
func (s *Server) connections(c *gin.Context) {
	limit, cursor, e := page(c)
	if e != nil {
		fail(c, e)
		return
	}
	rows, e := query(c.Request.Context(), s.Pool, `SELECT pc.id,pc.status,pc.requested_by,pc.accepted_at,u.id AS peer_id,u.display_name,
 COALESCE(to_jsonb(own)-'connection_id'-'owner_id','{"share_habit_rate":false,"share_workout_count":false,"share_active_days":false}'::jsonb) AS sharing,
 COALESCE(to_jsonb(other)-'connection_id'-'owner_id','{"share_habit_rate":false,"share_workout_count":false,"share_active_days":false}'::jsonb) AS received_sharing
 FROM peer_connections pc JOIN users u ON u.id=CASE WHEN pc.user_a_id=$1 THEN pc.user_b_id ELSE pc.user_a_id END
 LEFT JOIN peer_sharing own ON own.connection_id=pc.id AND own.owner_id=$1 LEFT JOIN peer_sharing other ON other.connection_id=pc.id AND other.owner_id=u.id
 WHERE $1 IN(pc.user_a_id,pc.user_b_id) AND pc.status IN ('pending','accepted') AND u.status='active' AND ($2='' OR pc.id>NULLIF($2,'')::uuid)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$1)) ORDER BY pc.id LIMIT $3`, principal(c).ID, cursor, limit+1)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, list(rows, limit))
}
func connection(ctx context.Context, q DB, cid, uid string) (map[string]any, error) {
	return one(ctx, q, "SELECT * FROM peer_connections WHERE id=$1 AND $2 IN(user_a_id,user_b_id) FOR UPDATE", cid, uid)
}
func (s *Server) decideConnection(c *gin.Context) {
	cid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := connection(ctx, tx, cid, p.ID)
		if e != nil {
			return nil, e
		}
		other := str(m, "user_a_id")
		if other == p.ID {
			other = str(m, "user_b_id")
		}
		b, e := blocked(ctx, tx, p.ID, other)
		if e != nil {
			return nil, e
		}
		if b {
			return nil, notFound
		}
		state := "removed"
		if c.Request.Method != "DELETE" {
			if str(m, "requested_by") == p.ID {
				return nil, problem(403, "FORBIDDEN", "Only the invited participant can decide")
			}
			if strings.HasSuffix(c.Request.URL.Path, "/accept") {
				state = "accepted"
			} else {
				state = "rejected"
			}
			if str(m, "status") == state {
				return m, nil
			}
			if str(m, "status") != "pending" {
				return nil, conflict
			}
		}
		var accepted any
		if state == "accepted" {
			accepted = s.Now()
		}
		m, e = one(ctx, tx, "UPDATE peer_connections SET status=$2,accepted_at=$3 WHERE id=$1 RETURNING id,status,accepted_at", cid, state, accepted)
		if e != nil {
			return nil, e
		}
		_, e = tx.Exec(ctx, "DELETE FROM peer_sharing WHERE connection_id=$1", cid)
		if e == nil && state == "accepted" {
			_, e = tx.Exec(ctx, "INSERT INTO peer_sharing(connection_id,owner_id) VALUES($1,$2),($1,$3)", cid, p.ID, other)
		}
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "peer.connection_"+state, "peer_connection", cid, c.GetString("request_id"), nil)
		}
		return m, e
	})
}
func (s *Server) share(c *gin.Context) {
	cid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	var in struct {
		Habit   bool `json:"share_habit_rate"`
		Workout bool `json:"share_workout_count"`
		Days    bool `json:"share_active_days"`
	}
	if e = decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := connection(ctx, tx, cid, p.ID)
		if e != nil {
			return nil, e
		}
		if str(m, "status") != "accepted" {
			return nil, notFound
		}
		other := str(m, "user_a_id")
		if other == p.ID {
			other = str(m, "user_b_id")
		}
		b, e := blocked(ctx, tx, p.ID, other)
		if e != nil {
			return nil, e
		}
		if b {
			return nil, notFound
		}
		m, e = one(ctx, tx, "UPDATE peer_sharing SET share_habit_rate=$3,share_workout_count=$4,share_active_days=$5 WHERE connection_id=$1 AND owner_id=$2 RETURNING share_habit_rate,share_workout_count,share_active_days", cid, p.ID, in.Habit, in.Workout, in.Days)
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "peer.sharing_changed", "peer_connection", cid, c.GetString("request_id"), nil)
		}
		return m, e
	})
}
func (s *Server) peerProgress(c *gin.Context) {
	other, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	start, e := platform.ParseDate(c.Query("week_start"))
	today, _ := platform.ParseDate(platform.Date(s.Now()))
	if e != nil || start.Weekday() != time.Monday || start.After(today) || start.Before(today.AddDate(0, 0, -366)) {
		fail(c, invalid("week_start must be a Monday within the last year"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := one(ctx, tx, `SELECT sh.share_habit_rate,sh.share_workout_count,sh.share_active_days,u.display_name FROM peer_connections pc JOIN peer_sharing sh ON sh.connection_id=pc.id AND sh.owner_id=$2 JOIN users u ON u.id=$2 AND u.status='active' WHERE pc.status='accepted' AND $1 IN(pc.user_a_id,pc.user_b_id) AND $2 IN(pc.user_a_id,pc.user_b_id) AND $1<>$2 AND NOT EXISTS(SELECT 1 FROM user_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1)) FOR SHARE OF pc,sh`, p.ID, other)
		if e != nil {
			return nil, e
		}
		end := start.AddDate(0, 0, 7)
		if end.After(today.AddDate(0, 0, 1)) {
			end = today.AddDate(0, 0, 1)
		}
		stats, e := aggregate(ctx, tx, other, platform.Date(start), platform.Date(end))
		if e != nil {
			return nil, e
		}
		metrics := map[string]any{}
		if boolean(m, "share_habit_rate") {
			metrics["habit_completion_rate"] = stats["habits"].(map[string]any)["completion_rate"]
		}
		if boolean(m, "share_workout_count") {
			metrics["workout_count"] = stats["workouts"].(map[string]any)["completed"]
		}
		if boolean(m, "share_active_days") {
			metrics["active_days"] = stats["active_days"]
		}
		return map[string]any{"user_id": other, "display_name": m["display_name"], "week_start": platform.Date(start), "timezone": "Asia/Kolkata", "metrics": metrics}, nil
	})
}
func (s *Server) block(c *gin.Context) {
	other, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		if other == p.ID {
			return nil, invalid("Cannot block yourself")
		}
		// Keep audit-only unblock writes serialized with account deletion.
		if _, e := one(ctx, tx, "SELECT id FROM users WHERE id=$1 FOR KEY SHARE", other); e != nil {
			return nil, e
		}
		if e := peerLock(ctx, tx, p.ID, other); e != nil {
			return nil, e
		}
		if c.Request.Method == "DELETE" {
			_, e := tx.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", p.ID, other)
			if e == nil {
				e = audit(ctx, tx, p, p.ID, "peer.unblocked", "user", other, c.GetString("request_id"), nil)
			}
			return map[string]any{"blocked": false}, e
		}
		_, e := tx.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2) ON CONFLICT DO NOTHING", p.ID, other)
		if e != nil {
			return nil, e
		}
		a, b := peerPair(p.ID, other)
		_, e = tx.Exec(ctx, "UPDATE peer_connections SET status='removed',accepted_at=NULL WHERE user_a_id=$1 AND user_b_id=$2", a, b)
		if e == nil {
			_, e = tx.Exec(ctx, "DELETE FROM peer_sharing WHERE connection_id IN (SELECT id FROM peer_connections WHERE user_a_id=$1 AND user_b_id=$2)", a, b)
		}
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "peer.blocked", "user", other, c.GetString("request_id"), nil)
		}
		return map[string]any{"blocked": true}, e
	})
}
