package httpserver

import (
	"context"
	"encoding/json"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"inhealth/internal/platform"
)

const generationColumns = "id,admin_id,exercise_id,source_exercise_version,request_id,prompt,style,model,status,estimated_cost,actual_cost,currency,created_at,finished_at,error_code"

func (s *Server) createImageGeneration(c *gin.Context) {
	var in struct {
		RequestID string `json:"request_id"`
		Expected  int64  `json:"expected_version"`
		Prompt    string `json:"prompt"`
		Style     string `json:"style"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if !platform.ValidID(in.RequestID) || in.Expected < 1 || !validText(in.Prompt, 4000) || len(in.Style) > 200 {
		fail(c, invalid("request_id, expected_version, prompt (1..4000), and style (up to 200) are required"))
		return
	}
	if !s.Config.Image.Enabled {
		fail(c, problem(503, "IMAGE_PROVIDER_DISABLED", "Image generation is not configured"))
		return
	}
	s.run(c, 202, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		body, _ := json.Marshal(map[string]any{"exercise_id": eid, "body": in})
		hash := mediaDigest(body)
		// Serialize a request ID before checking it, including concurrent retries on different exercises.
		if _, e = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", "image:"+p.ID+":"+in.RequestID); e != nil {
			return nil, e
		}
		existing, e := query(ctx, tx, "SELECT "+generationColumns+",payload_hash FROM image_generations WHERE admin_id=$1 AND request_id=$2", p.ID, in.RequestID)
		if e != nil {
			return nil, e
		}
		if len(existing) > 0 {
			r := existing[0]
			if str(r, "payload_hash") != hash {
				return nil, conflict
			}
			delete(r, "payload_hash")
			return r, nil
		}
		ex, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", eid)
		if e != nil {
			return nil, e
		}
		if str(ex, "status") == "archived" || integer(ex, "version") != in.Expected {
			return nil, conflict
		}
		cfg := s.Config.Image
		period := platform.Date(s.Now())[:7] + "-01"
		if _, e = tx.Exec(ctx, "INSERT INTO image_budget_periods(period_start,currency,limit_amount) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", period, cfg.Currency, cfg.MonthlyLimit); e != nil {
			return nil, e
		}
		budget, e := one(ctx, tx, "SELECT * FROM image_budget_periods WHERE period_start=$1 AND currency=$2 FOR UPDATE", period, cfg.Currency)
		if e != nil {
			return nil, e
		}
		limit := cfg.MonthlyLimit
		if integer(budget, "limit_amount") < limit {
			limit = integer(budget, "limit_amount")
		}
		if cfg.RequestCost < 1 || integer(budget, "reserved_amount")+integer(budget, "spent_amount")+cfg.RequestCost > limit {
			return nil, problem(429, "IMAGE_BUDGET_EXHAUSTED", "Monthly image budget is exhausted")
		}
		if _, e = tx.Exec(ctx, "UPDATE image_budget_periods SET reserved_amount=reserved_amount+$3 WHERE period_start=$1 AND currency=$2", period, cfg.Currency, cfg.RequestCost); e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "INSERT INTO image_generations(admin_id,exercise_id,source_exercise_version,request_id,payload_hash,prompt,style,provider,model,status,estimated_cost,currency,budget_period,created_at) VALUES($1,$2,$3,$4,$5,$6,$7,'configured_http',$8,'queued',$9,$10,$11,$12) RETURNING "+generationColumns, p.ID, eid, in.Expected, in.RequestID, hash, in.Prompt, in.Style, cfg.Model, cfg.RequestCost, cfg.Currency, period, s.Now())
		if e != nil {
			return nil, e
		}
		payload, _ := json.Marshal(map[string]string{"generation_id": str(r, "id")})
		if _, e = tx.Exec(ctx, "INSERT INTO jobs(type,payload,dedupe_key) VALUES('image_generate',$1,$2)", payload, "image:"+str(r, "id")); e != nil {
			return nil, e
		}
		e = audit(ctx, tx, p, "", "image_generation.queued", "image_generation", str(r, "id"), c.GetString("request_id"), map[string]any{"estimated_cost": cfg.RequestCost, "currency": cfg.Currency})
		return r, e
	})
}
func (s *Server) generationView(ctx context.Context, tx DB, r map[string]any) error {
	a, e := query(ctx, tx, "SELECT id,exercise_id,mime_type,bytes,source,state,generation_id,created_at FROM media_assets WHERE generation_id=$1 ORDER BY id", r["id"])
	if e != nil {
		return e
	}
	for _, v := range a {
		s.mediaView(v)
	}
	r["candidates"] = a
	return nil
}
func (s *Server) imageGeneration(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		gid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT "+generationColumns+" FROM image_generations WHERE id=$1", gid)
		if e == nil {
			e = s.generationView(ctx, tx, r)
		}
		return r, e
	})
}
func (s *Server) imageGenerations(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		n, cur, e := page(c)
		if e != nil {
			return nil, e
		}
		eid := c.Query("exercise_id")
		if eid != "" && !platform.ValidID(eid) {
			return nil, invalid("Invalid exercise ID")
		}
		rows, e := query(ctx, tx, "SELECT "+generationColumns+" FROM image_generations WHERE ($1='' OR exercise_id=NULLIF($1,'')::uuid) AND ($2='' OR id>NULLIF($2,'')::uuid) ORDER BY id LIMIT $3", eid, cur, n+1)
		if e != nil {
			return nil, e
		}
		for _, r := range rows {
			if e = s.generationView(ctx, tx, r); e != nil {
				return nil, e
			}
		}
		return list(rows, n), nil
	})
}
func (s *Server) approveImageGeneration(c *gin.Context) {
	var in struct {
		AssetID  string `json:"candidate_asset_id"`
		Expected int64  `json:"expected_version"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	if !platform.ValidID(in.AssetID) || in.Expected < 1 {
		fail(c, invalid("candidate_asset_id and expected_version are required"))
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		gid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		g, e := one(ctx, tx, "SELECT * FROM image_generations WHERE id=$1", gid)
		if e != nil {
			return nil, e
		}
		ex, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", g["exercise_id"])
		if e != nil {
			return nil, e
		}
		g, e = one(ctx, tx, "SELECT * FROM image_generations WHERE id=$1 FOR UPDATE", gid)
		if e != nil {
			return nil, e
		}
		a, e := one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1 AND generation_id=$2 AND exercise_id=$3 FOR UPDATE", in.AssetID, gid, ex["id"])
		if e != nil {
			return nil, e
		}
		if str(ex, "status") == "archived" || str(g, "status") != "succeeded" {
			return nil, conflict
		}
		if str(ex, "pending_media_asset_id") == in.AssetID && str(a, "state") == "approved" && (in.Expected == integer(ex, "version") || in.Expected == integer(ex, "version")-1) {
			return ex, nil
		}
		if in.Expected != integer(ex, "version") || integer(g, "source_exercise_version") != integer(ex, "version") || str(a, "state") != "candidate" {
			return nil, conflict
		}
		if _, e = s.readValidatedMedia(a); e != nil {
			return nil, e
		}
		if _, e = tx.Exec(ctx, "UPDATE media_assets SET state='approved' WHERE id=$1", in.AssetID); e != nil {
			return nil, e
		}
		ex, e = one(ctx, tx, "UPDATE exercises SET pending_media_asset_id=$2,version=version+1,updated_at=$3 WHERE id=$1 RETURNING *", ex["id"], in.AssetID, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, "", "media.approved", "media", in.AssetID, c.GetString("request_id"), nil)
		}
		return ex, e
	})
}
func (s *Server) discardImageGeneration(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		gid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		g, e := one(ctx, tx, "SELECT * FROM image_generations WHERE id=$1", gid)
		if e != nil {
			return nil, e
		}
		ex, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", g["exercise_id"])
		if e != nil {
			return nil, e
		}
		g, e = one(ctx, tx, "SELECT * FROM image_generations WHERE id=$1 FOR UPDATE", gid)
		if e != nil {
			return nil, e
		}
		if str(g, "status") == "discarded" {
			return map[string]any{"id": gid, "status": "discarded"}, nil
		}
		if str(g, "status") != "succeeded" {
			return nil, conflict
		}
		var referenced bool
		if e = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM media_assets WHERE generation_id=$1 AND (id=$2 OR id=$3))", gid, ex["published_media_asset_id"], ex["pending_media_asset_id"]).Scan(&referenced); e != nil {
			return nil, e
		}
		if referenced {
			return nil, conflict
		}
		if _, e = tx.Exec(ctx, "UPDATE media_assets SET state='rejected' WHERE generation_id=$1", gid); e != nil {
			return nil, e
		}
		if _, e = tx.Exec(ctx, "UPDATE image_generations SET status='discarded' WHERE id=$1", gid); e != nil {
			return nil, e
		}
		e = audit(ctx, tx, p, "", "image_generation.discarded", "image_generation", gid, c.GetString("request_id"), nil)
		return map[string]any{"id": gid, "status": "discarded"}, e
	})
}
