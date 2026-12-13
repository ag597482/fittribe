package httpserver

import (
	"context"
	"encoding/json"
	"errors"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"inhealth/internal/platform"
	"time"
)

func init() {
	modules = append(modules, func(s *Server, u, a *gin.RouterGroup) {
		u.GET("/progress", s.progress)
		u.GET("/progress/exercises/:id", s.exerciseProgress)
		u.POST("/summaries/preview", s.summaryPreview)
		u.GET("/summaries", s.summaryList)
		u.GET("/summaries/:id", s.summaryGet)
		u.POST("/summaries/:id/save", s.summarySave)
	})
}
func aggregate(ctx context.Context, q DB, uid, from, to string) (map[string]any, error) {
	m, e := one(ctx, q, `WITH due AS (
 SELECT h.id,h.target_value,d::date AS day,COALESCE(l.value,0) value FROM habits h
 CROSS JOIN generate_series($2::date,$3::date-1,interval '1 day') d
 LEFT JOIN habit_logs l ON l.habit_id=h.id AND l.local_date=d::date
 WHERE h.user_id=$1 AND d::date>=h.start_date AND (h.archived_from_date IS NULL OR d::date<h.archived_from_date) AND extract(dow FROM d)::smallint=ANY(h.weekdays)
), w AS (SELECT local_date,duration_seconds FROM workout_sessions WHERE user_id=$1 AND status='completed' AND local_date >=$2::date AND local_date<$3::date), active AS (SELECT day FROM due WHERE value>=target_value UNION SELECT local_date FROM w)
 SELECT (SELECT count(*) FROM due)::bigint scheduled,(SELECT count(*) FROM due WHERE value>=target_value)::bigint completed,
 (SELECT count(*) FROM w)::bigint workout_count,COALESCE((SELECT sum(duration_seconds) FROM w),0)::bigint duration_seconds,(SELECT count(*) FROM active)::bigint active_days`, uid, from, to)
	if e != nil {
		return nil, e
	}
	var rate any
	if n := number(m, "scheduled"); n > 0 {
		rate = number(m, "completed") / n
	}
	return map[string]any{"habits": map[string]any{"scheduled": integer(m, "scheduled"), "completed": integer(m, "completed"), "completion_rate": rate}, "workouts": map[string]any{"completed": integer(m, "workout_count"), "duration_seconds": integer(m, "duration_seconds")}, "active_days": integer(m, "active_days"), "from": from, "to": to, "timezone": "Asia/Kolkata"}, nil
}
func exerciseSeries(ctx context.Context, q DB, uid, eid, from, to string) (map[string]any, error) {
	ex, e := one(ctx, q, `SELECT e.id,e.name,e.tracking_type,e.status FROM exercises e WHERE e.id=$1 AND (e.status='published' OR EXISTS(SELECT 1 FROM workout_exercises w WHERE w.exercise_id=e.id AND w.user_id=$2) OR EXISTS(SELECT 1 FROM tracked_exercises t WHERE t.exercise_id=e.id AND t.user_id=$2))`, eid, uid)
	if e != nil {
		return nil, e
	}
	series, e := query(ctx, q, `SELECT ws.id AS session_id,ws.local_date,ws.finished_at,we.tracking_type_snapshot AS tracking_type,
 max(st.load_kg)::float8 AS best_set_load_kg,COALESCE(sum(st.reps),0)::bigint AS total_reps,COALESCE(sum(st.duration_seconds),0)::bigint AS duration_seconds,
 COALESCE(sum(st.load_kg*st.reps),0)::float8 AS volume_kg_reps,
 (array_agg(st.reps ORDER BY st.load_kg DESC NULLS LAST,st.reps DESC NULLS LAST,we.sort_order,st.set_number))[1] AS reps_at_best_load
 FROM workout_sessions ws JOIN workout_exercises we ON we.session_id=ws.id JOIN workout_sets st ON st.workout_exercise_id=we.id
 WHERE ws.user_id=$1 AND ws.status='completed' AND we.exercise_id=$2 AND ws.local_date >=$3::date AND ws.local_date<$4::date
 GROUP BY ws.id,ws.local_date,ws.finished_at,we.tracking_type_snapshot ORDER BY ws.finished_at,ws.id LIMIT 1001`, uid, eid, from, to)
	if e != nil {
		return nil, e
	}
	if len(series) > 1000 {
		return nil, invalid("Exercise series exceeds 1000 workouts; use a smaller date range")
	}
	metric := "total_reps"
	switch str(ex, "tracking_type") {
	case "reps_load":
		metric = "best_set_load_kg"
	case "duration":
		metric = "duration_seconds"
	}
	return map[string]any{"exercise_id": eid, "name": ex["name"], "tracking_type": ex["tracking_type"], "status": ex["status"], "metric": metric, "series": series}, nil
}
func (s *Server) progress(c *gin.Context) {
	from, to, e := s.dateRange(c)
	if e != nil {
		fail(c, e)
		return
	}
	m, e := aggregate(c.Request.Context(), s.Pool, principal(c).ID, from, to)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, m)
}
func (s *Server) exerciseProgress(c *gin.Context) {
	eid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	from, to, e := s.dateRange(c)
	if e != nil {
		fail(c, e)
		return
	}
	m, e := exerciseSeries(c.Request.Context(), s.Pool, principal(c).ID, eid, from, to)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, m)
}

const summaryCols = "id,week_start,period_end_exclusive,timezone,generated_at,source_as_of,saved_at,expires_at,status,calculation_version,payload_json AS payload"

func (s *Server) summaryPreview(c *gin.Context) {
	var in struct {
		RequestID string `json:"request_id"`
		Week      string `json:"week_start"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	start, e := platform.ParseDate(in.Week)
	today, _ := platform.ParseDate(platform.Date(s.Now()))
	if e != nil || start.Weekday() != time.Monday || start.After(today) || start.Before(today.AddDate(0, 0, -366)) || !platform.ValidID(in.RequestID) {
		fail(c, invalid("Provide request_id and a Monday within the last year"))
		return
	}
	ctx := c.Request.Context()
	source := s.Now()
	tx, e := s.Pool.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead})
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
	prior, e := one(ctx, tx, "SELECT "+summaryCols+" FROM summary_snapshots WHERE user_id=$1 AND request_id=$2", p.ID, in.RequestID)
	if e == nil {
		if str(prior, "week_start") != in.Week {
			fail(c, conflict)
			return
		}
		if expired(prior, s.Now()) {
			fail(c, problem(410, "PREVIEW_EXPIRED", "Generate a new summary"))
			return
		}
		reply(c, 201, prior)
		return
	}
	if e != notFound {
		fail(c, e)
		return
	}
	end := start.AddDate(0, 0, 7)
	through := end
	if through.After(today.AddDate(0, 0, 1)) {
		through = today.AddDate(0, 0, 1)
	}
	payload, e := aggregate(ctx, tx, p.ID, in.Week, platform.Date(through))
	if e != nil {
		fail(c, e)
		return
	}
	previous, e := aggregate(ctx, tx, p.ID, platform.Date(start.AddDate(0, 0, -7)), platform.Date(through.AddDate(0, 0, -7)))
	if e != nil {
		fail(c, e)
		return
	}
	payload["is_partial"] = source.Before(end)
	payload["previous_period"] = previous
	payload["habit_policy"] = "current_schedule_and_target"
	payload["comparison"] = comparison(payload, previous)
	selected, e := query(ctx, tx, "SELECT exercise_id FROM tracked_exercises WHERE user_id=$1 ORDER BY exercise_id LIMIT 101", p.ID)
	if e != nil {
		fail(c, e)
		return
	}
	if len(selected) > 100 {
		fail(c, invalid("At most 100 tracked exercises can be summarized"))
		return
	}
	tracked := []map[string]any{}
	seriesCount := 0
	for _, row := range selected {
		series, e := exerciseSeries(ctx, tx, p.ID, str(row, "exercise_id"), in.Week, platform.Date(through))
		if e != nil {
			fail(c, e)
			return
		}
		seriesCount += len(series["series"].([]map[string]any))
		if seriesCount > 5000 {
			fail(c, invalid("Summary exceeds 5000 workout data points"))
			return
		}
		tracked = append(tracked, series)
	}
	payload["tracked_exercises"] = tracked
	encoded, _ := json.Marshal(payload)
	if len(encoded) > 2*1024*1024 {
		fail(c, invalid("Summary exceeds 2 MiB"))
		return
	}
	out, e := one(ctx, tx, "INSERT INTO summary_snapshots(user_id,request_id,week_start,period_end_exclusive,generated_at,source_as_of,expires_at,status,payload_json) VALUES($1,$2,$3,$4,$5,$6,$7,'preview',$8) RETURNING "+summaryCols, p.ID, in.RequestID, in.Week, platform.Date(end), s.Now(), source, s.Now().Add(24*time.Hour), payload)
	if e != nil {
		var pe *pgconn.PgError
		if errors.As(e, &pe) && (pe.Code == "23505" || pe.Code == "40001") {
			_ = tx.Rollback(ctx)
			existing, readErr := one(ctx, s.Pool, "SELECT "+summaryCols+" FROM summary_snapshots WHERE user_id=$1 AND request_id=$2", p.ID, in.RequestID)
			if readErr == nil && str(existing, "week_start") == in.Week {
				if expired(existing, s.Now()) {
					fail(c, problem(410, "PREVIEW_EXPIRED", "Generate a new summary"))
				} else {
					reply(c, 201, existing)
				}
				return
			}
		}
	}
	if e == nil {
		e = audit(ctx, tx, p, p.ID, "summary.generated", "summary", str(out, "id"), in.RequestID, nil)
	}
	if e == nil {
		e = tx.Commit(ctx)
	}
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 201, out)
}
func comparison(current, previous map[string]any) map[string]any {
	ch := current["habits"].(map[string]any)
	ph := previous["habits"].(map[string]any)
	cw := current["workouts"].(map[string]any)
	pw := previous["workouts"].(map[string]any)
	var points any
	if ch["completion_rate"] != nil && ph["completion_rate"] != nil {
		points = (ch["completion_rate"].(float64) - ph["completion_rate"].(float64)) * 100
	}
	return map[string]any{"habit_rate_percentage_points": points, "workout_count_delta": integer(cw, "completed") - integer(pw, "completed"), "active_days_delta": integer(current, "active_days") - integer(previous, "active_days")}
}
func expired(m map[string]any, now time.Time) bool {
	if str(m, "status") == "expired" {
		return true
	}
	if str(m, "status") == "preview" {
		t, e := platform.ParseTime(str(m, "expires_at"))
		return e != nil || !t.After(now)
	}
	return false
}
func (s *Server) summaryGet(c *gin.Context) {
	sid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	m, e := one(c.Request.Context(), s.Pool, "SELECT "+summaryCols+" FROM summary_snapshots WHERE id=$1 AND user_id=$2", sid, principal(c).ID)
	if e != nil {
		fail(c, e)
		return
	}
	if expired(m, s.Now()) {
		fail(c, problem(410, "PREVIEW_EXPIRED", "Generate a new summary"))
		return
	}
	reply(c, 200, m)
}
func (s *Server) summarySave(c *gin.Context) {
	sid, e := id(c, "id")
	if e != nil {
		fail(c, e)
		return
	}
	var in struct{}
	if e = decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		m, e := one(ctx, tx, "SELECT "+summaryCols+" FROM summary_snapshots WHERE id=$1 AND user_id=$2 FOR UPDATE", sid, p.ID)
		if e != nil {
			return nil, e
		}
		if expired(m, s.Now()) {
			return nil, problem(410, "PREVIEW_EXPIRED", "Generate a new summary")
		}
		if str(m, "status") == "saved" {
			return m, nil
		}
		m, e = one(ctx, tx, "UPDATE summary_snapshots SET status='saved',saved_at=$3,expires_at=NULL WHERE id=$1 AND user_id=$2 RETURNING "+summaryCols, sid, p.ID, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, p.ID, "summary.saved", "summary", sid, c.GetString("request_id"), nil)
		}
		return m, e
	})
}
func (s *Server) summaryList(c *gin.Context) {
	limit, cursor, e := page(c)
	if e != nil {
		fail(c, e)
		return
	}
	if status := c.Query("status"); status != "" && status != "saved" {
		fail(c, invalid("Only saved summaries can be listed"))
		return
	}
	rows, e := query(c.Request.Context(), s.Pool, "SELECT "+summaryCols+" FROM summary_snapshots WHERE user_id=$1 AND status='saved' AND ($2='' OR (generated_at,id)<(SELECT generated_at,id FROM summary_snapshots WHERE id=NULLIF($2,'')::uuid AND user_id=$1 AND status='saved')) ORDER BY generated_at DESC,id DESC LIMIT $3", principal(c).ID, cursor, limit+1)
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, list(rows, limit))
}
