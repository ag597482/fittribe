package httpserver

import (
	"context"
	"inhealth/internal/platform"
	"testing"
	"time"
)

func trackCall(t *testing.T, s *Server, method, path, token string, body any, want int) map[string]any {
	t.Helper()
	code, out := call(t, s, method, "/api/v1"+path, token, body)
	if code != want {
		t.Fatalf("%s %s: got %d want %d: %v", method, path, code, want, out)
	}
	return out
}
func TestTrackingHabitsOwnershipVersionsAndCurrentRules(t *testing.T) {
	s := testServer(t)
	u, _ := signup(t, s, "9876543210")
	other, _ := signup(t, s, "9876543211")
	h := trackCall(t, s, "POST", "/habits", u, map[string]any{"name": "Walk", "kind": "count", "unit": "steps", "target_value": 100, "weekdays": []int{0, 1, 2, 3, 4, 5, 6}, "start_date": "2026-10-01"}, 201)
	id := h["id"].(string)
	trackCall(t, s, "GET", "/habits/"+id, other, nil, 404)
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-06", u, map[string]any{"value": 100, "expected_version": 0}, 200)
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-11-06", u, map[string]any{"value": 200, "expected_version": 0}, 409)
	trackCall(t, s, "PUT", "/habits/"+id+"/logs/2026-10-01", u, map[string]any{"value": 100, "expected_version": 0}, 422)
	trackCall(t, s, "PATCH", "/habits/"+id, u, map[string]any{"target_value": 200, "expected_version": 1}, 200)
	out := trackCall(t, s, "GET", "/habits/"+id+"/logs?from=2026-11-06&to=2026-11-07", u, nil, 200)
	row := out["items"].([]any)[0].(map[string]any)
	if row["completed"] != false {
		t.Fatal("current target not applied", row)
	}
	trackCall(t, s, "POST", "/habits/"+id+"/archive", u, map[string]any{"expected_version": 2}, 200)
	trackCall(t, s, "POST", "/habits/"+id+"/archive", u, map[string]any{"expected_version": 2}, 200)
	trackCall(t, s, "GET", "/today", u, nil, 200)
	r := trackCall(t, s, "POST", "/reminders", u, map[string]any{"habit_id": id, "local_time": "09:00:00", "enabled": true}, 201)
	trackCall(t, s, "DELETE", "/reminders/"+r["id"].(string), other, map[string]any{"expected_version": 1}, 404)
	trackCall(t, s, "PUT", "/measurements/weight_kg/2026-11-06", u, map[string]any{"value": 70, "expected_version": 0}, 200)
	trackCall(t, s, "PUT", "/measurements/weight_kg/2026-11-06", u, map[string]any{"value": 71, "expected_version": 0}, 409)
}
func TestTrackingWorkoutTypedSetsCompletionAndArchive(t *testing.T) {
	s := testServer(t)
	u, _ := signup(t, s, "9876543210")
	other, _ := signup(t, s, "9876543211")
	a := adminToken(t, s)
	ex := trackCall(t, s, "POST", "/admin/exercises", a, map[string]any{"name": "Squat", "instructions": "Bend knees", "difficulty": "beginner", "tracking_type": "reps_load", "muscle_codes": []string{"legs"}, "equipment_codes": []string{}}, 201)
	eid := ex["id"].(string)
	trackCall(t, s, "POST", "/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 1}, 200)
	trackCall(t, s, "PUT", "/me/tracked-exercises/"+eid, u, map[string]any{}, 200)
	trackCall(t, s, "PUT", "/me/tracked-exercises/"+eid, u, map[string]any{}, 200)
	wid := platform.NewID()
	body := map[string]any{"expected_version": 0, "started_at": "2026-11-06T18:30:00+05:30", "exercises": []any{map[string]any{"exercise_id": eid, "sets": []any{map[string]any{"duration_seconds": 60}}}}}
	trackCall(t, s, "PUT", "/workouts/"+wid, u, body, 422)
	body["exercises"] = []any{map[string]any{"exercise_id": eid, "sets": []any{map[string]any{"reps": 8, "load_kg": 40}}}}
	trackCall(t, s, "PUT", "/workouts/"+wid, u, body, 200)
	trackCall(t, s, "GET", "/workouts/"+wid, other, nil, 404)
	trackCall(t, s, "PATCH", "/admin/exercises/"+eid, a, map[string]any{"expected_version": 2, "tracking_type": "duration"}, 409)
	finish := map[string]any{"expected_version": 1, "finished_at": "2026-11-06T19:00:00+05:30"}
	done := trackCall(t, s, "POST", "/workouts/"+wid+"/complete", u, finish, 200)
	again := trackCall(t, s, "POST", "/workouts/"+wid+"/complete", u, finish, 200)
	if done["version"] != again["version"] {
		t.Fatal("completion is not idempotent")
	}
	trackCall(t, s, "POST", "/admin/exercises/"+eid+"/archive", a, map[string]any{"expected_version": 2}, 200)
	trackCall(t, s, "GET", "/exercises/"+eid, u, nil, 404)
	body["expected_version"] = 2
	body["finished_at"] = "2026-11-06T19:01:00+05:30"
	trackCall(t, s, "PUT", "/workouts/"+wid+"/correction", u, body, 200)
	trackCall(t, s, "DELETE", "/me/tracked-exercises/"+eid, u, nil, 204)
	detail := trackCall(t, s, "GET", "/workouts/"+wid, u, nil, 200)
	if len(detail["exercises"].([]any)) != 1 {
		t.Fatal("deselect deleted history")
	}
	trackCall(t, s, "DELETE", "/workouts/"+wid, u, map[string]any{"expected_version": 2}, 409)
	trackCall(t, s, "DELETE", "/workouts/"+wid, u, map[string]any{"expected_version": 3}, 204)
}

func TestTrackingValidationPaginationAndRetries(t *testing.T) {
	s := testServer(t)
	u, _ := signup(t, s, "9876543210")
	a := adminToken(t, s)
	habit := map[string]any{"name": "Read", "kind": "binary", "unit": "", "target_value": 1, "weekdays": []int{5}, "start_date": "2026-11-01"}
	h := trackCall(t, s, "POST", "/habits", u, habit, 201)
	hid := h["id"].(string)
	habit["name"] = "Walk"
	trackCall(t, s, "POST", "/habits", u, habit, 201)
	first := trackCall(t, s, "GET", "/habits?limit=1", u, nil, 200)
	cursor := first["next_cursor"].(string)
	if cursor == "" {
		t.Fatal("missing page cursor")
	}
	second := trackCall(t, s, "GET", "/habits?limit=1&cursor="+cursor, u, nil, 200)
	if len(second["items"].([]any)) != 1 || second["next_cursor"] != "" {
		t.Fatal(second)
	}
	trackCall(t, s, "POST", "/habits", u, map[string]any{"name": "Bad", "kind": "binary", "target_value": 1, "weekdays": []int{1, 1}, "start_date": "2026-11-01"}, 422)
	trackCall(t, s, "PUT", "/habits/"+hid+"/logs/2026-11-06", u, map[string]any{"value": 2, "expected_version": 0}, 422)
	log := map[string]any{"value": 1, "expected_version": 0}
	one := trackCall(t, s, "PUT", "/habits/"+hid+"/logs/2026-11-06", u, log, 200)
	two := trackCall(t, s, "PUT", "/habits/"+hid+"/logs/2026-11-06", u, log, 200)
	if one["id"] != two["id"] || two["version"] != float64(1) {
		t.Fatal("natural key retry changed log")
	}
	trackCall(t, s, "DELETE", "/habits/"+hid+"/logs/2026-11-06", u, map[string]any{"expected_version": 2}, 409)
	trackCall(t, s, "DELETE", "/habits/"+hid+"/logs/2026-11-06", u, map[string]any{"expected_version": 1}, 204)
	r := trackCall(t, s, "POST", "/reminders", u, map[string]any{"habit_id": hid, "local_time": "06:05:00"}, 201)
	rid := r["id"].(string)
	trackCall(t, s, "PATCH", "/reminders/"+rid, u, map[string]any{"expected_version": 1, "local_time": "06:05:00Z"}, 422)
	trackCall(t, s, "PATCH", "/reminders/"+rid, u, map[string]any{"expected_version": 1, "enabled": false}, 200)
	trackCall(t, s, "DELETE", "/reminders/"+rid, u, map[string]any{"expected_version": 2}, 204)
	ex := trackCall(t, s, "POST", "/admin/exercises", a, map[string]any{"name": "Plank", "instructions": "Hold", "difficulty": "beginner", "tracking_type": "duration"}, 201)
	eid := ex["id"].(string)
	trackCall(t, s, "GET", "/exercises/"+eid, u, nil, 404)
	trackCall(t, s, "POST", "/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 1}, 200)
	wid := platform.NewID()
	body := map[string]any{"expected_version": 0, "started_at": "2026-11-06T18:00:00Z", "exercises": []any{}}
	trackCall(t, s, "PUT", "/workouts/"+wid, u, body, 422)
	body["started_at"] = "2026-11-06T18:00:00+05:30"
	empty := trackCall(t, s, "PUT", "/workouts/"+wid, u, body, 200)
	retry := trackCall(t, s, "PUT", "/workouts/"+wid, u, body, 200)
	if empty["version"] != retry["version"] {
		t.Fatal("draft retry changed version")
	}
	trackCall(t, s, "POST", "/workouts/"+wid+"/complete", u, map[string]any{"expected_version": 1, "finished_at": "2026-11-06T18:30:00+05:30"}, 422)
	body["expected_version"] = 1
	body["exercises"] = []any{map[string]any{"exercise_id": eid, "sets": []any{map[string]any{"duration_seconds": 60}}}}
	trackCall(t, s, "PUT", "/workouts/"+wid, u, body, 200)
	trackCall(t, s, "PATCH", "/admin/exercises/"+eid, a, map[string]any{"expected_version": 2, "name": "Renamed"}, 200)
	snapshot := trackCall(t, s, "GET", "/workouts/"+wid, u, nil, 200)["exercises"].([]any)[0].(map[string]any)
	if snapshot["name_snapshot"] != "Plank" {
		t.Fatal("history name mutated")
	}
	trackCall(t, s, "POST", "/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 999}, 409)
	trackCall(t, s, "DELETE", "/workouts/"+wid, u, map[string]any{"expected_version": 2}, 204)
	trackCall(t, s, "PATCH", "/admin/exercises/"+eid, a, map[string]any{"expected_version": 3, "tracking_type": "reps_only"}, 409)
	trackCall(t, s, "PUT", "/measurements/weight_kg/2026-11-07", u, map[string]any{"expected_version": 0, "value": 70}, 422)
	trackCall(t, s, "PUT", "/measurements/weight_kg/2026-11-06", u, map[string]any{"expected_version": 0, "value": 70}, 200)
	trackCall(t, s, "DELETE", "/measurements/weight_kg/2026-11-06", u, map[string]any{"expected_version": 1}, 204)
}

func TestTrackingRequiredFieldsAndConcurrentCompletion(t *testing.T) {
	s := testServer(t)
	u, uid := signup(t, s, "9876543210")
	a := adminToken(t, s)
	h := trackCall(t, s, "POST", "/habits", u, map[string]any{"name": "Read", "kind": "binary", "target_value": 1, "weekdays": []int{5}, "start_date": "2026-11-01"}, 201)
	hid := h["id"].(string)
	trackCall(t, s, "PUT", "/habits/"+hid+"/logs/2026-11-06", u, map[string]any{"value": 0}, 422)
	trackCall(t, s, "PUT", "/habits/"+hid+"/logs/2026-11-06", u, map[string]any{"expected_version": 0}, 422)
	trackCall(t, s, "PUT", "/measurements/weight_kg/2026-11-06", u, map[string]any{"value": 70}, 422)
	wid := platform.NewID()
	trackCall(t, s, "PUT", "/workouts/"+wid, u, map[string]any{"started_at": "2026-11-06T18:00:00+05:30"}, 422)
	ex := trackCall(t, s, "POST", "/admin/exercises", a, map[string]any{"name": "Pushup", "instructions": "Lower carefully", "difficulty": "beginner", "tracking_type": "reps_only"}, 201)
	eid := ex["id"].(string)
	trackCall(t, s, "POST", "/admin/exercises/"+eid+"/publish", a, map[string]any{"expected_version": 1}, 200)
	trackCall(t, s, "PUT", "/workouts/"+wid, u, map[string]any{"expected_version": 0, "started_at": "2026-11-06T18:00:00+05:30", "exercises": []any{map[string]any{"exercise_id": eid, "sets": []any{map[string]any{"reps": 8}}}}}, 200)
	results := make(chan int, 8)
	for i := 0; i < 8; i++ {
		go func() {
			code, _ := call(t, s, "POST", "/api/v1/workouts/"+wid+"/complete", u, map[string]any{"expected_version": 1, "finished_at": "2026-11-06T18:30:00+05:30"})
			results <- code
		}()
	}
	for i := 0; i < 8; i++ {
		if code := <-results; code != 200 {
			t.Fatal("concurrent completion", code)
		}
	}
	var events int
	if e := s.Pool.QueryRow(context.Background(), "SELECT count(*) FROM event_logs WHERE user_id=$1 AND entity_id=$2 AND event_type='workout.completed'", uid, wid).Scan(&events); e != nil || events != 1 {
		t.Fatal("completion audited more than once", events, e)
	}
	s.Now = func() time.Time { return time.Date(2026, 11, 14, 19, 30, 0, 0, platform.IST) }
	trackCall(t, s, "DELETE", "/workouts/"+wid, u, map[string]any{"expected_version": 2}, 422)
}
