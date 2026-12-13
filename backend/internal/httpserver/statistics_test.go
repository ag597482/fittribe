package httpserver

import (
	"context"
	"inhealth/internal/platform"
	"testing"
 "time"
)

func TestSummarySnapshotIsImmutableAndOwned(t *testing.T) {
	s := testServer(t)
	token, uid := signup(t, s, "9876543210")
	other, _ := signup(t, s, "9876543211")
	ctx := context.Background()
	var h string
	e := s.Pool.QueryRow(ctx, "INSERT INTO habits(user_id,name,kind,unit,weekdays,target_value,start_date) VALUES($1,'Water','count','mL',ARRAY[0,1,2,3,4,5,6],2,'2026-11-02') RETURNING id", uid).Scan(&h)
	if e != nil {
		t.Fatal(e)
	}
	s.Pool.Exec(ctx, "INSERT INTO habit_logs(habit_id,user_id,local_date,value) VALUES($1,$2,'2026-11-03',2)", h, uid)
	req := map[string]any{"request_id": platform.NewID(), "week_start": "2026-11-02"}
	code, out := call(t, s, "POST", "/api/v1/summaries/preview", token, req)
	if code != 201 {
		t.Fatalf("preview %d %v", code, out)
	}
	sid := out["id"].(string)
	if code, out = call(t, s, "POST", "/api/v1/summaries/"+sid+"/save", token, map[string]any{}); code != 200 {
		t.Fatal(out)
	}
	before := out["payload"].(map[string]any)["habits"].(map[string]any)["completed"]
	s.Pool.Exec(ctx, "UPDATE habits SET target_value=3 WHERE id=$1", h)
	code, out = call(t, s, "GET", "/api/v1/summaries/"+sid, token, nil)
	if code != 200 || out["payload"].(map[string]any)["habits"].(map[string]any)["completed"] != before {
		t.Fatal("snapshot changed", out)
	}
	if code, _ = call(t, s, "GET", "/api/v1/summaries/"+sid, other, nil); code != 404 {
		t.Fatal("summary leaked", code)
	}
	code, out = call(t, s, "GET", "/api/v1/progress?from=2026-11-02&to=2026-11-07", token, nil)
	if code != 200 || out["habits"].(map[string]any)["completed"] != float64(0) {
		t.Fatal("live stats not current", out)
	}
	if code, out = call(t, s, "POST", "/api/v1/summaries/preview", token, req); code != 201 || out["id"] != sid {
		t.Fatal("preview idempotency", out)
	}
	req["week_start"] = "2026-10-26"
	if code, _ = call(t, s, "POST", "/api/v1/summaries/preview", token, req); code != 409 {
		t.Fatal("request reuse", code)
	}
}

func TestConcurrentSummaryRequest(t *testing.T) {
	s := testServer(t)
	token, _ := signup(t, s, "9876543210")
	req := map[string]any{"request_id": platform.NewID(), "week_start": "2026-11-02"}
	results := make(chan string, 8)
	for i := 0; i < 8; i++ {
		go func() {
			code, out := call(t, s, "POST", "/api/v1/summaries/preview", token, req)
			if code != 201 {
				results <- "failed"
				return
			}
			results <- out["id"].(string)
		}()
	}
	first := <-results
	if first == "failed" {
		t.Fatal("first request failed")
	}
	for i := 1; i < 8; i++ {
		if v := <-results; v != first {
			t.Fatalf("duplicate differs: %s vs %s", v, first)
		}
	}
}

func TestHabitStreakUsesCurrentSchedule(t *testing.T) {
	s := testServer(t)
	token, uid := signup(t, s, "9876543210")
	ctx := context.Background()
	var hid string
	s.Pool.QueryRow(ctx, "INSERT INTO habits(user_id,name,kind,unit,weekdays,target_value,start_date) VALUES($1,'Read','binary','',ARRAY[1,3,5],1,'2026-11-02') RETURNING id", uid).Scan(&hid)
	s.Pool.Exec(ctx, "INSERT INTO habit_logs(habit_id,user_id,local_date,value) VALUES($1,$2,'2026-11-02',1),($1,$2,'2026-11-04',1)", hid, uid)
	code, out := call(t, s, "GET", "/api/v1/habits/"+hid, token, nil)
	if code != 200 || out["streak"] != float64(2) {
		t.Fatalf("unfinished today should retain streak %d %v", code, out)
	}
}

func TestCurrentSundaySummaryRemainsPartial(t *testing.T){s:=testServer(t);token,_:=signup(t,s,"9876543210");s.Now=func()time.Time{return time.Date(2026,11,8,0,1,0,0,platform.IST)};code,out:=call(t,s,"POST","/api/v1/summaries/preview",token,map[string]any{"request_id":platform.NewID(),"week_start":"2026-11-02"});if code!=201||out["payload"].(map[string]any)["is_partial"]!=true{t.Fatal("Sunday week should be partial",out)};s.Now=func()time.Time{return time.Date(2026,11,9,0,0,0,0,platform.IST)};code,out=call(t,s,"POST","/api/v1/summaries/preview",token,map[string]any{"request_id":platform.NewID(),"week_start":"2026-11-02"});if code!=201||out["payload"].(map[string]any)["is_partial"]!=false{t.Fatal("past week should be complete",out)}}
