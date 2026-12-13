package httpserver

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"image"
	"image/png"
	"inhealth/internal/platform"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func mediaExercise(t *testing.T, s *Server) string {
	t.Helper()
	var id string
	if e := s.Pool.QueryRow(context.Background(), "INSERT INTO exercises(name,instructions,difficulty,tracking_type) VALUES('Pose','Hold pose','beginner','duration') RETURNING id").Scan(&id); e != nil {
		t.Fatal(e)
	}
	return id
}
func mediaPNG(t *testing.T) []byte {
	t.Helper()
	var b bytes.Buffer
	if e := png.Encode(&b, image.NewRGBA(image.Rect(0, 0, 8, 8))); e != nil {
		t.Fatal(e)
	}
	return b.Bytes()
}
func rawMedia(s *Server, method, path, mime string, b []byte) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, path, bytes.NewReader(b))
	r.Header.Set("Content-Type", mime)
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, r)
	return w
}
func configureImage(s *Server, endpoint string) {
	s.Config.Image.Enabled = true
	s.Config.Image.Endpoint = endpoint
	s.Config.Image.Model = "fixed-model"
	s.Config.Image.APIKey = "private-key"
	s.Config.Image.MonthlyLimit = 100
	s.Config.Image.RequestCost = 60
	s.Config.Image.Currency = "INR"
}
func queueImage(t *testing.T, s *Server, a, eid string) string {
	t.Helper()
	code, out := call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/image-generations", a, map[string]any{"request_id": platform.NewID(), "expected_version": 1, "prompt": "Exercise illustration", "style": "line"})
	if code != 202 {
		t.Fatalf("queue %d %v", code, out)
	}
	return out["id"].(string)
}
func TestMediaSignedUploadValidationAndPublication(t *testing.T) {
	s := testServer(t)
	a := adminToken(t, s)
	u, _ := signup(t, s, "9876543210")
	eid := mediaExercise(t, s)
	b := mediaPNG(t)
	endpoint := "/api/v1/admin/exercises/" + eid + "/media-upload"
	body := map[string]any{"mime_type": "image/png", "bytes": len(b), "checksum": mediaDigest(b)}
	if code, _ := call(t, s, "POST", endpoint, u, body); code != 403 {
		t.Fatal("user upload", code)
	}
	bad := map[string]any{"mime_type": "image/svg+xml", "bytes": 12, "checksum": mediaDigest(b)}
	if code, _ := call(t, s, "POST", endpoint, a, bad); code != 422 {
		t.Fatal("svg accepted", code)
	}
	code, out := call(t, s, "POST", endpoint, a, body)
	if code != 201 {
		t.Fatal(code, out)
	}
	aid := str(out, "id")
	upload := str(out, "upload_url")
	if w := rawMedia(s, "PUT", "/api/v1/media/"+aid+"/upload", "image/png", b); w.Code != 401 {
		t.Fatal("unsigned upload", w.Code)
	}
	parsed, _ := url.Parse(upload)
	q := parsed.Query()
	q.Set("scope", "published")
	parsed.RawQuery = q.Encode()
	if w := rawMedia(s, "PUT", parsed.String(), "image/png", b); w.Code != 401 {
		t.Fatal("scope tampering", w.Code)
	}
	if w := rawMedia(s, "PUT", upload, "image/jpeg", b); w.Code != 422 {
		t.Fatal("mime mismatch", w.Code)
	}
	corrupt := append([]byte(nil), b...)
	corrupt[len(corrupt)-1] ^= 1
	if w := rawMedia(s, "PUT", upload, "image/png", corrupt); w.Code != 422 {
		t.Fatal("invalid image accepted", w.Code)
	}
	if w := rawMedia(s, "PUT", upload, "image/png", b); w.Code != 200 {
		t.Fatal("upload", w.Code, w.Body.String())
	}
	if w := rawMedia(s, "PUT", upload, "image/png", b); w.Code != 200 {
		t.Fatal("upload retry", w.Code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/admin/media/"+aid+"/finalize", a, map[string]any{"expected_version": 99}); code != 409 {
		t.Fatal("stale finalize", code)
	}
	code, out = call(t, s, "POST", "/api/v1/admin/media/"+aid+"/finalize", a, map[string]any{"expected_version": 1})
	if code != 200 || out["published_media_asset_id"] != nil {
		t.Fatal("finalize published", code, out)
	}
	if w := rawMedia(s, "PUT", upload, "image/png", b); w.Code != 404 {
		t.Fatal("finalized upload accepted", w.Code)
	}
	if w := rawMedia(s, "GET", s.mediaURL(aid, "published"), "", nil); w.Code != 404 {
		t.Fatal("unpublished accessible", w.Code)
	}
	if w := rawMedia(s, "GET", s.mediaURL(aid, "admin"), "", nil); w.Code != 200 {
		t.Fatal("admin preview", w.Code, w.Body.String())
	}
	if code, _ = call(t, s, "DELETE", "/api/v1/admin/media/"+aid, a, nil); code != 409 {
		t.Fatal("deleted pending", code)
	}
	code, out = call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 2})
	if code != 200 {
		t.Fatal(out)
	}
	signed := s.mediaURL(aid, "published")
	if w := rawMedia(s, "GET", signed, "", nil); w.Code != 200 || !bytes.Equal(w.Body.Bytes(), b) {
		t.Fatal("published image", w.Code)
	}
	if w := rawMedia(s, "GET", "/api/v1/media/"+aid+"/content", "", nil); w.Code != 401 {
		t.Fatal("unsigned download", w.Code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/archive", a, map[string]any{"expected_version": 3}); code != 200 {
		t.Fatal("archive", code)
	}
	if w := rawMedia(s, "GET", signed, "", nil); w.Code != 404 {
		t.Fatal("archived media visible", w.Code)
	}
	now := s.Now()
	s.Now = func() time.Time { return now.Add(6 * time.Minute) }
	if w := rawMedia(s, "GET", signed, "", nil); w.Code != 401 {
		t.Fatal("expired URL", w.Code)
	}
}
func TestMediaImageByteValidation(t *testing.T) {
	b := mediaPNG(t)
	for _, test := range []struct {
		b    []byte
		mime string
	}{{b, "image/jpeg"}, {[]byte("<svg/>"), "image/svg+xml"}, {b[:24], "image/png"}, {make([]byte, maxMediaBytes+1), "image/png"}} {
		if _, e := validateMedia(test.b, test.mime); e == nil {
			t.Fatal("invalid bytes accepted")
		}
	}
	var oversized bytes.Buffer
	png.Encode(&oversized, image.NewGray(image.Rect(0, 0, 4097, 1)))
	if _, e := validateMedia(oversized.Bytes(), "image/png"); e == nil {
		t.Fatal("oversized dimensions accepted")
	}
}
func TestImageProviderFailuresRetainOrReleaseBudget(t *testing.T) {
	for _, tc := range []struct {
		name     string
		code     int
		body     string
		status   string
		reserved int64
	}{{"server", 503, "private provider debug", "unknown", 60}, {"rejection", 400, "private provider debug", "failed", 0}, {"timeout_response", 408, "timeout", "unknown", 60}, {"malformed", 200, "{}", "unknown", 60}, {"redirect", 302, "", "unknown", 60}} {
		t.Run(tc.name, func(t *testing.T) {
			s := testServer(t)
			a := adminToken(t, s)
			var calls atomic.Int32
			provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				if r.Header.Get("Authorization") != "Bearer private-key" {
					t.Error("missing auth")
				}
				w.Header().Set("Location", "http://127.0.0.1:1/leak")
				w.WriteHeader(tc.code)
				w.Write([]byte(tc.body))
			}))
			defer provider.Close()
			configureImage(s, provider.URL)
			gid := queueImage(t, s, a, mediaExercise(t, s))
			if e := s.processJob(context.Background()); e != nil {
				t.Fatal(e)
			}
			if e := s.processJob(context.Background()); e != nil {
				t.Fatal(e)
			}
			if calls.Load() != 1 {
				t.Fatal("automatic paid retry", calls.Load())
			}
			code, out := call(t, s, "GET", "/api/v1/admin/image-generations/"+gid, a, nil)
			if code != 200 || out["status"] != tc.status {
				t.Fatal(out)
			}
			raw, _ := json.Marshal(out)
			if strings.Contains(string(raw), "private-key") || strings.Contains(string(raw), "provider debug") {
				t.Fatal("leaked provider details")
			}
			var reserved, spent int64
			s.Pool.QueryRow(context.Background(), "SELECT reserved_amount,spent_amount FROM image_budget_periods").Scan(&reserved, &spent)
			if reserved != tc.reserved || spent != 0 {
				t.Fatal("ledger", reserved, spent)
			}
		})
	}
}
func TestImageProviderNetworkTimeout(t *testing.T) {
	s := testServer(t)
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-r.Context().Done():
		case <-time.After(150 * time.Millisecond):
		}
	}))
	defer provider.Close()
	configureImage(s, provider.URL)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Millisecond)
	defer cancel()
	out := s.callImageProvider(ctx, map[string]any{"request_id": platform.NewID(), "model": "test", "prompt": "pose", "style": "line"})
	if out.status != "unknown" {
		t.Fatal(out.status)
	}
}
func TestImageLeaseRecoveryDoesNotCallProvider(t *testing.T) {
	s := testServer(t)
	a := adminToken(t, s)
	var calls atomic.Int32
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { calls.Add(1) }))
	defer provider.Close()
	configureImage(s, provider.URL)
	gid := queueImage(t, s, a, mediaExercise(t, s))
	ctx := context.Background()
	if _, e := s.Pool.Exec(ctx, "UPDATE image_generations SET status='running' WHERE id=$1", gid); e != nil {
		t.Fatal(e)
	}
	if _, e := s.Pool.Exec(ctx, "UPDATE jobs SET status='running',lease_until=now()-interval '1 second'"); e != nil {
		t.Fatal(e)
	}
	if e := s.processJob(ctx); e != nil {
		t.Fatal(e)
	}
	if calls.Load() != 0 {
		t.Fatal("repeated uncertain call")
	}
	code, out := call(t, s, "GET", "/api/v1/admin/image-generations/"+gid, a, nil)
	if code != 200 || out["status"] != "unknown" {
		t.Fatal(out)
	}
	var reserved int64
	s.Pool.QueryRow(ctx, "SELECT reserved_amount FROM image_budget_periods").Scan(&reserved)
	if reserved != 60 {
		t.Fatal("released unknown reservation", reserved)
	}
}
func TestImageConflictingRetryStaleApprovalAndDiscard(t *testing.T) {
	s := testServer(t)
	a := adminToken(t, s)
	eid := mediaExercise(t, s)
	b := mediaPNG(t)
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		json.NewEncoder(w).Encode(map[string]any{"image_base64": base64.StdEncoding.EncodeToString(b), "mime_type": "image/png", "request_id": "provider-id"})
	}))
	defer provider.Close()
	configureImage(s, provider.URL)
	req := map[string]any{"request_id": platform.NewID(), "expected_version": 1, "prompt": "Pose", "style": "line"}
	route := "/api/v1/admin/exercises/" + eid + "/image-generations"
	code, out := call(t, s, "POST", route, a, req)
	if code != 202 {
		t.Fatal(out)
	}
	gid := str(out, "id")
	req["prompt"] = "Different pose"
	if code, _ = call(t, s, "POST", route, a, req); code != 409 {
		t.Fatal("conflicting retry", code)
	}
	if e := s.processJob(context.Background()); e != nil {
		t.Fatal(e)
	}
	_, out = call(t, s, "GET", "/api/v1/admin/image-generations/"+gid, a, nil)
	asset := out["candidates"].([]any)[0].(map[string]any)
	aid := str(asset, "id")
	signed := str(asset, "preview_url")
	if _, ok := asset["storage_key"]; ok {
		t.Fatal("exposed storage key")
	}
	s.Pool.Exec(context.Background(), "UPDATE exercises SET version=2 WHERE id=$1", eid)
	if code, _ = call(t, s, "POST", "/api/v1/admin/image-generations/"+gid+"/approve", a, map[string]any{"expected_version": 2, "candidate_asset_id": aid}); code != 409 {
		t.Fatal("stale generation approved", code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/admin/image-generations/"+gid+"/discard", a, nil); code != 200 {
		t.Fatal("discard", code)
	}
	if w := rawMedia(s, "GET", signed, "", nil); w.Code != 404 {
		t.Fatal("discarded still visible", w.Code)
	}
	if e := s.cleanupMedia(context.Background()); e != nil {
		t.Fatal(e)
	}
	path, _ := s.mediaPath(aid)
	if _, e := os.Stat(path); !os.IsNotExist(e) {
		t.Fatal("discarded file retained", e)
	}
}
func TestImageConcurrentBudgetReservation(t *testing.T) {
	s := testServer(t)
	a := adminToken(t, s)
	eid := mediaExercise(t, s)
	configureImage(s, "http://unused.invalid")
	start := make(chan struct{})
	results := make(chan int, 2)
	for i := 0; i < 2; i++ {
		go func() {
			<-start
			code, _ := call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/image-generations", a, map[string]any{"request_id": platform.NewID(), "expected_version": 1, "prompt": "Pose", "style": "line"})
			results <- code
		}()
	}
	close(start)
	counts := map[int]int{}
	counts[<-results]++
	counts[<-results]++
	if counts[202] != 1 || counts[429] != 1 {
		t.Fatal(counts)
	}
	var reserved int64
	s.Pool.QueryRow(context.Background(), "SELECT reserved_amount FROM image_budget_periods").Scan(&reserved)
	if reserved != 60 {
		t.Fatal("budget", reserved)
	}
}
func TestMediaCleanupPreservesSavedSummaryAndLiveFiles(t *testing.T) {
	s := testServer(t)
	_, uid := signup(t, s, "9876543210")
	ctx := context.Background()
	for _, status := range []string{"preview", "saved"} {
		_, e := s.Pool.Exec(ctx, "INSERT INTO summary_snapshots(user_id,request_id,week_start,period_end_exclusive,generated_at,source_as_of,saved_at,expires_at,status,payload_json) VALUES($1,$2,'2026-11-02','2026-11-09',$3,$3,CASE WHEN $4='saved' THEN $3::timestamptz ELSE NULL END,CASE WHEN $4='preview' THEN $3::timestamptz-interval '1 day' ELSE NULL END,$4,'{\"frozen\":true}')", uid, platform.NewID(), s.Now(), status)
		if e != nil {
			t.Fatal(e)
		}
	}
	eid := mediaExercise(t, s)
	b := mediaPNG(t)
	var abandoned, live string
	for _, state := range []string{"pending", "approved"} {
		aid := platform.NewID()
		if e := s.storeMedia(aid, b); e != nil {
			t.Fatal(e)
		}
		_, e := s.Pool.Exec(ctx, "INSERT INTO media_assets(id,exercise_id,storage_key,mime_type,bytes,checksum,source,state,created_at) VALUES($1::uuid,$2,$1::text,'image/png',$3,$4,'upload',$5,$6)", aid, eid, len(b), mediaDigest(b), state, s.Now().Add(-48*time.Hour))
		if e != nil {
			t.Fatal(e)
		}
		if state == "pending" {
			abandoned = aid
		} else {
			live = aid
			s.Pool.Exec(ctx, "UPDATE exercises SET pending_media_asset_id=$2 WHERE id=$1", eid, aid)
		}
	}
	if e := s.cleanupMedia(ctx); e != nil {
		t.Fatal(e)
	}
	var expired, saved int
	s.Pool.QueryRow(ctx, "SELECT count(*) FROM summary_snapshots WHERE status='expired' AND payload_json IS NULL").Scan(&expired)
	s.Pool.QueryRow(ctx, "SELECT count(*) FROM summary_snapshots WHERE status='saved' AND payload_json IS NOT NULL").Scan(&saved)
	if expired != 1 || saved != 1 {
		t.Fatal("cleanup summaries", expired, saved)
	}
	path, _ := s.mediaPath(abandoned)
	if _, e := os.Stat(path); !os.IsNotExist(e) {
		t.Fatal("abandoned file", e)
	}
	path, _ = s.mediaPath(live)
	if _, e := os.Stat(path); e != nil {
		t.Fatal("live file removed", e)
	}
}
func TestImageConcurrentWorkersClaimOnce(t *testing.T) {
	s := testServer(t)
	a := adminToken(t, s)
	b := mediaPNG(t)
	var calls atomic.Int32
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		time.Sleep(40 * time.Millisecond)
		json.NewEncoder(w).Encode(map[string]any{"image_base64": base64.StdEncoding.EncodeToString(b), "mime_type": "image/png", "request_id": "once"})
	}))
	defer provider.Close()
	configureImage(s, provider.URL)
	queueImage(t, s, a, mediaExercise(t, s))
	results := make(chan error, 2)
	for i := 0; i < 2; i++ {
		go func() { results <- s.processJob(context.Background()) }()
	}
	for i := 0; i < 2; i++ {
		if e := <-results; e != nil {
			t.Fatal(e)
		}
	}
	if calls.Load() != 1 {
		t.Fatal("duplicate paid call", calls.Load())
	}
	var reserved, spent int64
	s.Pool.QueryRow(context.Background(), "SELECT reserved_amount,spent_amount FROM image_budget_periods").Scan(&reserved, &spent)
	if reserved != 0 || spent != 60 {
		t.Fatal("ledger", reserved, spent)
	}
}
