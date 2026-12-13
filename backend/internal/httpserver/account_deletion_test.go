package httpserver

import (
	"bytes"
	"context"
	"inhealth/internal/platform"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestAccountDeletionValidation(t *testing.T) {
	s := testServer(t)
	token, uid := signup(t, s, "9876543210")
	for _, tc := range []struct {
		name, token string
		body        any
		status      int
	}{
		{"unauthenticated", "", map[string]any{"current_password": "user-password-123", "confirmation": "DELETE"}, 401},
		{"wrong password", token, map[string]any{"current_password": "wrong-password", "confirmation": "DELETE"}, 403},
		{"no confirmation", token, map[string]any{"current_password": "user-password-123"}, 422},
		{"wrong confirmation", token, map[string]any{"current_password": "user-password-123", "confirmation": "delete"}, 422},
		{"no password", token, map[string]any{"confirmation": "DELETE"}, 422},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if code, out := call(t, s, "DELETE", "/api/v1/auth/account", tc.token, tc.body); code != tc.status {
				t.Fatalf("got %d %v", code, out)
			}
		})
	}
	var count int
	if err := s.Pool.QueryRow(context.Background(), "SELECT count(*) FROM users WHERE id=$1", uid).Scan(&count); err != nil || count != 1 {
		t.Fatalf("validation removed user: %d %v", count, err)
	}
}

func TestAccountDeletionPurgesPersonalData(t *testing.T) {
	s := testServer(t)
	ctx := context.Background()
	token, uid := signup(t, s, "9876543210")
	other, peer := signup(t, s, "9876543211")
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := s.Pool.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	habit, workout, exercise, we, summary, invite, connection, report := platform.NewID(), platform.NewID(), platform.NewID(), platform.NewID(), platform.NewID(), platform.NewID(), platform.NewID(), platform.NewID()
	exec("INSERT INTO habits(id,user_id,name,kind,unit,weekdays,target_value,start_date) VALUES($1,$2,'private habit','binary','times','{1}',1,'2026-11-02')", habit, uid)
	exec("INSERT INTO habit_logs(habit_id,user_id,local_date,value) VALUES($1,$2,'2026-11-02',1)", habit, uid)
	exec("INSERT INTO reminders(user_id,habit_id,local_time) VALUES($1,$2,'08:00')", uid, habit)
	exec("INSERT INTO exercises(id,name,instructions,difficulty,tracking_type) VALUES($1,'Shared catalog','Test','beginner','reps_only')", exercise)
	exec("INSERT INTO workout_sessions(id,user_id,started_at) VALUES($1,$2,now())", workout, uid)
	exec("INSERT INTO workout_exercises(id,session_id,user_id,exercise_id,name_snapshot,tracking_type_snapshot,sort_order) VALUES($1,$2,$3,$4,'Test','reps_only',0)", we, workout, uid, exercise)
	exec("INSERT INTO workout_sets(workout_exercise_id,user_id,set_number,reps) VALUES($1,$2,1,10)", we, uid)
	exec("INSERT INTO tracked_exercises(user_id,exercise_id) VALUES($1,$3),($2,$3)", uid, peer, exercise)
	exec("INSERT INTO measurements(user_id,metric,local_date,value) VALUES($1,'weight_kg','2026-11-02',70),($2,'weight_kg','2026-11-02',80)", uid, peer)
	exec("INSERT INTO summary_snapshots(id,user_id,request_id,week_start,period_end_exclusive,generated_at,source_as_of,saved_at,status,payload_json) VALUES($1,$2,gen_random_uuid(),'2026-11-02','2026-11-09',now(),now(),now(),'saved','{\"private\":70}')", summary, uid)
	exec("INSERT INTO summary_snapshots(user_id,request_id,week_start,period_end_exclusive,generated_at,source_as_of,expires_at,status,payload_json) VALUES($1,gen_random_uuid(),'2026-11-02','2026-11-09',now(),now(),now()+interval '1 day','preview','{}')", uid)
	exec("INSERT INTO peer_invites(id,inviter_id,token_hash,expires_at,redeemed_by) VALUES($1,$2,'peer-invite',now(),$3)", invite, peer, uid)
	exec("INSERT INTO peer_invites(inviter_id,token_hash,expires_at) VALUES($1,'own-invite',now())", uid)
	exec("INSERT INTO peer_connections(id,user_a_id,user_b_id,requested_by,status) VALUES($1,LEAST($2::uuid,$3::uuid),GREATEST($2::uuid,$3::uuid),$2,'accepted')", connection, uid, peer)
	exec("INSERT INTO peer_sharing(connection_id,owner_id,share_active_days) VALUES($1,$2,true),($1,$3,true)", connection, uid, peer)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($2,$1)", uid, peer)
	exec("INSERT INTO abuse_reports(id,reporter_id,reported_user_id,reason_code,details) VALUES($1,$2,$3,'other','private report')", report, peer, uid)
	exec("INSERT INTO event_logs(actor_type,actor_id,event_type,entity_type,entity_id) VALUES('admin','owner','report.resolved','report',$1)", report)
	exec("INSERT INTO event_logs(user_id,actor_type,actor_id,event_type,entity_type,entity_id) VALUES($1::uuid,'user',$1::text,'peer.sharing_changed','peer_connection',$2)", peer, connection)
	exec("INSERT INTO event_logs(user_id,actor_type,actor_id,event_type,entity_type,entity_id) VALUES($1::uuid,'user',$1::text,'peer.invite_created','peer_invite',$2)", peer, invite)
	exec("INSERT INTO event_logs(actor_type,event_type,entity_type,meta_data) VALUES('system','test.reference','user',jsonb_build_object('nested',jsonb_build_object('user_id',$1::text)))", uid)
	for _, sql := range []string{"UPDATE event_logs SET event_type='tampered' WHERE user_id=$1", "DELETE FROM event_logs WHERE user_id=$1"} {
		if _, err := s.Pool.Exec(ctx, sql, peer); err == nil {
			t.Fatal("audit modification allowed before deletion")
		}
	}
	req := httptest.NewRequest("DELETE", "/api/v1/auth/account", bytes.NewBufferString(`{"current_password":"user-password-123","confirmation":"DELETE"}`))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", "https://app.example.test")
	req.AddCookie(&http.Cookie{Name: "in_health_user", Value: token})
	w := httptest.NewRecorder()
	s.Handler.ServeHTTP(w, req)
	if w.Code != 204 || w.Body.Len() != 0 {
		t.Fatalf("delete: %d %s", w.Code, w.Body.String())
	}
	cookies := w.Result().Cookies()
	if len(cookies) == 0 || cookies[len(cookies)-1].Name != "in_health_user" || cookies[len(cookies)-1].MaxAge != -1 {
		t.Fatalf("cookie not cleared: %v", cookies)
	}
	for _, table := range []string{"habits", "habit_logs", "reminders", "workout_sessions", "workout_exercises", "workout_sets", "summary_snapshots", "peer_invites", "peer_connections", "peer_sharing", "user_blocks", "abuse_reports"} {
		var n int
		if err := s.Pool.QueryRow(ctx, "SELECT count(*) FROM "+table).Scan(&n); err != nil || n != 0 {
			t.Errorf("%s retains %d rows: %v", table, n, err)
		}
	}
	for _, table := range []string{"users", "measurements", "tracked_exercises", "exercises"} {
		var n int
		if err := s.Pool.QueryRow(ctx, "SELECT count(*) FROM "+table).Scan(&n); err != nil || n != 1 {
			t.Errorf("%s expected surviving peer/catalog row, got %d: %v", table, n, err)
		}
	}
	var n int
	if err := s.Pool.QueryRow(ctx, "SELECT count(*) FROM event_logs").Scan(&n); err != nil || n != 1 {
		t.Errorf("only peer signup audit should remain: %d %v", n, err)
	}
	for _, sql := range []string{"UPDATE event_logs SET event_type='tampered'", "DELETE FROM event_logs"} {
		if _, err := s.Pool.Exec(ctx, sql); err == nil {
			t.Error("audit append-only guard disabled after deletion")
		}
	}
	for _, path := range []string{"/api/v1/auth/status", "/api/v1/me"} {
		if code, _ := call(t, s, "GET", path, token, nil); code != 401 {
			t.Errorf("old credential accepted: %d", code)
		}
	}
	if code, _ := call(t, s, "GET", "/api/v1/me", other, nil); code != 200 {
		t.Errorf("peer credential invalidated: %d", code)
	}
	if code, _ := call(t, s, "POST", "/api/v1/auth/login", "", map[string]any{"phone": "9876543210", "password": "user-password-123"}); code != 401 {
		t.Errorf("deleted user can login: %d", code)
	}
}

func TestAccountDeletionRestrictedCredential(t *testing.T) {
	s := testServer(t)
	_, uid := signup(t, s, "9876543210")
	if _, err := s.Pool.Exec(context.Background(), "UPDATE users SET must_change_password=true,credential_version=2 WHERE id=$1", uid); err != nil {
		t.Fatal(err)
	}
	token, err := s.issue(Principal{uid, "user", "password_change", 2})
	if err != nil {
		t.Fatal(err)
	}
	if code, out := call(t, s, "DELETE", "/api/v1/auth/account", token, map[string]any{"current_password": "user-password-123", "confirmation": "DELETE"}); code != 204 {
		t.Fatalf("restricted deletion: %d %v", code, out)
	}
}

// Wait for a real database lock instead of relying on a request timing guess.
func deletionWaitBlocked(t *testing.T, s *Server, blocker int) int {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		var pid int
		err := s.Pool.QueryRow(context.Background(), "SELECT pid FROM pg_stat_activity WHERE $1::int = ANY(pg_blocking_pids(pid)) LIMIT 1", blocker).Scan(&pid)
		if err == nil {
			return pid
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("request did not reach expected database lock")
	return 0
}

func TestAccountDeletionCannotLeaveConcurrentUnblockAudit(t *testing.T) {
	s := testServer(t)
	ctx := context.Background()
	token, uid := signup(t, s, "9876543210")
	peerToken, peer := signup(t, s, "9876543211")
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if err = peerLock(ctx, tx, uid, peer); err != nil {
		t.Fatal(err)
	}
	var blocker int
	if err = tx.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&blocker); err != nil {
		t.Fatal(err)
	}
	unblock := make(chan int, 1)
	go func() { code, _ := call(t, s, "DELETE", "/api/v1/blocks/"+uid, peerToken, nil); unblock <- code }()
	waitingPeer := deletionWaitBlocked(t, s, blocker)
	deletion := make(chan int, 1)
	go func() {
		code, _ := call(t, s, "DELETE", "/api/v1/auth/account", token, map[string]any{"current_password": "user-password-123", "confirmation": "DELETE"})
		deletion <- code
	}()
	// Deletion must serialize behind the peer operation's reference to the user.
	// Before the fix it completed early, letting an audit recreate a deleted UUID.
	deadline := time.Now().Add(5 * time.Second)
	early := 0
	blocked := false
	for time.Now().Before(deadline) {
		select {
		case early = <-deletion:
		default:
		}
		if early != 0 {
			break
		}
		if err = s.Pool.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE $1::int = ANY(pg_blocking_pids(pid)))", waitingPeer).Scan(&blocked); err != nil {
			t.Fatal(err)
		}
		if blocked {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err = tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if code := <-unblock; code != 200 {
		t.Errorf("unblock: %d", code)
	}
	if early == 0 {
		early = <-deletion
	}
	if early != 204 {
		t.Errorf("delete: %d", early)
	}
	if !blocked {
		t.Error("account deletion did not serialize with peer audit writer")
	}
	var n int
	if err = s.Pool.QueryRow(ctx, "SELECT count(*) FROM event_logs WHERE entity_id=$1 OR user_id=$1 OR actor_id=$1::text", uid).Scan(&n); err != nil || n != 0 {
		t.Errorf("concurrent event survived: %d %v", n, err)
	}
}

func TestAccountDeletionRevalidatesAfterLock(t *testing.T) {
	s := testServer(t)
	ctx := context.Background()
	token, uid := signup(t, s, "9876543210")
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "UPDATE users SET credential_version=credential_version+1 WHERE id=$1", uid); err != nil {
		t.Fatal(err)
	}
	var blocker int
	if err = tx.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&blocker); err != nil {
		t.Fatal(err)
	}
	result := make(chan int, 1)
	go func() {
		code, _ := call(t, s, "DELETE", "/api/v1/auth/account", token, map[string]any{"current_password": "user-password-123", "confirmation": "DELETE"})
		result <- code
	}()
	deletionWaitBlocked(t, s, blocker)
	if err = tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if code := <-result; code != 401 {
		t.Fatalf("credential changed while waiting accepted: %d", code)
	}
	var n int
	if err = s.Pool.QueryRow(ctx, "SELECT count(*) FROM users WHERE id=$1", uid).Scan(&n); err != nil || n != 1 {
		t.Fatalf("user removed: %d %v", n, err)
	}
}

func TestAccountDeletionAuditContextCannotBeSpoofed(t *testing.T) {
	s := testServer(t)
	ctx := context.Background()
	_, uid := signup(t, s, "9876543210")
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "SELECT set_config('in_health.erasing_user',$1,true), set_config('in_health.erasing_entities',$2,true)", uid, "{"+uid+"}"); err != nil {
		t.Fatal(err)
	}
	if _, err = tx.Exec(ctx, "DELETE FROM event_logs WHERE user_id=$1", uid); err == nil {
		t.Fatal("direct audit deletion bypassed append-only guard")
	}
}

func TestAccountDeletionIsAtomicAndBlocksNewPersonalRows(t *testing.T) {
	s := testServer(t)
	ctx := context.Background()
	_, uid := signup(t, s, "9876543210")
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "DELETE FROM users WHERE id=$1", uid); err != nil {
		t.Fatal(err)
	}
	var blocker int
	if err = tx.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&blocker); err != nil {
		t.Fatal(err)
	}
	inserted := make(chan error, 1)
	go func() {
		_, err := s.Pool.Exec(ctx, "INSERT INTO measurements(user_id,metric,local_date,value) VALUES($1,'weight_kg','2026-11-02',70)", uid)
		inserted <- err
	}()
	deletionWaitBlocked(t, s, blocker)
	if err = tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err = <-inserted; err == nil {
		t.Fatal("concurrent write recreated personal row after deletion")
	}
	// A failed/rolled-back erasure restores both the account and its audit data.
	_, uid = signup(t, s, "9876543210")
	tx, err = s.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "DELETE FROM users WHERE id=$1", uid); err != nil {
		t.Fatal(err)
	}
	if err = tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	var n int
	if err = s.Pool.QueryRow(ctx, "SELECT count(*) FROM users WHERE id=$1", uid).Scan(&n); err != nil || n != 1 {
		t.Fatalf("rollback lost account: %d %v", n, err)
	}
	if err = s.Pool.QueryRow(ctx, "SELECT count(*) FROM event_logs WHERE user_id=$1", uid).Scan(&n); err != nil || n != 1 {
		t.Fatalf("rollback lost audit: %d %v", n, err)
	}
}

func TestAccountDeletionUsesAuthRateLimit(t *testing.T) {
	s := testServer(t)
	token, _ := signup(t, s, "9876543210")
	for attempt := 0; attempt < 39; attempt++ {
		if code, _ := call(t, s, "DELETE", "/api/v1/auth/account", token, map[string]any{}); code != 422 {
			t.Fatalf("attempt %d: %d", attempt, code)
		}
	}
	if code, _ := call(t, s, "DELETE", "/api/v1/auth/account", token, map[string]any{"current_password": "user-password-123", "confirmation": "DELETE"}); code != 429 {
		t.Fatalf("not rate limited: %d", code)
	}
}
