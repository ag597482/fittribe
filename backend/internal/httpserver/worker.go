package httpserver

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"inhealth/config"
	"inhealth/internal/platform"
	"io"
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// RunWorker shares durable state with the API, never automatically repeats a paid call.
func RunWorker(ctx context.Context, pool *pgxpool.Pool, cfg *config.AppConfig, logger *slog.Logger) error {
	if logger == nil {
		logger = slog.Default()
	}
	s := &Server{Pool: pool, Config: cfg, Now: time.Now, logger: logger}
	poll := time.NewTicker(time.Second)
	defer poll.Stop()
	cleanup := time.NewTicker(time.Minute)
	defer cleanup.Stop()
	if e := s.cleanupMedia(ctx); e != nil {
		logger.Error("cleanup failed")
	}
	for {
		if !cfg.App.MVPOnly {
			if e := s.processJob(ctx); e != nil && ctx.Err() == nil {
				logger.Error("image worker operation failed")
			}
		}
		select {
		case <-ctx.Done():
			return nil
		case <-cleanup.C:
			if e := s.cleanupMedia(ctx); e != nil && ctx.Err() == nil {
				logger.Error("cleanup failed")
			}
		case <-poll.C:
		}
	}
}
func (s *Server) recoverImageLeases(ctx context.Context) error {
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return e
	}
	defer tx.Rollback(ctx)
	jobs, e := query(ctx, tx, "SELECT id,payload FROM jobs WHERE type='image_generate' AND status='running' AND lease_until<now() FOR UPDATE SKIP LOCKED")
	if e != nil {
		return e
	}
	for _, j := range jobs {
		var gid string
		e = tx.QueryRow(ctx, "SELECT payload->>'generation_id' FROM jobs WHERE id=$1", j["id"]).Scan(&gid)
		if e != nil {
			return e
		}
		if _, e = tx.Exec(ctx, "UPDATE image_generations SET status='unknown',error_code='LEASE_EXPIRED',finished_at=$2 WHERE id=$1 AND status='running'", gid, s.Now()); e != nil {
			return e
		}
		if _, e = tx.Exec(ctx, "UPDATE jobs SET status='unknown',lease_until=NULL,last_error='LEASE_EXPIRED' WHERE id=$1", j["id"]); e != nil {
			return e
		}
		if e = audit(ctx, tx, Principal{Kind: "system"}, "", "image_generation.unknown", "image_generation", gid, "", map[string]any{"reason": "lease_expired"}); e != nil {
			return e
		}
	}
	return tx.Commit(ctx)
}
func (s *Server) processJob(ctx context.Context) error {
	if e := s.recoverImageLeases(ctx); e != nil {
		return e
	}
	if !s.Config.Image.Enabled {
		return nil
	}
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return e
	}
	defer tx.Rollback(ctx)
	var jid, gid string
	e = tx.QueryRow(ctx, "SELECT id,payload->>'generation_id' FROM jobs WHERE type='image_generate' AND status='queued' AND run_after<=now() ORDER BY run_after,id FOR UPDATE SKIP LOCKED LIMIT 1").Scan(&jid, &gid)
	if errors.Is(e, pgx.ErrNoRows) {
		return nil
	}
	if e != nil {
		return e
	}
	g, e := one(ctx, tx, "SELECT * FROM image_generations WHERE id=$1 FOR UPDATE", gid)
	if e != nil {
		return e
	}
	if str(g, "status") != "queued" {
		_, e = tx.Exec(ctx, "UPDATE jobs SET status='failed',last_error='GENERATION_NOT_QUEUED' WHERE id=$1", jid)
		if e != nil {
			return e
		}
		return tx.Commit(ctx)
	}
	if _, e = tx.Exec(ctx, "UPDATE jobs SET status='running',attempts=attempts+1,lease_until=now()+interval '120 seconds' WHERE id=$1", jid); e != nil {
		return e
	}
	if _, e = tx.Exec(ctx, "UPDATE image_generations SET status='running' WHERE id=$1", gid); e != nil {
		return e
	}
	if e = audit(ctx, tx, Principal{Kind: "system"}, "", "image_generation.running", "image_generation", gid, "", nil); e != nil {
		return e
	}
	if e = tx.Commit(ctx); e != nil {
		return e
	}
	result := s.callImageProvider(ctx, g)
	// Finish even on shutdown/caller timeout. If DB is unavailable, the lease becomes unknown.
	finishCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 15*time.Second)
	defer cancel()
	return s.finishImageJob(finishCtx, jid, g, result)
}

type imageProviderResult struct {
	status, code, providerID, mime string
	data                           []byte
}

func (s *Server) callImageProvider(ctx context.Context, g map[string]any) imageProviderResult {
	result := imageProviderResult{status: "unknown", code: "PROVIDER_OUTCOME_UNKNOWN"}
	body, _ := json.Marshal(map[string]any{"request_id": str(g, "request_id"), "model": str(g, "model"), "prompt": str(g, "prompt"), "style": str(g, "style")})
	providerCtx, cancel := context.WithTimeout(ctx, 60*time.Second)
	defer cancel()
	req, e := http.NewRequestWithContext(providerCtx, "POST", s.Config.Image.Endpoint, bytes.NewReader(body))
	if e != nil {
		result.status = "failed"
		result.code = "INVALID_PROVIDER_CONFIG"
		return result
	}
	req.Header.Set("Authorization", "Bearer "+s.Config.Image.APIKey)
	req.Header.Set("Content-Type", "application/json")
	client := &http.Client{Timeout: 60 * time.Second, CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse }}
	res, e := client.Do(req)
	if e != nil {
		return result
	}
	defer res.Body.Close()
	// A timeout response can still represent a paid operation. Only explicit definitive 4xx failures release funds.
	if res.StatusCode >= 400 && res.StatusCode < 500 && res.StatusCode != 408 {
		result.status = "failed"
		result.code = "PROVIDER_REJECTED"
		return result
	}
	if res.StatusCode < 200 || res.StatusCode >= 300 {
		return result
	}
	raw, e := io.ReadAll(io.LimitReader(res.Body, 8*1024*1024+1))
	if e != nil || len(raw) > 8*1024*1024 {
		result.code = "INVALID_PROVIDER_RESULT"
		return result
	}
	var out struct {
		Image     string `json:"image_base64"`
		MIME      string `json:"mime_type"`
		RequestID string `json:"request_id"`
	}
	if e = json.Unmarshal(raw, &out); e != nil || len(out.RequestID) > 256 {
		result.code = "INVALID_PROVIDER_RESULT"
		return result
	}
	b, e := base64.StdEncoding.DecodeString(out.Image)
	if e != nil {
		result.code = "INVALID_PROVIDER_RESULT"
		return result
	}
	if _, e = validateMedia(b, out.MIME); e != nil {
		result.code = "INVALID_PROVIDER_RESULT"
		return result
	}
	result.status = "succeeded"
	result.code = ""
	result.data = b
	result.mime = out.MIME
	result.providerID = out.RequestID
	return result
}
func (s *Server) finishImageJob(ctx context.Context, jid string, g map[string]any, result imageProviderResult) error {
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return e
	}
	defer tx.Rollback(ctx)
	job, e := one(ctx, tx, "SELECT status FROM jobs WHERE id=$1 FOR UPDATE", jid)
	if e != nil {
		return e
	}
	if str(job, "status") != "running" {
		return nil
	}
	locked, e := one(ctx, tx, "SELECT status FROM image_generations WHERE id=$1 FOR UPDATE", g["id"])
	if e != nil {
		return e
	}
	if str(locked, "status") != "running" {
		return conflict
	}
	aid := ""
	if result.status == "succeeded" {
		aid = platform.NewID()
		if e = s.storeMedia(aid, result.data); e != nil {
			result.status = "unknown"
			result.code = "MEDIA_STORAGE_FAILED"
		}
	}
	if result.status == "succeeded" {
		if _, e = tx.Exec(ctx, "INSERT INTO media_assets(id,exercise_id,storage_key,mime_type,bytes,checksum,source,state,generation_id,created_at) VALUES($1::uuid,$2,$1::text,$3,$4,$5,'generated','candidate',$6,$7)", aid, g["exercise_id"], result.mime, len(result.data), mediaDigest(result.data), g["id"], s.Now()); e != nil {
			return e
		}
	}
	var actual any
	if result.status == "failed" {
		actual = int64(0)
	}
	if result.status == "succeeded" {
		actual = integer(g, "estimated_cost")
	}
	if result.status != "unknown" {
		spent := int64(0)
		if result.status == "succeeded" {
			spent = integer(g, "estimated_cost")
		}
		if _, e = tx.Exec(ctx, "UPDATE image_budget_periods SET reserved_amount=reserved_amount-$3,spent_amount=spent_amount+$4 WHERE period_start=$1 AND currency=$2", g["budget_period"], g["currency"], integer(g, "estimated_cost"), spent); e != nil {
			return e
		}
	}
	if _, e = tx.Exec(ctx, "UPDATE image_generations SET status=$2,actual_cost=$3,provider_request_id=NULLIF($4,''),error_code=NULLIF($5,''),finished_at=$6 WHERE id=$1", g["id"], result.status, actual, result.providerID, result.code, s.Now()); e != nil {
		return e
	}
	if _, e = tx.Exec(ctx, "UPDATE jobs SET status=$2,lease_until=NULL,last_error=NULLIF($3,'') WHERE id=$1", jid, result.status, result.code); e != nil {
		return e
	}
	if e = audit(ctx, tx, Principal{Kind: "system"}, "", "image_generation."+result.status, "image_generation", str(g, "id"), "", map[string]any{"outcome": result.status, "error_code": result.code}); e != nil {
		return e
	}
	return tx.Commit(ctx)
}
func (s *Server) cleanupMedia(ctx context.Context) error {
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return e
	}
	defer tx.Rollback(ctx)
	expired, e := query(ctx, tx, "UPDATE summary_snapshots SET status='expired',payload_json=NULL WHERE status='preview' AND expires_at<=$1 RETURNING id,user_id", s.Now())
	if e != nil {
		return e
	}
	for _, r := range expired {
		if e = audit(ctx, tx, Principal{Kind: "system"}, str(r, "user_id"), "summary.expired", "summary", str(r, "id"), "", nil); e != nil {
			return e
		}
	}
	if e = tx.Commit(ctx); e != nil {
		return e
	}
	cursor := ""
	for {
		assets, err := query(ctx, s.Pool, "SELECT id,exercise_id FROM media_assets WHERE (state='rejected' OR (source='upload' AND state='pending' AND created_at<$1)) AND ($2='' OR id>NULLIF($2,'')::uuid) ORDER BY id LIMIT 100", s.Now().Add(-24*time.Hour), cursor)
		if err != nil {
			return err
		}
		for _, a := range assets {
			if err = s.cleanupOneMedia(ctx, str(a, "id"), str(a, "exercise_id")); err != nil {
				return err
			}
			cursor = str(a, "id")
		}
		if len(assets) < 100 {
			break
		}
	}
	// Clean old filesystem objects left behind by an interrupted transaction; metadata-backed objects are handled above.
	entries, err := os.ReadDir(s.Config.Media.Directory)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		info, err := entry.Info()
		if err != nil {
			return err
		}
		if time.Since(info.ModTime()) < 24*time.Hour {
			continue
		}
		name := entry.Name()
		if !platform.ValidID(name) {
			if !strings.HasPrefix(name, ".upload-") {
				continue
			}
		} else {
			var exists bool
			if err = s.Pool.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM media_assets WHERE id=$1)", name).Scan(&exists); err != nil {
				return err
			}
			if exists {
				continue
			}
		}
		if err = os.Remove(filepath.Join(s.Config.Media.Directory, name)); err != nil && !os.IsNotExist(err) {
			return err
		}
	}

	return nil
}
func (s *Server) cleanupOneMedia(ctx context.Context, aid, eid string) error {
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		return e
	}
	defer tx.Rollback(ctx)
	ex, e := one(ctx, tx, "SELECT pending_media_asset_id,published_media_asset_id FROM exercises WHERE id=$1 FOR UPDATE", eid)
	if e != nil {
		return e
	}
	if str(ex, "pending_media_asset_id") == aid || str(ex, "published_media_asset_id") == aid {
		return nil
	}
	a, e := one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1 FOR UPDATE", aid)
	if e != nil {
		return e
	}
	if str(a, "state") != "rejected" && !(str(a, "state") == "pending" && str(a, "source") == "upload") {
		return nil
	}
	if str(a, "state") != "rejected" {
		if _, e = tx.Exec(ctx, "UPDATE media_assets SET state='rejected' WHERE id=$1", aid); e != nil {
			return e
		}
		if e = audit(ctx, tx, Principal{Kind: "system"}, "", "media.expired", "media", aid, "", nil); e != nil {
			return e
		}
	}
	// Hold row locks while unlinking; rejected metadata remains for audit and idempotent retries.
	path, e := s.mediaPath(aid)
	if e != nil {
		return e
	}
	if e = os.Remove(path); e != nil && !os.IsNotExist(e) {
		return e
	}
	return tx.Commit(ctx)
}
