package httpserver

import "testing"

func TestMVPRoutesExcludeDeferredFeatures(t *testing.T) {
	old := testServer(t)
	old.Config.App.MVPOnly = true
	s := New(Config{Pool: old.Pool, Settings: old.Config})
	s.Now = old.Now
	defer s.Close()
	user, _ := signup(t, s, "9876543210")
	for _, path := range []string{"/peer-connections", "/peer-invites", "/reports", "/admin/image-generations", "/admin/reports", "/media/00000000-0000-4000-8000-000000000000/content"} {
		code, _ := call(t, s, "GET", "/api/v1"+path, user, nil)
		if code != 404 {
			t.Errorf("deferred %s returned %d", path, code)
		}
	}
	for _, path := range []string{"/peer-invites", "/peer-connections", "/reports", "/admin/exercises/00000000-0000-4000-8000-000000000000/media-upload", "/admin/exercises/00000000-0000-4000-8000-000000000000/image-generations"} {
		code, _ := call(t, s, "POST", "/api/v1"+path, user, map[string]any{})
		if code != 404 {
			t.Errorf("deferred mutation %s returned %d", path, code)
		}
	}
	for _, path := range []string{"/today", "/exercises", "/habits"} {
		trackCall(t, s, "GET", path, user, nil, 200)
	}
	trackCall(t, s, "GET", "/admin/exercises", user, nil, 403)
}
