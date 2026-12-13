package httpserver

import (
	"testing"
	"time"

	"inhealth/internal/platform"
)

func TestTodaySnapshotAndRecentProgress(t *testing.T) {
	s := testServer(t)
	u, _ := signup(t, s, "9876543210")
	other, _ := signup(t, s, "9876543211")
	createHabit := func(name, kind string, days []int, start string, target int) string {
		return trackCall(t, s, "POST", "/habits", u, map[string]any{
			"name": name, "kind": kind, "unit": "", "target_value": target,
			"weekdays": days, "start_date": start,
		}, 201)["id"].(string)
	}
	binary := createHabit("Friday walk", "binary", []int{5}, "2026-10-01", 1)
	numeric := createHabit("Daily movement", "count", []int{0, 1, 2, 3, 4, 5, 6}, "2026-10-01", 10)
	createHabit("Saturday only", "binary", []int{6}, "2026-10-01", 1)
	createHabit("Starts tomorrow", "binary", []int{0, 1, 2, 3, 4, 5, 6}, "2026-11-07", 1)
	archived := createHabit("Archived Friday", "binary", []int{5}, "2026-10-01", 1)
	s.Now = func() time.Time { return time.Date(2026, 11, 5, 19, 30, 0, 0, platform.IST) }
	trackCall(t, s, "POST", "/habits/"+archived+"/archive", u, map[string]any{"expected_version": 1}, 200)
	s.Now = func() time.Time { return time.Date(2026, 11, 6, 19, 30, 0, 0, platform.IST) }
	for _, log := range []struct {
		id, date string
		value    int
	}{
		{binary, "2026-10-30", 1}, {binary, "2026-11-06", 1},
		{numeric, "2026-11-05", 10}, {numeric, "2026-11-06", 5},
	} {
		trackCall(t, s, "PUT", "/habits/"+log.id+"/logs/"+log.date, u, map[string]any{"expected_version": 0, "value": log.value}, 200)
	}
	a := adminToken(t, s)
	ex := trackCall(t, s, "POST", "/admin/exercises", a, map[string]any{"name": "Walk", "instructions": "Walk", "difficulty": "beginner", "tracking_type": "duration"}, 201)
	eid := ex["id"].(string)
	trackCall(t, s, "POST", "/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 1}, 200)
	for _, date := range []string{"2026-11-01", "2026-11-06"} {
		wid := platform.NewID()
		trackCall(t, s, "PUT", "/workouts/"+wid, u, map[string]any{
			"expected_version": 0, "started_at": date + "T10:00:00+05:30",
			"exercises": []any{map[string]any{"exercise_id": eid, "sets": []any{map[string]any{"duration_seconds": 60}}}},
		}, 200)
		trackCall(t, s, "POST", "/workouts/"+wid+"/complete", u, map[string]any{"expected_version": 1, "finished_at": date + "T10:30:00+05:30"}, 200)
	}
	out := trackCall(t, s, "GET", "/today", u, nil, 200)
	if out["date"] != "2026-11-06" || out["timezone"] != "Asia/Kolkata" {
		t.Fatal(out)
	}
	if got := out["habit_totals"].(map[string]any); got["scheduled"] != float64(2) || got["completed"] != float64(1) {
		t.Fatal(got)
	}
	if len(out["habits"].([]any)) != 2 {
		t.Fatal("unscheduled habits on dashboard")
	}
	if out["workouts"].(map[string]any)["completed"] != float64(1) {
		t.Fatal("wrong today workouts")
	}
	recent, ok := out["recent_progress"].(map[string]any)
	if !ok {
		t.Fatal("Today is missing recent_progress")
	}
	if recent["from"] != "2026-10-31" || recent["to"] != "2026-11-07" || recent["active_days"] != float64(3) {
		t.Fatal(recent)
	}
	habits := recent["habits"].(map[string]any)
	if habits["scheduled"] != float64(9) || habits["completed"] != float64(2) {
		t.Fatal(habits)
	}
	workouts := recent["workouts"].(map[string]any)
	if workouts["completed"] != float64(2) || workouts["duration_seconds"] != float64(3600) {
		t.Fatal(workouts)
	}
	empty := trackCall(t, s, "GET", "/today", other, nil, 200)
	if len(empty["habits"].([]any)) != 0 || empty["recent_progress"].(map[string]any)["active_days"] != float64(0) {
		t.Fatal("dashboard leaked another account", empty)
	}
	// 18:30 UTC is the next IST date even though the UTC date has not changed.
	s.Now = func() time.Time { return time.Date(2026, 11, 6, 18, 30, 0, 0, time.UTC) }
	next := trackCall(t, s, "GET", "/today", u, nil, 200)
	if next["date"] != "2026-11-07" || next["habit_totals"].(map[string]any)["scheduled"] != float64(3) || next["habit_totals"].(map[string]any)["completed"] != float64(0) {
		t.Fatal("IST rollover failed", next)
	}
}
