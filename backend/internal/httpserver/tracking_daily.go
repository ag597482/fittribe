package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
)

func (s *Server) measurements(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		from, to, e := s.dateRange(c)
		if e != nil {
			return nil, e
		}
		r, e := query(ctx, tx, "SELECT * FROM measurements WHERE user_id=$1 AND local_date>=$2::date AND local_date<$3::date AND ($4='' OR id>NULLIF($4,'')::uuid) ORDER BY id LIMIT $5", p.ID, from, to, cur, n+1)
		return list(r, n), e
	})
}
func (s *Server) putMeasurement(c *gin.Context) {
	var in struct {
		Expected int64   `json:"expected_version"`
		Value    float64 `json:"value"`
	}
	in.Expected = -1
	in.Value = -1
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	date := c.Param("date")
	if e := s.editableDate(date); e != nil {
		fail(c, e)
		return
	}
	if in.Expected < 0 || !finite(in.Value) || in.Value <= 0 || in.Value > 1000 {
		fail(c, invalid("Weight must be positive and at most 1000 kg"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		rows, e := query(ctx, tx, "SELECT * FROM measurements WHERE user_id=$1 AND metric='weight_kg' AND local_date=$2::date", p.ID, date)
		if e != nil {
			return nil, e
		}
		var r map[string]any
		if len(rows) == 0 {
			if in.Expected != 0 {
				return nil, conflict
			}
			r, e = one(ctx, tx, "INSERT INTO measurements(user_id,metric,local_date,value) VALUES($1,'weight_kg',$2::date,$3) RETURNING *", p.ID, date, in.Value)
		} else {
			r = rows[0]
			if integer(r, "version") != in.Expected {
				if integer(r, "version") == in.Expected+1 && number(r, "value") == in.Value {
					return r, nil
				}
				return nil, conflict
			}
			r, e = one(ctx, tx, "UPDATE measurements SET value=$3,version=version+1 WHERE id=$1 AND user_id=$2 RETURNING *", str(r, "id"), p.ID, in.Value)
		}
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "measurement.updated", "measurement", str(r, "id"), "value")
		}
		return r, e
	})
}
func (s *Server) deleteMeasurement(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	date := c.Param("date")
	if e = s.editableDate(date); e != nil {
		fail(c, e)
		return
	}
	s.run(c, 204, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		r, e := one(ctx, tx, "SELECT * FROM measurements WHERE user_id=$1 AND metric='weight_kg' AND local_date=$2::date", p.ID, date)
		if e != nil {
			return nil, e
		}
		if integer(r, "version") != v {
			return nil, conflict
		}
		_, e = tx.Exec(ctx, "DELETE FROM measurements WHERE id=$1 AND user_id=$2", str(r, "id"), p.ID)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "measurement.deleted", "measurement", str(r, "id"), "value")
		}
		return nil, e
	})
}
func (s *Server) today(c *gin.Context) {
	date := c.Query("date")
	if date == "" {
		date = platform.Date(s.Now())
	}
	day, e := platform.ParseDate(date)
	if e != nil {
		fail(c, invalid("Invalid date"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		habits, e := query(ctx, tx, "SELECT h.*,l.id AS log_id,l.value AS logged_value,l.version AS log_version,COALESCE(l.value>=h.target_value,false) AS completed FROM habits h LEFT JOIN habit_logs l ON l.habit_id=h.id AND l.local_date=$2::date WHERE h.user_id=$1 AND h.start_date<=$2::date AND (h.archived_from_date IS NULL OR h.archived_from_date>$2::date) AND extract(dow from $2::date)::smallint=ANY(h.weekdays) ORDER BY h.id", p.ID, date)
		if e != nil {
			return nil, e
		}
		completed := 0
		for _, h := range habits {
			if e = s.addStreak(ctx, tx, h); e != nil {
				return nil, e
			}
			if boolean(h, "completed") {
				completed++
			}
		}
		drafts, e := query(ctx, tx, "SELECT id,started_at,updated_at,version FROM workout_sessions WHERE user_id=$1 AND status='draft' ORDER BY updated_at DESC,id DESC LIMIT 1", p.ID)
		if e != nil {
			return nil, e
		}
		summaries, e := query(ctx, tx, "SELECT id,week_start,period_end_exclusive,generated_at,saved_at FROM summary_snapshots WHERE user_id=$1 AND status='saved' ORDER BY generated_at DESC,id DESC LIMIT 1", p.ID)
		if e != nil {
			return nil, e
		}
		workouts, e := one(ctx, tx, "SELECT count(*) AS completed,COALESCE(sum(duration_seconds),0)::bigint AS duration_seconds FROM workout_sessions WHERE user_id=$1 AND status='completed' AND local_date=$2::date", p.ID, date)
		if e != nil {
			return nil, e
		}
		var draft, summary any
		if len(drafts) > 0 {
			draft = drafts[0]
		}
		if len(summaries) > 0 {
			summary = summaries[0]
		}
		recent, e := aggregate(ctx, tx, p.ID, platform.Date(day.AddDate(0, 0, -6)), platform.Date(day.AddDate(0, 0, 1)))
		if e != nil {
			return nil, e
		}
		return map[string]any{"date": date, "timezone": "Asia/Kolkata", "habits": habits, "habit_totals": map[string]any{"scheduled": len(habits), "completed": completed}, "workouts": workouts, "draft_workout": draft, "latest_saved_summary": summary, "recent_progress": recent}, nil
	})
}
