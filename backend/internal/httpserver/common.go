package httpserver

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"inhealth/internal/platform"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
)

type DB interface {
	Exec(context.Context, string, ...any) (pgconn.CommandTag, error)
	Query(context.Context, string, ...any) (pgx.Rows, error)
	QueryRow(context.Context, string, ...any) pgx.Row
}
type Principal struct {
	ID, Kind, Purpose string
	Version           int64
}
type apiError struct {
	Status        int
	Code, Message string
}

func (e *apiError) Error() string                    { return e.Message }
func problem(status int, code, message string) error { return &apiError{status, code, message} }
func invalid(message string) error                   { return problem(422, "INVALID_INPUT", message) }

var notFound = problem(404, "NOT_FOUND", "Record not found")
var conflict = problem(409, "CONFLICT", "Record changed or request conflicts with existing data")
var unauthorized = problem(401, "UNAUTHORIZED", "Sign in again or check credentials")

func principal(c *gin.Context) Principal {
	p, _ := c.Get("principal")
	if p == nil {
		return Principal{}
	}
	return p.(Principal)
}
func decode(c *gin.Context, dst any) error {
	if strings.Split(c.GetHeader("Content-Type"), ";")[0] != "application/json" {
		return invalid("Use application/json")
	}
	d := json.NewDecoder(c.Request.Body)
	d.DisallowUnknownFields()
	if e := d.Decode(dst); e != nil {
		return invalid("Invalid or oversized JSON request")
	}
	var extra any
	if e := d.Decode(&extra); e != io.EOF {
		return invalid("Only one JSON object is allowed")
	}
	return nil
}
func fail(c *gin.Context, err error) {
	a := &apiError{503, "UNAVAILABLE", "Service unavailable; retry later"}
	var p *apiError
	var db *pgconn.PgError
	if errors.As(err, &p) {
		a = p
	} else if errors.Is(err, pgx.ErrNoRows) {
		a = notFound.(*apiError)
	} else if errors.As(err, &db) {
		switch db.Code {
		case "23505", "40001", "40P01":
			a = conflict.(*apiError)
		case "23514", "22P02", "22003", "22007", "22008":
			a = invalid("Invalid field value").(*apiError)
		case "23503":
			a = invalid("Referenced record is not available").(*apiError)
		}
	}
	c.AbortWithStatusJSON(a.Status, gin.H{"error": gin.H{"code": a.Code, "message": a.Message, "request_id": c.GetString("request_id")}})
}
func reply(c *gin.Context, status int, v any) { c.JSON(status, normalize(v)) }
func normalize(v any) any {
	switch x := v.(type) {
	case time.Time:
		return platform.Format(x)
	case map[string]any:
		for k, val := range x {
			x[k] = normalize(val)
		}
		return x
	case []map[string]any:
		for _, val := range x {
			normalize(val)
		}
		return x
	case []any:
		for i, val := range x {
			x[i] = normalize(val)
		}
		return x
	case string:
		if len(x) >= 20 && x[10] == 'T' {
			if t, e := time.Parse(time.RFC3339Nano, x); e == nil {
				return platform.Format(t)
			}
		}
	}
	return v
}
func query(ctx context.Context, q DB, sql string, args ...any) ([]map[string]any, error) {
	rows, e := q.Query(ctx, sql, args...)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	out := []map[string]any{}
	fields := rows.FieldDescriptions()
	for rows.Next() {
		vals, e := rows.Values()
		if e != nil {
			return nil, e
		}
		m := map[string]any{}
		for i, v := range vals {
			switch x := v.(type) {
			case time.Time:
				if fields[i].DataTypeOID == 1082 {
					v = x.Format("2006-01-02")
				} else {
					v = platform.Format(x)
				}
			case [16]byte:
				h := hex.EncodeToString(x[:])
				v = h[:8] + "-" + h[8:12] + "-" + h[12:16] + "-" + h[16:20] + "-" + h[20:]
			case pgtype.Numeric:
				f, e := x.Float64Value()
				if e != nil {
					return nil, e
				}
				v = f.Float64
			case pgtype.Time:
				v = time.UnixMicro(x.Microseconds).UTC().Format("15:04:05")
			}
			m[fields[i].Name] = v
		}
		out = append(out, m)
	}
	return out, rows.Err()
}
func one(ctx context.Context, q DB, sql string, args ...any) (map[string]any, error) {
	rows, e := query(ctx, q, sql, args...)
	if e != nil {
		return nil, e
	}
	if len(rows) == 0 {
		return nil, notFound
	}
	return rows[0], nil
}
func audit(ctx context.Context, tx DB, p Principal, userID, eventType, entityType, entityID, requestID string, meta map[string]any) error {
	if meta == nil {
		meta = map[string]any{}
	}
	b, e := json.Marshal(meta)
	if e != nil || len(b) > 4096 {
		return invalid("Audit metadata is too large")
	}
	_, e = tx.Exec(ctx, "INSERT INTO event_logs(user_id,actor_type,actor_id,event_type,entity_type,entity_id,request_id,meta_data) VALUES(NULLIF($1,'')::uuid,$2,NULLIF($3,''),$4,$5,NULLIF($6,'')::uuid,NULLIF($7,''),$8)", userID, p.Kind, p.ID, eventType, entityType, entityID, requestID, b)
	return e
}
func (s *Server) run(c *gin.Context, status int, fn func(context.Context, pgx.Tx, Principal) (any, error)) {
	ctx := c.Request.Context()
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		fail(c, e)
		return
	}
	defer tx.Rollback(ctx)
	p := principal(c)
	if e = s.check(ctx, tx, p, true); e != nil {
		fail(c, e)
		return
	}
	v, e := fn(ctx, tx, p)
	if e == nil {
		e = tx.Commit(ctx)
	}
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, status, v)
}
func (s *Server) tx(c *gin.Context, fn func(context.Context, pgx.Tx, Principal) (any, error)) {
	s.run(c, 200, fn)
}
func id(c *gin.Context, key string) (string, error) {
	v := strings.ToLower(c.Param(key))
	if !platform.ValidID(v) {
		return "", invalid("Invalid resource ID")
	}
	return v, nil
}
func integer(m map[string]any, key string) int64 {
	switch v := m[key].(type) {
	case int64:
		return v
	case int32:
		return int64(v)
	case int:
		return int64(v)
	case float64:
		return int64(v)
	}
	return 0
}
func number(m map[string]any, key string) float64 {
	switch v := m[key].(type) {
	case float64:
		return v
	case int64:
		return float64(v)
	case int32:
		return float64(v)
	case int:
		return float64(v)
	}
	return 0
}
func str(m map[string]any, key string) string   { v, _ := m[key].(string); return v }
func boolean(m map[string]any, key string) bool { v, _ := m[key].(bool); return v }
func page(c *gin.Context) (int, string, error) {
	n := 20
	var e error
	if raw := c.Query("limit"); raw != "" {
		n, e = strconv.Atoi(raw)
		if e != nil || n < 1 || n > 100 {
			return 0, "", invalid("limit must be 1 to 100")
		}
	}
	cursor := c.Query("cursor")
	if cursor != "" && !platform.ValidID(cursor) {
		return 0, "", invalid("Invalid cursor")
	}
	return n, cursor, nil
}
func list(items []map[string]any, limit int) map[string]any {
	next := ""
	if len(items) > limit {
		next = str(items[limit-1], "id")
		items = items[:limit]
	}
	return map[string]any{"items": items, "next_cursor": next}
}
func (s *Server) dateRange(c *gin.Context) (string, string, error) {
	to := c.Query("to")
	from := c.Query("from")
	if to == "" {
		to = platform.Date(s.Now().AddDate(0, 0, 1))
	}
	if from == "" {
		from = platform.Date(s.Now().AddDate(0, 0, -29))
	}
	a, e := platform.ParseDate(from)
	if e != nil {
		return "", "", invalid("Invalid from date")
	}
	b, e := platform.ParseDate(to)
	if e != nil || !b.After(a) || b.Sub(a) > 366*24*time.Hour {
		return "", "", invalid("Date range must be 1 to 366 days")
	}
	return from, to, nil
}
func (s *Server) editableDate(date string) error {
	d, e := platform.ParseDate(date)
	today, _ := platform.ParseDate(platform.Date(s.Now()))
	if e != nil || d.After(today) || d.Before(today.AddDate(0, 0, -7)) {
		return invalid("Date must be today or one of the previous seven IST dates")
	}
	return nil
}
func expected(c *gin.Context) (int64, error) {
	var in struct {
		ExpectedVersion int64 `json:"expected_version"`
	}
	if e := decode(c, &in); e != nil {
		return 0, e
	}
	if in.ExpectedVersion < 1 {
		return 0, invalid("expected_version is required")
	}
	return in.ExpectedVersion, nil
}
func methodWrite(method string) bool {
	return method != "GET" && method != "HEAD" && method != "OPTIONS"
}

var _ = http.StatusOK
