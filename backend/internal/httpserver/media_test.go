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
	"testing"
)

func TestImageGenerationBudgetIdempotencyAndPublish(t *testing.T) {
	s := testServer(t)
	a := adminToken(t, s)
	var buf bytes.Buffer
	png.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 10, 10)))
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		json.NewEncoder(w).Encode(map[string]any{"image_base64": base64.StdEncoding.EncodeToString(buf.Bytes()), "mime_type": "image/png", "request_id": "provider-1"})
	}))
	defer provider.Close()
	s.Config.Image.Enabled = true
	s.Config.Image.Endpoint = provider.URL
	s.Config.Image.Model = "test"
	s.Config.Image.APIKey = "test-key"
	s.Config.Image.Currency = "INR"
	s.Config.Image.MonthlyLimit = 100
	s.Config.Image.RequestCost = 60
	var eid string
	e := s.Pool.QueryRow(context.Background(), "INSERT INTO exercises(name,instructions,difficulty,tracking_type) VALUES('Plank','Hold position','beginner','duration') RETURNING id").Scan(&eid)
	if e != nil {
		t.Fatal(e)
	}
	req := map[string]any{"request_id": platform.NewID(), "expected_version": 1, "prompt": "Anatomically correct plank illustration", "style": "simple"}
	code, out := call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/image-generations", a, req)
	if code != 202 {
		t.Fatalf("generation %d %v", code, out)
	}
	gid := out["id"].(string)
	code, again := call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/image-generations", a, req)
	if code != 202 || again["id"] != gid {
		t.Fatal("charged retry", again)
	}
	req["request_id"] = platform.NewID()
	if code, _ = call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/image-generations", a, req); code != 429 {
		t.Fatal("budget overrun", code)
	}
	if e = s.processJob(context.Background()); e != nil {
		t.Fatal(e)
	}
	code, out = call(t, s, "GET", "/api/v1/admin/image-generations/"+gid, a, nil)
	if code != 200 || out["status"] != "succeeded" {
		t.Fatal(out)
	}
	candidates := out["candidates"].([]any)
	asset := candidates[0].(map[string]any)["id"].(string)
	code, out = call(t, s, "POST", "/api/v1/admin/image-generations/"+gid+"/approve", a, map[string]any{"candidate_asset_id": asset, "expected_version": 1})
	if code != 200 {
		t.Fatal(out)
	}
	var live *string
	s.Pool.QueryRow(context.Background(), "SELECT published_media_asset_id::text FROM exercises WHERE id=$1", eid).Scan(&live)
	if live != nil {
		t.Fatal("approval published image")
	}
	code, out = call(t, s, "POST", "/api/v1/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 2})
	if code != 200 {
		t.Fatal(out)
	}
}
