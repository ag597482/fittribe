package httpserver

import (
	"github.com/gin-gonic/gin"
	"inhealth/internal/platform"
	"net/http"
)

func (s *Server) deleteAccount(c *gin.Context) {
	var in struct {
		CurrentPassword string `json:"current_password"`
		Confirmation    string `json:"confirmation"`
	}
	if err := decode(c, &in); err != nil {
		fail(c, err)
		return
	}
	if in.CurrentPassword == "" || in.Confirmation != "DELETE" {
		fail(c, invalid("current_password and confirmation DELETE are required"))
		return
	}
	ctx := c.Request.Context()
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		fail(c, err)
		return
	}
	defer tx.Rollback(ctx)
	p := principal(c)
	// Serialize with every authenticated write and revalidate credentials after
	// acquiring the lock, including a password reset racing this request.
	if err = s.check(ctx, tx, p, true); err != nil {
		fail(c, err)
		return
	}
	var hash string
	if err = tx.QueryRow(ctx, "SELECT password_hash FROM users WHERE id=$1", p.ID).Scan(&hash); err != nil {
		fail(c, err)
		return
	}
	if !platform.CheckPassword(hash, in.CurrentPassword) {
		fail(c, problem(http.StatusForbidden, "INVALID_PASSWORD", "Current password is incorrect"))
		return
	}
	// The database trigger removes dependent rows and scoped audit records in
	// this transaction. Do not append an identifiable account-deleted tombstone.
	if _, err = tx.Exec(ctx, "DELETE FROM users WHERE id=$1", p.ID); err != nil {
		fail(c, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		fail(c, err)
		return
	}
	s.setCookie(c, "user", "", -1)
	c.Status(http.StatusNoContent)
}
