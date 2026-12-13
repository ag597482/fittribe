package httpserver

import (
	"testing"
	"time"

	"inhealth/internal/platform"
)

func TestHabitLifecycleScheduleStreakAndArchive(t *testing.T) {
	s := testServer(t)
	u, _ := signup(t, s, "9876543210")
	other, _ := signup(t, s, "9876543211")
	h := trackCall(t, s, "POST", "/habits", u, map[string]any{
		"name": "Water", "kind": "count", "unit": "ml", "target_value": 1000,
		"weekdays": []int{1, 3, 5}, "start_date": "2026-11-02",
	}, 201)
	id := h["id"].(string)
	checkStreak := func(want float64) {
		t.Helper()
		got := trackCall(t, s, "GET", "/habits/"+id, u, nil, 200)
		if got["streak"] != want {
			t.Fatalf("streak: got %v, want %v", got["streak"], want)
		}
	}
	for _, date := range []string{"2026-11-02", "2026-11-04"} {
		trackCall(t, s, "PUT", "/habits/"+id+"/logs/"+date, u, map[string]any{"value": 1000, "expected_version": 0}, 200)
	}
	checkStreak(2) // Rest days and an unfinished Friday do not break the streak.
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-06", u, map[string]any{"value": 500, "expected_version": 0}, 200)
	checkStreak(2)
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-06", u, map[string]any{"value": 1000, "expected_version": 1}, 200)
	checkStreak(3)
	trackCall(t, s, "PATCH", "/habits/"+id, u, map[string]any{"name": "Hydration", "target_value": 2000, "expected_version": 1}, 200)
	checkStreak(0) // Current targets govern recorded completion, without changing totals.
	trackCall(t, s, "PATCH", "/habits/"+id, u, map[string]any{"name": "Stale edit", "expected_version": 1}, 409)
	trackCall(t, s, "PATCH", "/habits/"+id, other, map[string]any{"name": "Other edit", "expected_version": 2}, 404)
	trackCall(t, s, "GET", "/habits/"+id+"/logs", other, nil, 404)
	trackCall(t, s, "PATCH", "/habits/"+id, u, map[string]any{"target_value": 1000, "weekdays": []int{2, 4}, "expected_version": 2}, 200)
	checkStreak(0) // Missing scheduled Thursday breaks the streak.
	trackCall(t, s, "PATCH", "/habits/"+id, u, map[string]any{"weekdays": []int{1, 3, 5}, "expected_version": 3}, 200)
	checkStreak(3)
	archived := trackCall(t, s, "POST", "/habits/"+id+"/archive", u, map[string]any{"expected_version": 4}, 200)
	if archived["archived_from_date"] != "2026-11-07" {
		t.Fatal(archived)
	}
	trackCall(t, s, "PATCH", "/habits/"+id, u, map[string]any{"name": "Archived edit", "expected_version": 5}, 409)
	// The final day's entry is still editable after requesting archive.
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-06", u, map[string]any{"value": 0, "expected_version": 2}, 200)
	checkStreak(2)
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-06", u, map[string]any{"value": 1000, "expected_version": 3}, 200)
	s.Now = func() time.Time { return time.Date(2026, 11, 9, 10, 0, 0, 0, platform.IST) }
	checkStreak(3)
	today := trackCall(t, s, "GET", "/today", u, nil, 200)
	if len(today["habits"].([]any)) != 0 {
		t.Fatal("archived habit remained scheduled", today)
	}
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-09", u, map[string]any{"value": 1000, "expected_version": 0}, 422)
	logs := trackCall(t, s, "GET", "/habits/"+id+"/logs", u, nil, 200)["items"].([]any)
	if len(logs) != 3 {
		t.Fatal("archive removed history", logs)
	}
	for _, entry := range logs {
		if entry.(map[string]any)["value"] != float64(1000) {
			t.Fatal("editing target changed recorded total", entry)
		}
	}
}
