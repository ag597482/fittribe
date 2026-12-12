package httpserver

import (
	"context"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
)

func init() {
	modules = append(modules, func(s *Server, u, a *gin.RouterGroup) {
		if s.Config.App.MVPOnly {
			return
		}
		u.POST("/peer-connections", s.inviteByPhone)
	})
}

// Limit exact-number lookup attempts, including unavailable numbers, per account.
func (s *Server) allowPhoneInvite(userID string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.Now()
	for key, entry := range s.limits {
		if !entry.until.After(now) {
			delete(s.limits, key)
		}
	}
	key := "phone-invite:" + userID
	entry := s.limits[key]
	if entry.until.IsZero() {
		entry.until = now.Add(time.Minute)
	}
	entry.count++
	s.limits[key] = entry
	return entry.count <= 20 && len(s.limits) <= 10000
}

func (s *Server) inviteByPhone(c *gin.Context) {
	p := principal(c)
	if !s.allowPhoneInvite(p.ID) {
		c.Header("Retry-After", "60")
		fail(c, problem(429, "RATE_LIMITED", "Too many invitation attempts. Try again in a minute."))
		return
	}
	var in struct {
		Phone string `json:"phone"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	number, e := phone(in.Phone)
	if e != nil {
		fail(c, e)
		return
	}
	unavailable := problem(404, "PEER_UNAVAILABLE", "No available account found for this number. Check the number and ask your peer to sign up first.")
	ctx := c.Request.Context()
	target, e := one(ctx, s.Pool, "SELECT id FROM users WHERE phone_e164=$1 AND status='active'", number)
	if e != nil {
		if e == notFound {
			e = unavailable
		}
		fail(c, e)
		return
	}
	other := str(target, "id")
	if other == p.ID {
		fail(c, invalid("Cannot invite yourself"))
		return
	}
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		fail(c, e)
		return
	}
	defer tx.Rollback(ctx)
	// Shared ordered user locks prevent deletion/suspension during creation without
	// crossed requests each taking an exclusive lock on their own user first.
	users, e := query(ctx, tx, "SELECT id,status FROM users WHERE id IN ($1,$2) ORDER BY id FOR SHARE", p.ID, other)
	if e != nil {
		fail(c, e)
		return
	}
	if e = s.check(ctx, tx, p, false); e != nil {
		fail(c, e)
		return
	}
	active := false
	for _, user := range users {
		if str(user, "id") == other && str(user, "status") == "active" {
			active = true
		}
	}
	if !active {
		fail(c, unavailable)
		return
	}
	out, e := s.createPhoneConnection(ctx, tx, p, other, c.GetString("request_id"), unavailable)
	if e == nil {
		e = tx.Commit(ctx)
	}
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 201, out)
}

func (s *Server) createPhoneConnection(ctx context.Context, tx pgx.Tx, p Principal, other, requestID string, unavailable error) (map[string]any, error) {
	// Serialize the per-sender pending quota before serializing the peer pair.
	if _, e := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", "phone-inviter:"+p.ID); e != nil {
		return nil, e
	}
	if e := peerLock(ctx, tx, p.ID, other); e != nil {
		return nil, e
	}
	denied, e := blocked(ctx, tx, p.ID, other)
	if e != nil {
		return nil, e
	}
	if denied {
		return nil, unavailable
	}
	a, b := peerPair(p.ID, other)
	existing, e := one(ctx, tx, "SELECT id,status FROM peer_connections WHERE user_a_id=$1 AND user_b_id=$2 FOR UPDATE", a, b)
	if e != nil && e != notFound {
		return nil, e
	}
	if e == nil {
		switch str(existing, "status") {
		case "pending":
			return nil, problem(409, "CONNECTION_PENDING", "An invitation is already pending. Check your Peers screen.")
		case "accepted":
			return nil, problem(409, "ALREADY_CONNECTED", "You are already connected with this person.")
		}
	}
	var pending int
	if e = tx.QueryRow(ctx, "SELECT count(*) FROM peer_connections WHERE requested_by=$1 AND status='pending'", p.ID).Scan(&pending); e != nil {
		return nil, e
	}
	if pending >= 20 {
		return nil, problem(429, "INVITE_LIMIT", "You have 20 pending invitations. Remove an unused invitation before sending another.")
	}
	var out map[string]any
	if existing == nil {
		out, e = one(ctx, tx, "INSERT INTO peer_connections(user_a_id,user_b_id,requested_by,status) VALUES($1,$2,$3,'pending') RETURNING id,status,requested_by", a, b, p.ID)
	} else {
		out, e = one(ctx, tx, "UPDATE peer_connections SET requested_by=$2,status='pending',accepted_at=NULL WHERE id=$1 RETURNING id,status,requested_by", existing["id"], p.ID)
	}
	if e != nil {
		return nil, e
	}
	if _, e = tx.Exec(ctx, "DELETE FROM peer_sharing WHERE connection_id=$1", out["id"]); e != nil {
		return nil, e
	}
	e = audit(ctx, tx, p, p.ID, "peer.invitation_sent", "peer_connection", str(out, "id"), requestID, nil)
	return out, e
}
