package httpserver

import (
	"context"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"strings"
)

const publicExerciseColumns = "id,name,instructions,difficulty,tracking_type,muscle_codes,equipment_codes,status,illustration_key,published_media_asset_id,version,created_at,updated_at"

func (s *Server) exercises(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		search := c.Query("q")
		if len(search) > 150 {
			return nil, invalid("Search is too long")
		}
		status := c.Query("status")
		if p.Kind != "admin" {
			status = "published"
		}
		cols := publicExerciseColumns
		if p.Kind == "admin" {
			cols = "*"
		}
		r, e := query(ctx, tx, "SELECT "+cols+" FROM exercises WHERE ($1='' OR status=$1) AND ($2='' OR name ILIKE '%'||$2||'%') AND ($3='' OR difficulty=$3) AND ($4='' OR $4=ANY(muscle_codes)) AND ($5='' OR $5=ANY(equipment_codes)) AND ($6='' OR id>NULLIF($6,'')::uuid) ORDER BY id LIMIT $7", status, search, c.Query("difficulty"), c.Query("muscle"), c.Query("equipment"), cur, n+1)
		for _, row := range r {
			s.decorateMedia(row)
			if p.Kind == "admin" {
				if asset := str(row, "pending_media_asset_id"); asset != "" {
					row["pending_media_url"] = s.mediaURL(asset, "admin")
				}
			}
		}
		return list(r, n), e
	})
}
func (s *Server) exercise(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		if p.Kind == "admin" {
			row, err := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1", eid)
			s.decorateMedia(row)
			if row != nil {
				if asset := str(row, "pending_media_asset_id"); asset != "" {
					row["pending_media_url"] = s.mediaURL(asset, "admin")
				}
			}
			return row, err
		}
		row, err := one(ctx, tx, "SELECT "+publicExerciseColumns+" FROM exercises WHERE id=$1 AND status='published'", eid)
		s.decorateMedia(row)
		return row, err
	})
}
func validCodes(a []string) bool {
	if len(a) > 30 {
		return false
	}
	seen := map[string]bool{}
	for _, x := range a {
		if !validText(x, 50) || seen[x] {
			return false
		}
		seen[x] = true
		for _, r := range x {
			if !(r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '_' || r == '-') {
				return false
			}
		}
	}
	return true
}
func validExercise(name, instructions, difficulty, kind string) bool {
	return validText(name, 150) && len(instructions) <= 20000 && (difficulty == "beginner" || difficulty == "intermediate" || difficulty == "advanced") && (kind == "reps_load" || kind == "reps_only" || kind == "duration")
}
func (s *Server) createExercise(c *gin.Context) {
	var in struct {
		Name         string   `json:"name"`
		Instructions string   `json:"instructions"`
		Difficulty   string   `json:"difficulty"`
		Type         string   `json:"tracking_type"`
		Muscles      []string `json:"muscle_codes"`
		Equipment    []string `json:"equipment_codes"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if !validExercise(in.Name, in.Instructions, in.Difficulty, in.Type) || !validCodes(in.Muscles) || !validCodes(in.Equipment) {
		fail(c, invalid("Invalid exercise fields"))
		return
	}
	if in.Muscles == nil {
		in.Muscles = []string{}
	}
	if in.Equipment == nil {
		in.Equipment = []string{}
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		r, e := one(ctx, tx, "INSERT INTO exercises(name,instructions,difficulty,tracking_type,muscle_codes,equipment_codes) VALUES($1,$2,$3,$4,$5,$6) RETURNING *", strings.TrimSpace(in.Name), in.Instructions, in.Difficulty, in.Type, in.Muscles, in.Equipment)
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "exercise.created", "exercise", str(r, "id"), "name", "instructions", "difficulty", "tracking_type", "muscle_codes", "equipment_codes")
		}
		return r, e
	})
}
func (s *Server) patchExercise(c *gin.Context) {
	var in struct {
		Expected     int64     `json:"expected_version"`
		Name         *string   `json:"name"`
		Instructions *string   `json:"instructions"`
		Difficulty   *string   `json:"difficulty"`
		Type         *string   `json:"tracking_type"`
		Muscles      *[]string `json:"muscle_codes"`
		Equipment    *[]string `json:"equipment_codes"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", eid)
		if e != nil {
			return nil, e
		}
		if in.Expected != integer(r, "version") || str(r, "status") == "archived" {
			return nil, conflict
		}
		originalType := str(r, "tracking_type")
		fields := []string{}
		for _, f := range []struct {
			key   string
			value *string
		}{{"name", in.Name}, {"instructions", in.Instructions}, {"difficulty", in.Difficulty}, {"tracking_type", in.Type}} {
			if f.value != nil {
				r[f.key] = *f.value
				fields = append(fields, f.key)
			}
		}
		if in.Muscles != nil {
			if !validCodes(*in.Muscles) {
				return nil, invalid("Invalid muscle codes")
			}
			r["muscle_codes"] = *in.Muscles
			fields = append(fields, "muscle_codes")
		}
		if in.Equipment != nil {
			if !validCodes(*in.Equipment) {
				return nil, invalid("Invalid equipment codes")
			}
			r["equipment_codes"] = *in.Equipment
			fields = append(fields, "equipment_codes")
		}
		if len(fields) == 0 || !validExercise(str(r, "name"), str(r, "instructions"), str(r, "difficulty"), str(r, "tracking_type")) {
			return nil, invalid("Invalid exercise fields")
		}
		if in.Type != nil && *in.Type != originalType {
			if r["first_used_at"] != nil {
				return nil, conflict
			}
			var used bool
			e = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM workout_exercises WHERE exercise_id=$1 AND tracking_type_snapshot<>$2)", eid, *in.Type).Scan(&used)
			if e != nil {
				return nil, e
			}
			if used {
				return nil, conflict
			}
		}
		r, e = one(ctx, tx, "UPDATE exercises SET name=$2,instructions=$3,difficulty=$4,tracking_type=$5,muscle_codes=$6,equipment_codes=$7,version=version+1,updated_at=$8 WHERE id=$1 RETURNING *", eid, strings.TrimSpace(str(r, "name")), str(r, "instructions"), str(r, "difficulty"), str(r, "tracking_type"), r["muscle_codes"], r["equipment_codes"], s.Now())
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "exercise.updated", "exercise", eid, fields...)
		}
		return r, e
	})
}
func (s *Server) transitionExercise(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	status := "published"
	event := "exercise.published"
	if strings.HasSuffix(c.FullPath(), "/archive") {
		status = "archived"
		event = "exercise.archived"
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", eid)
		if e != nil {
			return nil, e
		}
		if str(r, "status") == status && r["pending_media_asset_id"] == nil {
			if v != integer(r, "version") && v != integer(r, "version")-1 {
				return nil, conflict
			}
			return r, nil
		}
		if integer(r, "version") != v || str(r, "status") == "archived" {
			return nil, conflict
		}
		if status == "published" {
			if !validText(str(r, "instructions"), 20000) {
				return nil, invalid("Instructions are required before publishing")
			}
			if r["pending_media_asset_id"] != nil {
				if _, e = one(ctx, tx, "SELECT id FROM media_assets WHERE id=$1 AND exercise_id=$2 AND state='approved'", r["pending_media_asset_id"], eid); e != nil {
					return nil, invalid("Pending media must be approved")
				}
			}
			r, e = one(ctx, tx, "UPDATE exercises SET status=$2,published_media_asset_id=COALESCE(pending_media_asset_id,published_media_asset_id),pending_media_asset_id=NULL,version=version+1,updated_at=$3 WHERE id=$1 RETURNING *", eid, status, s.Now())
		} else {
			r, e = one(ctx, tx, "UPDATE exercises SET status=$2,version=version+1,updated_at=$3 WHERE id=$1 RETURNING *", eid, status, s.Now())
		}
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, event, "exercise", eid, "status", "published_media_asset_id")
		}
		return r, e
	})
}
func (s *Server) trackedExercises(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		r, e := query(ctx, tx, "SELECT e.id,e.id AS exercise_id,e.name,e.tracking_type,e.status,e.published_media_asset_id,t.selected_at FROM tracked_exercises t JOIN exercises e ON e.id=t.exercise_id WHERE t.user_id=$1 AND ($2='' OR e.id>NULLIF($2,'')::uuid) ORDER BY e.id LIMIT $3", p.ID, cur, n+1)
		for _, row := range r {
			s.decorateMedia(row)
			if p.Kind == "admin" {
				if asset := str(row, "pending_media_asset_id"); asset != "" {
					row["pending_media_url"] = s.mediaURL(asset, "admin")
				}
			}
		}
		return list(r, n), e
	})
}
func (s *Server) selectExercise(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := query(ctx, tx, "SELECT exercise_id,selected_at FROM tracked_exercises WHERE user_id=$1 AND exercise_id=$2", p.ID, eid)
		if e != nil {
			return nil, e
		}
		if len(r) > 0 {
			return r[0], nil
		}
		var selectionCount int
		if e = tx.QueryRow(ctx, "SELECT count(*) FROM tracked_exercises WHERE user_id=$1", p.ID).Scan(&selectionCount); e != nil {
			return nil, e
		}
		if selectionCount >= 100 {
			return nil, invalid("At most 100 tracked exercises are allowed")
		}
		if _, e = one(ctx, tx, "SELECT id FROM exercises WHERE id=$1 AND status='published' FOR SHARE", eid); e != nil {
			return nil, e
		}
		row, e := one(ctx, tx, "INSERT INTO tracked_exercises(user_id,exercise_id,selected_at) VALUES($1,$2,$3) RETURNING exercise_id,selected_at", p.ID, eid, s.Now())
		if e == nil {
			e = trackingAudit(ctx, tx, p, c, "tracked_exercise.selected", "exercise", eid, "selected")
		}
		return row, e
	})
}
func (s *Server) unselectExercise(c *gin.Context) {
	s.run(c, 204, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		tag, e := tx.Exec(ctx, "DELETE FROM tracked_exercises WHERE user_id=$1 AND exercise_id=$2", p.ID, eid)
		if e == nil && tag.RowsAffected() > 0 {
			e = trackingAudit(ctx, tx, p, c, "tracked_exercise.removed", "exercise", eid, "selected")
		}
		return nil, e
	})
}
