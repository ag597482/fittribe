package httpserver

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"inhealth/internal/platform"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

const maxMediaBytes = 5 * 1024 * 1024

func init() {
	publicModules = append(publicModules, func(s *Server, v *gin.RouterGroup) {
		if s.Config.App.MVPOnly {
			return
		}
		v.PUT("/media/:id/upload", s.uploadMedia)
		v.GET("/media/:id/content", s.downloadMedia)
	})
	modules = append(modules, func(s *Server, u, a *gin.RouterGroup) {
		if s.Config.App.MVPOnly {
			return
		}
		a.POST("/exercises/:id/media-upload", s.createMediaUpload)
		a.POST("/media/:id/finalize", s.finalizeMedia)
		a.DELETE("/media/:id", s.deleteMedia)
		a.GET("/media/:id", s.getMedia)
		a.POST("/exercises/:id/image-generations", s.createImageGeneration)
		a.GET("/image-generations", s.imageGenerations)
		a.GET("/image-generations/:id", s.imageGeneration)
		a.POST("/image-generations/:id/approve", s.approveImageGeneration)
		a.POST("/image-generations/:id/discard", s.discardImageGeneration)
	})
}
func mediaDigest(b []byte) string { h := sha256.Sum256(b); return hex.EncodeToString(h[:]) }
func validateMedia(b []byte, mime string) (string, error) {
	if len(b) == 0 || len(b) > maxMediaBytes || (mime != "image/png" && mime != "image/jpeg") {
		return "", invalid("Only PNG or JPEG images up to 5 MiB are accepted")
	}
	cfg, format, e := image.DecodeConfig(bytes.NewReader(b))
	if e != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 4096 || cfg.Height > 4096 || "image/"+format != mime {
		return "", invalid("Invalid image, MIME mismatch, or dimensions exceed 4096 pixels")
	}
	// Decode the complete image too: a valid header alone does not establish a valid upload.
	if _, _, e = image.Decode(bytes.NewReader(b)); e != nil {
		return "", invalid("Image data is incomplete or invalid")
	}
	return mediaDigest(b), nil
}
func (s *Server) mediaPath(assetID string) (string, error) {
	if !platform.ValidID(assetID) {
		return "", invalid("Invalid media ID")
	}
	return filepath.Join(s.Config.Media.Directory, assetID), nil
}
func (s *Server) storeMedia(assetID string, b []byte) error {
	path, e := s.mediaPath(assetID)
	if e != nil {
		return e
	}
	if e = os.MkdirAll(s.Config.Media.Directory, 0700); e != nil {
		return e
	}
	// Link publishes a fully written object without replacing an existing immutable object.
	f, e := os.CreateTemp(s.Config.Media.Directory, ".upload-")
	if e != nil {
		return e
	}
	tmp := f.Name()
	defer os.Remove(tmp)
	if _, e = f.Write(b); e != nil {
		f.Close()
		return e
	}
	if e = f.Close(); e != nil {
		return e
	}
	if e = os.Link(tmp, path); os.IsExist(e) {
		old, err := os.ReadFile(path)
		if err == nil && mediaDigest(old) == mediaDigest(b) {
			return nil
		}
	}
	return e
}
func (s *Server) mediaSignature(assetID, method, scope, expires string) string {
	h := hmac.New(sha256.New, []byte(s.Config.Media.SigningKey))
	fmt.Fprintf(h, "%s\n%s\n%s\n%s", assetID, method, scope, expires)
	return hex.EncodeToString(h.Sum(nil))
}
func (s *Server) signedMediaURL(assetID, method, scope string) string {
	expires := strconv.FormatInt(s.Now().Add(5*time.Minute).Unix(), 10)
	action := "content"
	if method == "PUT" {
		action = "upload"
	}
	return strings.TrimRight(s.Config.Media.PublicBaseURL, "/") + "/api/v1/media/" + assetID + "/" + action + "?scope=" + scope + "&expires=" + expires + "&signature=" + s.mediaSignature(assetID, method, scope, expires)
}

// mediaURL is called only after an authenticated catalog/admin authorization check.
func (s *Server) mediaURL(assetID, scope string) string {
	if assetID == "" {
		return ""
	}
	if scope == "admin" {
		scope = "admin-" + strconv.FormatInt(s.Config.Admin.CredentialVersion, 10)
	}
	return s.signedMediaURL(assetID, "GET", scope)
}
func (s *Server) decorateMedia(row map[string]any) {
	if row == nil {
		return
	}
	if str(row, "status") == "published" && str(row, "published_media_asset_id") != "" {
		row["media_url"] = s.mediaURL(str(row, "published_media_asset_id"), "published")
	}
}
func (s *Server) verifyMediaSignature(c *gin.Context, assetID string) error {
	exp, e := strconv.ParseInt(c.Query("expires"), 10, 64)
	now := s.Now().Unix()
	if e != nil || exp <= now || exp > now+900 {
		return unauthorized
	}
	got, e := hex.DecodeString(c.Query("signature"))
	if e != nil {
		return unauthorized
	}
	want, _ := hex.DecodeString(s.mediaSignature(assetID, c.Request.Method, c.Query("scope"), c.Query("expires")))
	if !hmac.Equal(got, want) {
		return unauthorized
	}
	return nil
}
func (s *Server) mediaView(row map[string]any) map[string]any {
	delete(row, "storage_key")
	if str(row, "state") != "rejected" {
		row["preview_url"] = s.mediaURL(str(row, "id"), "admin")
	}
	return row
}
func (s *Server) createMediaUpload(c *gin.Context) {
	var in struct {
		MIME     string `json:"mime_type"`
		Bytes    int64  `json:"bytes"`
		Checksum string `json:"checksum"`
	}
	if e := decode(c, &in); e != nil {
		fail(c, e)
		return
	}
	sum, e := hex.DecodeString(in.Checksum)
	if (in.MIME != "image/png" && in.MIME != "image/jpeg") || in.Bytes < 1 || in.Bytes > maxMediaBytes || e != nil || len(sum) != 32 {
		fail(c, invalid("PNG/JPEG, bytes (1..5242880), and a SHA-256 hex checksum are required"))
		return
	}
	s.run(c, 201, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		eid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		ex, e := one(ctx, tx, "SELECT id,status FROM exercises WHERE id=$1 FOR UPDATE", eid)
		if e != nil {
			return nil, e
		}
		if str(ex, "status") == "archived" {
			return nil, conflict
		}
		aid := platform.NewID()
		r, e := one(ctx, tx, "INSERT INTO media_assets(id,exercise_id,storage_key,mime_type,bytes,checksum,source,state,created_at) VALUES($1::uuid,$2,$1::text,$3,$4,$5,'upload','pending',$6) RETURNING *", aid, eid, in.MIME, in.Bytes, strings.ToLower(in.Checksum), s.Now())
		if e != nil {
			return nil, e
		}
		e = audit(ctx, tx, p, "", "media.upload_requested", "media", aid, c.GetString("request_id"), nil)
		s.mediaView(r)
		delete(r, "preview_url")
		r["upload_url"] = s.signedMediaURL(aid, "PUT", "upload")
		r["expires_at"] = s.Now().Add(5 * time.Minute)
		return r, e
	})
}
func (s *Server) uploadMedia(c *gin.Context) {
	aid, e := id(c, "id")
	if e == nil {
		e = s.verifyMediaSignature(c, aid)
	}
	if e == nil && c.Query("scope") != "upload" {
		e = unauthorized
	}
	if e != nil {
		fail(c, e)
		return
	}
	ctx := c.Request.Context()
	tx, e := s.Pool.Begin(ctx)
	if e != nil {
		fail(c, e)
		return
	}
	defer tx.Rollback(ctx)
	r, e := one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1 AND source='upload' AND state='pending' FOR UPDATE", aid)
	if e != nil {
		fail(c, e)
		return
	}
	if c.Request.ContentLength != integer(r, "bytes") || c.GetHeader("Content-Type") != str(r, "mime_type") {
		fail(c, invalid("Content-Length and Content-Type must match the upload declaration"))
		return
	}
	b, e := io.ReadAll(io.LimitReader(c.Request.Body, maxMediaBytes+1))
	if e == nil && int64(len(b)) != integer(r, "bytes") {
		e = invalid("Upload size mismatch")
	}
	checksum := ""
	if e == nil {
		checksum, e = validateMedia(b, str(r, "mime_type"))
	}
	if e == nil && checksum != str(r, "checksum") {
		e = invalid("Upload checksum mismatch")
	}
	if e == nil {
		e = s.storeMedia(aid, b)
	}
	if e == nil {
		e = audit(ctx, tx, Principal{Kind: "system"}, "", "media.uploaded", "media", aid, c.GetString("request_id"), nil)
	}
	if e == nil {
		e = tx.Commit(ctx)
	}
	if e != nil {
		fail(c, e)
		return
	}
	reply(c, 200, map[string]any{"id": aid, "uploaded": true})
}
func (s *Server) readValidatedMedia(row map[string]any) ([]byte, error) {
	path, e := s.mediaPath(str(row, "id"))
	if e != nil {
		return nil, e
	}
	f, e := os.Open(path)
	if e != nil {
		return nil, invalid("Uploaded image is missing")
	}
	defer f.Close()
	b, e := io.ReadAll(io.LimitReader(f, maxMediaBytes+1))
	if e != nil {
		return nil, e
	}
	sum, e := validateMedia(b, str(row, "mime_type"))
	if e != nil {
		return nil, e
	}
	if int64(len(b)) != integer(row, "bytes") || sum != str(row, "checksum") {
		return nil, invalid("Stored image does not match its declaration")
	}
	return b, nil
}
func (s *Server) finalizeMedia(c *gin.Context) {
	v, e := expected(c)
	if e != nil {
		fail(c, e)
		return
	}
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		aid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1", aid)
		if e != nil {
			return nil, e
		}
		ex, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", r["exercise_id"])
		if e != nil {
			return nil, e
		}
		r, e = one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1 FOR UPDATE", aid)
		if e != nil {
			return nil, e
		}
		if str(ex, "status") == "archived" {
			return nil, conflict
		}
		if str(ex, "pending_media_asset_id") == aid && str(r, "state") == "approved" && (v == integer(ex, "version") || v == integer(ex, "version")-1) {
			return ex, nil
		}
		if v != integer(ex, "version") || str(r, "state") != "pending" || str(r, "source") != "upload" {
			return nil, conflict
		}
		if _, e = s.readValidatedMedia(r); e != nil {
			return nil, e
		}
		if _, e = tx.Exec(ctx, "UPDATE media_assets SET state='approved' WHERE id=$1", aid); e != nil {
			return nil, e
		}
		ex, e = one(ctx, tx, "UPDATE exercises SET pending_media_asset_id=$2,version=version+1,updated_at=$3 WHERE id=$1 RETURNING *", ex["id"], aid, s.Now())
		if e == nil {
			e = audit(ctx, tx, p, "", "media.approved", "media", aid, c.GetString("request_id"), nil)
		}
		return ex, e
	})
}
func (s *Server) getMedia(c *gin.Context) {
	s.tx(c, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		aid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1", aid)
		if e == nil {
			s.mediaView(r)
		}
		return r, e
	})
}
func (s *Server) deleteMedia(c *gin.Context) {
	s.run(c, 204, func(ctx context.Context, tx pgx.Tx, p Principal) (any, error) {
		aid, e := id(c, "id")
		if e != nil {
			return nil, e
		}
		r, e := one(ctx, tx, "SELECT * FROM media_assets WHERE id=$1", aid)
		if e != nil {
			return nil, e
		}
		ex, e := one(ctx, tx, "SELECT * FROM exercises WHERE id=$1 FOR UPDATE", r["exercise_id"])
		if e != nil {
			return nil, e
		}
		if str(ex, "pending_media_asset_id") == aid || str(ex, "published_media_asset_id") == aid {
			return nil, conflict
		}
		_, e = tx.Exec(ctx, "UPDATE media_assets SET state='rejected' WHERE id=$1", aid)
		if e == nil {
			e = audit(ctx, tx, p, "", "media.discarded", "media", aid, c.GetString("request_id"), nil)
		}
		return nil, e
	})
}
func (s *Server) downloadMedia(c *gin.Context) {
	aid, e := id(c, "id")
	if e == nil {
		e = s.verifyMediaSignature(c, aid)
	}
	scope := c.Query("scope")
	if e == nil && scope != "published" && scope != "admin-"+strconv.FormatInt(s.Config.Admin.CredentialVersion, 10) {
		e = unauthorized
	}
	if e != nil {
		fail(c, e)
		return
	}
	r, e := one(c.Request.Context(), s.Pool, "SELECT m.* FROM media_assets m JOIN exercises e ON e.id=m.exercise_id WHERE m.id=$1 AND m.state<>'rejected' AND ($2 OR (e.status='published' AND e.published_media_asset_id=m.id AND m.state='approved'))", aid, strings.HasPrefix(scope, "admin-"))
	if e != nil {
		fail(c, e)
		return
	}
	b, e := s.readValidatedMedia(r)
	if e != nil {
		fail(c, e)
		return
	}
	c.Header("Content-Disposition", "inline")
	c.Data(http.StatusOK, str(r, "mime_type"), b)
}
