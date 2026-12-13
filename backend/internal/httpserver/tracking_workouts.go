package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
	"reflect"
	"time"
)

type workoutSetInput struct {
	Reps     *int     `json:"reps"`
	Load     *float64 `json:"load_kg"`
	Duration *int     `json:"duration_seconds"`
}
type workoutExerciseInput struct {
	ExerciseID string            `json:"exercise_id"`
	Sets       []workoutSetInput `json:"sets"`
}
type workoutInput struct {
	Expected  int64                  `json:"expected_version"`
	Started   string                 `json:"started_at"`
	Finished  string                 `json:"finished_at,omitempty"`
	Exercises []workoutExerciseInput `json:"exercises"`
}

func validSet(x workoutSetInput, kind string) bool {
	if x.Reps != nil && (*x.Reps < 1 || *x.Reps > 100000) {
		return false
	}
	if x.Load != nil && (!finite(*x.Load) || *x.Load < 0 || *x.Load > 10000) {
		return false
	}
	if x.Duration != nil && (*x.Duration < 1 || *x.Duration > 86400) {
		return false
	}
	switch kind {
	case "reps_load":
		return x.Reps != nil && x.Load != nil && x.Duration == nil
	case "reps_only":
		return x.Reps != nil && x.Load == nil && x.Duration == nil
	case "duration":
		return x.Reps == nil && x.Load == nil && x.Duration != nil
	}
	return false
}
func workoutDetail(ctx context.Context, tx DB, uid, wid string) (map[string]any, error) {
	r, e := one(ctx, tx, "SELECT * FROM workout_sessions WHERE id=$1 AND user_id=$2", wid, uid)
	if e != nil {
		return nil, e
	}
	xs, e := query(ctx, tx, "SELECT * FROM workout_exercises WHERE session_id=$1 AND user_id=$2 ORDER BY sort_order", wid, uid)
	if e != nil {
		return nil, e
	}
	for _, x := range xs {
		x["sets"], e = query(ctx, tx, "SELECT * FROM workout_sets WHERE workout_exercise_id=$1 AND user_id=$2 ORDER BY set_number", str(x, "id"), uid)
		if e != nil {
			return nil, e
		}
	}
	r["exercises"] = xs
	return r, nil
}
func existingWorkoutInput(r map[string]any) workoutInput {
	in := workoutInput{Started: str(r, "started_at"), Finished: str(r, "finished_at"), Exercises: []workoutExerciseInput{}}
	for _, x := range r["exercises"].([]map[string]any) {
		xi := workoutExerciseInput{ExerciseID: str(x, "exercise_id"), Sets: []workoutSetInput{}}
		for _, set := range x["sets"].([]map[string]any) {
			si := workoutSetInput{}
			if set["reps"] != nil {
				v := int(integer(set, "reps"))
				si.Reps = &v
			}
			if set["load_kg"] != nil {
				v := number(set, "load_kg")
				si.Load = &v
			}
			if set["duration_seconds"] != nil {
				v := int(integer(set, "duration_seconds"))
				si.Duration = &v
			}
			xi.Sets = append(xi.Sets, si)
		}
		in.Exercises = append(in.Exercises, xi)
	}
	return in
}
func sameWorkout(r map[string]any, in workoutInput) bool {
	in.Expected = 0
	if in.Exercises == nil {
		in.Exercises = []workoutExerciseInput{}
	}
	for i := range in.Exercises {
		if in.Exercises[i].Sets == nil {
			in.Exercises[i].Sets = []workoutSetInput{}
		}
	}
	return reflect.DeepEqual(existingWorkoutInput(r), in)
}
func (s *Server) putWorkout(c *gin.Context)     { s.saveWorkout(c, false) }
func (s *Server) correctWorkout(c *gin.Context) { s.saveWorkout(c, true) }
func (s *Server) saveWorkout(c *gin.Context, correction bool) {
	var in workoutInput
	in.Expected = -1
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	start, e := platform.ParseTime(in.Started)
	if e != nil || start.After(s.Now()) || len(in.Exercises) > 50 || in.Expected < 0 {
		fail(c, invalid("Invalid start time, version, or workout size"))
		return
	}
	in.Started = platform.Format(start)
	var finish time.Time
	if correction {
		finish, e = platform.ParseTime(in.Finished)
		if e != nil || finish.Before(start) || finish.After(s.Now()) || finish.Sub(start) > 24*time.Hour {
			fail(c, invalid("Invalid finish time; workouts may last at most 24 hours"))
			return
		}
		in.Finished = platform.Format(finish)
	} else if in.Finished != "" {
		fail(c, invalid("Complete a draft using the complete endpoint"))
		return
	}
	total := 0
	for _, x := range in.Exercises {
		if !platform.ValidID(x.ExerciseID) || len(x.Sets) > 100 {
			fail(c, invalid("Invalid exercise or too many sets"))
			return
		}
		total += len(x.Sets)
	}
	if total > 500 || (correction && (len(in.Exercises) == 0 || total == 0)) {
		fail(c, invalid("A workout must contain at most 500 sets; completed workouts require sets"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		wid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		found, e := query(ctx, tx, "SELECT id FROM workout_sessions WHERE id=$1 AND user_id=$2", wid, p.ID)
		if e != nil {
			return nil, e
		}
		var old map[string]any
		existing := map[string]map[string]any{}
		if len(found) > 0 {
			old, e = workoutDetail(ctx, tx, p.ID, wid)
			if e != nil {
				return nil, e
			}
			if (correction && str(old, "status") != "completed") || (!correction && str(old, "status") != "draft") {
				return nil, conflict
			}
			if correction {
				if e = s.editableDate(str(old, "local_date")); e != nil {
					return nil, e
				}
				if e = s.editableDate(platform.Date(finish)); e != nil {
					return nil, e
				}
			}
			if in.Expected != integer(old, "version") {
				if in.Expected == integer(old, "version")-1 && sameWorkout(old, in) {
					return old, nil
				}
				return nil, conflict
			}
			for _, x := range old["exercises"].([]map[string]any) {
				existing[str(x, "exercise_id")] = x
			}
		} else {
			if correction {
				return nil, notFound
			}
			var taken bool
			if e = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM workout_sessions WHERE id=$1)", wid).Scan(&taken); e != nil {
				return nil, e
			}
			if taken {
				return nil, notFound
			}
			if in.Expected != 0 {
				return nil, conflict
			}
		}
		snapshots := make([]map[string]any, len(in.Exercises))
		for i, x := range in.Exercises {
			catalog, e := one(ctx, tx, "SELECT id,name,tracking_type,status FROM exercises WHERE id=$1 FOR UPDATE", x.ExerciseID)
			if e != nil {
				return nil, e
			}
			prior := existing[x.ExerciseID]
			if str(catalog, "status") != "published" && prior == nil {
				return nil, invalid("Only published exercises can be added")
			}
			snap := map[string]any{"name_snapshot": catalog["name"], "tracking_type_snapshot": catalog["tracking_type"]}
			if prior != nil {
				snap["name_snapshot"] = prior["name_snapshot"]
				snap["tracking_type_snapshot"] = prior["tracking_type_snapshot"]
			}
			for _, set := range x.Sets {
				if !validSet(set, str(snap, "tracking_type_snapshot")) {
					return nil, invalid("Set fields do not match exercise tracking type")
				}
			}
			if correction && len(x.Sets) == 0 {
				return nil, invalid("Each completed exercise requires a set")
			}
			snapshots[i] = snap
		}
		if old == nil {
			_, e = tx.Exec(ctx, "INSERT INTO workout_sessions(id,user_id,started_at,created_at,updated_at) VALUES($1,$2,$3,$4,$4)", wid, p.ID, start, s.Now())
		} else if correction {
			_, e = tx.Exec(ctx, "UPDATE workout_sessions SET started_at=$3,finished_at=$4,local_date=$5::date,duration_seconds=$6,version=version+1,updated_at=$7 WHERE id=$1 AND user_id=$2", wid, p.ID, start, finish, platform.Date(finish), int64(finish.Sub(start).Seconds()), s.Now())
		} else {
			_, e = tx.Exec(ctx, "UPDATE workout_sessions SET started_at=$3,version=version+1,updated_at=$4 WHERE id=$1 AND user_id=$2", wid, p.ID, start, s.Now())
		}
		if e != nil {
			return nil, e
		}
		if _, e = tx.Exec(ctx, "DELETE FROM workout_exercises WHERE session_id=$1 AND user_id=$2", wid, p.ID); e != nil {
			return nil, e
		}
		for i, x := range in.Exercises {
			if _, e = tx.Exec(ctx, "UPDATE exercises SET first_used_at=COALESCE(first_used_at,$2) WHERE id=$1", x.ExerciseID, s.Now()); e != nil {
				return nil, e
			}
			xe, e := one(ctx, tx, "INSERT INTO workout_exercises(session_id,user_id,exercise_id,name_snapshot,tracking_type_snapshot,sort_order) VALUES($1,$2,$3,$4,$5,$6) RETURNING id", wid, p.ID, x.ExerciseID, snapshots[i]["name_snapshot"], snapshots[i]["tracking_type_snapshot"], i)
			if e != nil {
				return nil, e
			}
			for j, set := range x.Sets {
				if _, e = tx.Exec(ctx, "INSERT INTO workout_sets(workout_exercise_id,user_id,set_number,reps,load_kg,duration_seconds) VALUES($1,$2,$3,$4,$5,$6)", str(xe, "id"), p.ID, j+1, set.Reps, set.Load, set.Duration); e != nil {
					return nil, e
				}
			}
		}
		event := "workout.draft_updated"
		if correction {
			event = "workout.corrected"
		}
		if e = trackingAudit(ctx, tx, p, c, event, "workout", wid, "started_at", "exercises", "sets"); e != nil {
			return nil, e
		}
		return workoutDetail(ctx, tx, p.ID, wid)
	})
}
func (s *Server) workout(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		wid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		return workoutDetail(ctx, tx, p.ID, wid)
	})
}
func (s *Server) workouts(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		from, to, e := s.dateRange(c)
		if e != nil {
			return nil, e
		}
		status := c.Query("status")
		if status == "" {
			status = "completed"
		}
		if status != "completed" && status != "draft" && status != "discarded" {
			return nil, invalid("Invalid workout status")
		}
		r, e := query(ctx, tx, "SELECT * FROM workout_sessions WHERE user_id=$1 AND status=$2 AND COALESCE(local_date,(started_at AT TIME ZONE 'Asia/Kolkata')::date)>=$3::date AND COALESCE(local_date,(started_at AT TIME ZONE 'Asia/Kolkata')::date)<$4::date AND ($5='' OR id>NULLIF($5,'')::uuid) ORDER BY id LIMIT $6", p.ID, status, from, to, cur, n+1)
		return list(r, n), e
	})
}
func (s *Server) completeWorkout(c *gin.Context) {
	var in struct {
		Expected int64  `json:"expected_version"`
		Finished string `json:"finished_at"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	finish, e := platform.ParseTime(in.Finished)
	if e != nil || finish.After(s.Now()) {
		fail(c, invalid("Invalid finish timestamp"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		wid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := workoutDetail(ctx, tx, p.ID, wid)
		if e != nil {
			return nil, e
		}
		if str(r, "status") == "completed" {
			if str(r, "finished_at") == platform.Format(finish) && (in.Expected == integer(r, "version")-1 || in.Expected == integer(r, "version")) {
				return r, nil
			}
			return nil, conflict
		}
		if str(r, "status") != "draft" || integer(r, "version") != in.Expected {
			return nil, conflict
		}
		start, e := platform.ParseTime(str(r, "started_at"))
		if e != nil {
			return nil, e
		}
		if finish.Before(start) || finish.Sub(start) > 24*time.Hour {
			return nil, invalid("Invalid workout duration")
		}
		if e = s.editableDate(platform.Date(finish)); e != nil {
			return nil, e
		}
		exs := r["exercises"].([]map[string]any)
		if len(exs) == 0 {
			return nil, invalid("Add exercise sets before completing")
		}
		for _, x := range exs {
			if len(x["sets"].([]map[string]any)) == 0 {
				return nil, invalid("Every exercise requires at least one set")
			}
		}
		_, e = tx.Exec(ctx, "UPDATE workout_sessions SET status='completed',finished_at=$3,local_date=$4::date,duration_seconds=$5,version=version+1,updated_at=$6 WHERE id=$1 AND user_id=$2", wid, p.ID, finish, platform.Date(finish), int64(finish.Sub(start).Seconds()), s.Now())
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "workout.completed", "workout", wid, "status", "finished_at")
		}
		if e != nil {
			return nil, e
		}
		return workoutDetail(ctx, tx, p.ID, wid)
	})
}
func (s *Server) discardWorkout(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		wid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := workoutDetail(ctx, tx, p.ID, wid)
		if e != nil {
			return nil, e
		}
		if str(r, "status") == "discarded" {
			return r, nil
		}
		if str(r, "status") != "draft" || integer(r, "version") != v {
			return nil, conflict
		}
		_, e = tx.Exec(ctx, "UPDATE workout_sessions SET status='discarded',version=version+1,updated_at=$3 WHERE id=$1 AND user_id=$2", wid, p.ID, s.Now())
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "workout.discarded", "workout", wid, "status")
		}
		if e != nil {
			return nil, e
		}
		return workoutDetail(ctx, tx, p.ID, wid)
	})
}
func (s *Server) deleteWorkout(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	s.run(c, 204, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		wid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM workout_sessions WHERE id=$1 AND user_id=$2", wid, p.ID)
		if e != nil {
			return nil, e
		}
		if integer(r, "version") != v {
			return nil, conflict
		}
		date := str(r, "local_date")
		if date == "" {
			ts, e := platform.ParseTime(str(r, "started_at"))
			if e != nil {
				return nil, e
			}
			date = platform.Date(ts)
		}
		if e = s.editableDate(date); e != nil {
			return nil, e
		}
		_, e = tx.Exec(ctx, "DELETE FROM workout_sessions WHERE id=$1 AND user_id=$2", wid, p.ID)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "workout.deleted", "workout", wid, "status")
		}
		return nil, e
	})
}
