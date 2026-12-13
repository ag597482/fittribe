package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
	"math"
	"strings"
	"time"
)

func init() {
	modules = append(modules, func(s *Server, u, a *gin.RouterGroup) {
		u.GET("/habits", s.habits)
		u.POST("/habits", s.createHabit)
		u.GET("/habits/:id", s.getHabit)
		u.PATCH("/habits/:id", s.patchHabit)
		u.POST("/habits/:id/archive", s.archiveHabit)
		u.GET("/habits/:id/logs", s.habitLogs)
		u.PUT("/habits/:id/logs/:date", s.putHabitLog)
		u.DELETE("/habits/:id/logs/:date", s.deleteHabitLog)
		u.GET("/reminders", s.reminders)
		u.POST("/reminders", s.createReminder)
		u.PATCH("/reminders/:id", s.patchReminder)
		u.DELETE("/reminders/:id", s.deleteReminder)
		u.GET("/exercises", s.exercises)
		u.GET("/exercises/:id", s.exercise)
		a.GET("/exercises", s.exercises)
		a.GET("/exercises/:id", s.exercise)
		a.POST("/exercises", s.createExercise)
		a.PATCH("/exercises/:id", s.patchExercise)
		a.POST("/exercises/:id/publish", s.transitionExercise)
		a.POST("/exercises/:id/archive", s.transitionExercise)
		u.GET("/me/tracked-exercises", s.trackedExercises)
		u.PUT("/me/tracked-exercises/:id", s.selectExercise)
		u.DELETE("/me/tracked-exercises/:id", s.unselectExercise)
		u.PUT("/workouts/:id", s.putWorkout)
		u.GET("/workouts", s.workouts)
		u.GET("/workouts/:id", s.workout)
		u.POST("/workouts/:id/complete", s.completeWorkout)
		u.POST("/workouts/:id/discard", s.discardWorkout)
		u.PUT("/workouts/:id/correction", s.correctWorkout)
		u.DELETE("/workouts/:id", s.deleteWorkout)
		u.GET("/measurements", s.measurements)
		u.PUT("/measurements/weight_kg/:date", s.putMeasurement)
		u.DELETE("/measurements/weight_kg/:date", s.deleteMeasurement)
		u.GET("/today", s.today)
	})
}
func trackingAudit(ctx context.Context, tx DB, p Principal, c *gin.Context, event, entity, entityID string, fields ...string) error {
	owner := p.ID
	if p.Kind == "admin" {
		owner = ""
	}
	return audit(ctx, tx, p, owner, event, entity, entityID, c.GetString("request_id"), map[string]any{"changed_fields": fields})
}
func validText(v string, max int) bool { return len(strings.TrimSpace(v)) > 0 && len(v) <= max }
func finite(v float64) bool            { return !math.IsNaN(v) && !math.IsInf(v, 0) }
func validDays(v []int16) bool {
	if len(v) < 1 || len(v) > 7 {
		return false
	}
	seen := map[int16]bool{}
	for _, x := range v {
		if x < 0 || x > 6 || seen[x] {
			return false
		}
		seen[x] = true
	}
	return true
}
func ownedHabit(ctx context.Context, tx DB, p Principal, c *gin.Context) (map[string]any, error) {
	v, e := id(c, "id")
	if e != nil {
		return nil, e
	}
	return one(ctx, tx, "SELECT * FROM habits WHERE id=$1 AND user_id=$2", v, p.ID)
}
func (s *Server) habits(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		rows, e := query(ctx, tx, "SELECT * FROM habits WHERE user_id=$1 AND ($2='' OR id>NULLIF($2,'')::uuid) ORDER BY id LIMIT $3", p.ID, cur, n+1)
		if e == nil {
			for _, h := range rows {
				if e = s.addStreak(ctx, tx, h); e != nil {
					return nil, e
				}
			}
		}
		return list(rows, n), e
	})
}
func (s *Server) getHabit(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		h, e := ownedHabit(ctx, tx, p, c)
		if e == nil {
			e = s.addStreak(ctx, tx, h)
		}
		return h, e
	})
}
func (s *Server) createHabit(c *gin.Context) {
	var in struct {
		Name     string  `json:"name"`
		Kind     string  `json:"kind"`
		Unit     string  `json:"unit"`
		Target   float64 `json:"target_value"`
		Weekdays []int16 `json:"weekdays"`
		Start    string  `json:"start_date"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if _, e := platform.ParseDate(in.Start); e != nil || !validText(in.Name, 150) || len(in.Unit) > 40 || in.Target <= 0 || in.Target > 999999999 || !finite(in.Target) || !validDays(in.Weekdays) || (in.Kind != "count" && in.Kind != "binary") || (in.Kind == "binary" && in.Target != 1) {
		fail(c, invalid("Invalid habit fields"))
		return
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		h, e := one(ctx, tx, "INSERT INTO habits(user_id,name,kind,unit,target_value,weekdays,start_date) VALUES($1,$2,$3,$4,$5,$6,$7::date) RETURNING *", p.ID, strings.TrimSpace(in.Name), in.Kind, in.Unit, in.Target, in.Weekdays, in.Start)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "habit.created", "habit", str(h, "id"), "name", "kind", "unit", "target_value", "weekdays", "start_date")
		}
		return h, e
	})
}
func (s *Server) patchHabit(c *gin.Context) {
	var in struct {
		Expected int64    `json:"expected_version"`
		Name     *string  `json:"name"`
		Target   *float64 `json:"target_value"`
		Weekdays *[]int16 `json:"weekdays"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		h, e := ownedHabit(ctx, tx, p, c)
		if e != nil {
			return nil, e
		}
		if in.Expected != integer(h, "version") || h["archived_from_date"] != nil {
			return nil, conflict
		}
		fields := []string{}
		name := str(h, "name")
		target := number(h, "target_value")
		days := h["weekdays"]
		if in.Name != nil {
			name = strings.TrimSpace(*in.Name)
			fields = append(fields, "name")
		}
		if in.Target != nil {
			target = *in.Target
			fields = append(fields, "target_value")
		}
		if in.Weekdays != nil {
			if !validDays(*in.Weekdays) {
				return nil, invalid("Invalid weekdays")
			}
			days = *in.Weekdays
			fields = append(fields, "weekdays")
		}
		if len(fields) == 0 || !validText(name, 150) || !finite(target) || target <= 0 || target > 999999999 || (str(h, "kind") == "binary" && target != 1) {
			return nil, invalid("Invalid habit fields")
		}
		h, e = one(ctx, tx, "UPDATE habits SET name=$3,target_value=$4,weekdays=$5,version=version+1,updated_at=$6 WHERE id=$1 AND user_id=$2 RETURNING *", str(h, "id"), p.ID, name, target, days, s.Now())
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "habit.updated", "habit", str(h, "id"), fields...)
		}
		return h, e
	})
}
func (s *Server) archiveHabit(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		h, e := ownedHabit(ctx, tx, p, c)
		if e != nil {
			return nil, e
		}
		if h["archived_from_date"] != nil {
			return h, nil
		}
		if v != integer(h, "version") {
			return nil, conflict
		}
		date := platform.Date(s.Now().AddDate(0, 0, 1))
		if str(h, "start_date") > date {
			date = str(h, "start_date")
		}
		h, e = one(ctx, tx, "UPDATE habits SET archived_from_date=$3::date,version=version+1,updated_at=$4 WHERE id=$1 AND user_id=$2 RETURNING *", str(h, "id"), p.ID, date, s.Now())
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "habit.archived", "habit", str(h, "id"), "archived_from_date")
		}
		return h, e
	})
}

const logStateSQL = "SELECT l.*, (l.local_date>=h.start_date AND (h.archived_from_date IS NULL OR l.local_date<h.archived_from_date) AND extract(dow from l.local_date)::smallint=ANY(h.weekdays)) AS scheduled, (l.value>=h.target_value) AS completed FROM habit_logs l JOIN habits h ON h.id=l.habit_id "

func (s *Server) habitLogs(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		h, e := ownedHabit(ctx, tx, p, c)
		if e != nil {
			return nil, e
		}
		from, to, e := s.dateRange(c)
		if e != nil {
			return nil, e
		}
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		rows, e := query(ctx, tx, logStateSQL+"WHERE l.user_id=$1 AND l.habit_id=$2 AND l.local_date>=$3::date AND l.local_date<$4::date AND ($5='' OR l.id>NULLIF($5,'')::uuid) ORDER BY l.id LIMIT $6", p.ID, str(h, "id"), from, to, cur, n+1)
		return list(rows, n), e
	})
}
func habitDateAllowed(h map[string]any, date string) bool {
	return date >= str(h, "start_date") && (h["archived_from_date"] == nil || date < str(h, "archived_from_date"))
}
func (s *Server) putHabitLog(c *gin.Context) {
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
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		h, e := ownedHabit(ctx, tx, p, c)
		if e != nil {
			return nil, e
		}
		if in.Expected < 0 || !habitDateAllowed(h, date) || !finite(in.Value) || in.Value < 0 || in.Value > 999999999 || (str(h, "kind") == "binary" && in.Value != 0 && in.Value != 1) {
			return nil, invalid("Invalid habit total or date")
		}
		rows, e := query(ctx, tx, "SELECT * FROM habit_logs WHERE habit_id=$1 AND user_id=$2 AND local_date=$3::date", str(h, "id"), p.ID, date)
		if e != nil {
			return nil, e
		}
		var row map[string]any
		if len(rows) == 0 {
			if in.Expected != 0 {
				return nil, conflict
			}
			row, e = one(ctx, tx, "INSERT INTO habit_logs(habit_id,user_id,local_date,value,recorded_at) VALUES($1,$2,$3::date,$4,$5) RETURNING *", str(h, "id"), p.ID, date, in.Value, s.Now())
		} else {
			row = rows[0]
			if in.Expected != integer(row, "version") {
				if in.Expected == integer(row, "version")-1 && number(row, "value") == in.Value {
					return row, nil
				}
				return nil, conflict
			}
			row, e = one(ctx, tx, "UPDATE habit_logs SET value=$3,version=version+1,recorded_at=$4 WHERE id=$1 AND user_id=$2 RETURNING *", str(row, "id"), p.ID, in.Value, s.Now())
		}
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "habit_log.updated", "habit_log", str(row, "id"), "value")
		}
		return row, e
	})
}
func (s *Server) deleteHabitLog(c *gin.Context) {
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
		h, e := ownedHabit(ctx, tx, p, c)
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM habit_logs WHERE habit_id=$1 AND user_id=$2 AND local_date=$3::date", str(h, "id"), p.ID, date)
		if e != nil {
			return nil, e
		}
		if integer(r, "version") != v {
			return nil, conflict
		}
		_, e = tx.Exec(ctx, "DELETE FROM habit_logs WHERE id=$1 AND user_id=$2", str(r, "id"), p.ID)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "habit_log.deleted", "habit_log", str(r, "id"), "value")
		}
		return nil, e
	})
}
func (s *Server) reminders(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		r, e := query(ctx, tx, "SELECT r.*,h.weekdays,h.archived_from_date,'Asia/Kolkata' AS timezone FROM reminders r JOIN habits h ON h.id=r.habit_id WHERE r.user_id=$1 AND ($2='' OR r.id>NULLIF($2,'')::uuid) ORDER BY r.id LIMIT $3", p.ID, cur, n+1)
		return list(r, n), e
	})
}
func localTime(v string) bool {
	t, e := time.Parse("15:04:05", v)
	return e == nil && t.Format("15:04:05") == v
}
func (s *Server) createReminder(c *gin.Context) {
	var in struct {
		Habit    string `json:"habit_id"`
		Time     string `json:"local_time"`
		Enabled  *bool  `json:"enabled"`
		Timezone string `json:"timezone"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if !platform.ValidID(in.Habit) || !localTime(in.Time) || (in.Timezone != "" && in.Timezone != "Asia/Kolkata") {
		fail(c, invalid("Invalid reminder"))
		return
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		if _, e := one(ctx, tx, "SELECT id FROM habits WHERE id=$1 AND user_id=$2", in.Habit, p.ID); e != nil {
			return nil, e
		}
		enabled := true
		if in.Enabled != nil {
			enabled = *in.Enabled
		}
		r, e := one(ctx, tx, "INSERT INTO reminders(user_id,habit_id,local_time,enabled) VALUES($1,$2,$3::time,$4) RETURNING *", p.ID, in.Habit, in.Time, enabled)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "reminder.created", "reminder", str(r, "id"), "local_time", "enabled")
		}
		return r, e
	})
}
func (s *Server) patchReminder(c *gin.Context) {
	var in struct {
		Expected int64   `json:"expected_version"`
		Time     *string `json:"local_time"`
		Enabled  *bool   `json:"enabled"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		rid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM reminders WHERE id=$1 AND user_id=$2", rid, p.ID)
		if e != nil {
			return nil, e
		}
		if in.Expected != integer(r, "version") {
			return nil, conflict
		}
		tm := str(r, "local_time")
		en := boolean(r, "enabled")
		fields := []string{}
		if in.Time != nil {
			tm = *in.Time
			fields = append(fields, "local_time")
		}
		if in.Enabled != nil {
			en = *in.Enabled
			fields = append(fields, "enabled")
		}
		if !localTime(tm) || len(fields) == 0 {
			return nil, invalid("Invalid reminder")
		}
		r, e = one(ctx, tx, "UPDATE reminders SET local_time=$3::time,enabled=$4,version=version+1 WHERE id=$1 AND user_id=$2 RETURNING *", rid, p.ID, tm, en)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "reminder.updated", "reminder", rid, fields...)
		}
		return r, e
	})
}
func (s *Server) deleteReminder(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	s.run(c, 204, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		rid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM reminders WHERE id=$1 AND user_id=$2", rid, p.ID)
		if e != nil {
			return nil, e
		}
		if integer(r, "version") != v {
			return nil, conflict
		}
		_, e = tx.Exec(ctx, "DELETE FROM reminders WHERE id=$1 AND user_id=$2", rid, p.ID)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "reminder.deleted", "reminder", rid, "enabled")
		}
		return nil, e
	})
}
