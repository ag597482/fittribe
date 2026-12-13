package httpserver

import (
	"context"
	"encoding/json"
	"strings"
	"sync"
	"testing"
)

func TestPhoneInvitationConsent(t *testing.T) {
	s := testServer(t)
	a, aid := signup(t, s, "9876543210")
	b, bid := signup(t, s, "8317011001")
	outsider, _ := signup(t, s, "9876543212")
	code, out := call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "+91 83170 11001"})
	if code != 201 || out["status"] != "pending" || out["requested_by"] != aid {
		t.Fatalf("send: %d %v", code, out)
	}
	cid := str(out, "id")
	for _, token := range []string{a, b} {
		code, out = call(t, s, "GET", "/api/v1/peer-connections", token, nil)
		items := out["items"].([]any)
		if code != 200 || len(items) != 1 {
			t.Fatalf("inbox: %d %v", code, out)
		}
		raw, _ := json.Marshal(out)
		if strings.Contains(string(raw), "phone") {
			t.Fatal("phone disclosed", out)
		}
	}
	for _, token := range []string{a, outsider} {
		code, _ = call(t, s, "POST", "/api/v1/peer-connections/"+cid+"/accept", token, map[string]any{})
		if code != 403 && code != 404 {
			t.Fatal("unauthorized acceptance", code)
		}
	}
	if code, _ = call(t, s, "GET", "/api/v1/peers/"+aid+"/progress?week_start=2026-11-02", b, nil); code != 404 {
		t.Fatal("pending progress visible", code)
	}
	if code, out = call(t, s, "POST", "/api/v1/peer-connections/"+cid+"/accept", b, map[string]any{}); code != 200 {
		t.Fatal(code, out)
	}
	code, out = call(t, s, "GET", "/api/v1/peers/"+aid+"/progress?week_start=2026-11-02", b, nil)
	if code != 200 || len(out["metrics"].(map[string]any)) != 0 {
		t.Fatal("sharing enabled by acceptance", code, out)
	}
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "8317011001"}); code != 409 {
		t.Fatal("accepted duplicate", code)
	}
	var count int
	if e := s.Pool.QueryRow(context.Background(), "SELECT count(*) FROM peer_sharing WHERE connection_id=$1 AND owner_id IN ($2,$3)", cid, aid, bid).Scan(&count); e != nil || count != 2 {
		t.Fatal(count, e)
	}
	var metadata string
	if e := s.Pool.QueryRow(context.Background(), "SELECT meta_data::text FROM event_logs WHERE event_type='peer.invitation_sent'").Scan(&metadata); e != nil || metadata != "{}" {
		t.Fatal("audit", metadata, e)
	}
}

func TestPhoneInvitationValidationAndUnavailable(t *testing.T) {
	s := testServer(t)
	a, _ := signup(t, s, "9876543210")
	b, bid := signup(t, s, "9876543211")
	for _, number := range []string{"", "123", "+14155552671", "9876543210"} {
		if code, out := call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": number}); code != 422 {
			t.Fatal(number, code, out)
		}
	}
	if code, _ := call(t, s, "POST", "/api/v1/peer-connections", "", map[string]any{"phone": "9876543211"}); code != 401 {
		t.Fatal(code)
	}
	code, missing := call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543212"})
	if code != 404 {
		t.Fatal(code, missing)
	}
	call(t, s, "PUT", "/api/v1/blocks/"+bid, a, map[string]any{})
	code, hidden := call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543211"})
	if code != 404 || hidden["error"].(map[string]any)["message"] != missing["error"].(map[string]any)["message"] {
		t.Fatal("block disclosed", code, hidden)
	}
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections", b, map[string]any{"phone": "9876543210"}); code != 404 {
		t.Fatal("reverse block", code)
	}
	call(t, s, "DELETE", "/api/v1/blocks/"+bid, a, nil)
	s.Pool.Exec(context.Background(), "UPDATE users SET status='suspended' WHERE id=$1", bid)
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543211"}); code != 404 {
		t.Fatal("suspended", code)
	}
}

func TestPhoneInvitationDuplicateReinviteAndRate(t *testing.T) {
	s := testServer(t)
	a, aid := signup(t, s, "9876543210")
	b, _ := signup(t, s, "9876543211")
	code, out := call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543211"})
	if code != 201 {
		t.Fatal(code, out)
	}
	cid := str(out, "id")
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543211"}); code != 409 {
		t.Fatal("duplicate", code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections", b, map[string]any{"phone": "9876543210"}); code != 409 {
		t.Fatal("crossed invite", code)
	}
	call(t, s, "POST", "/api/v1/peer-connections/"+cid+"/reject", b, map[string]any{})
	code, out = call(t, s, "POST", "/api/v1/peer-connections", b, map[string]any{"phone": "9876543210"})
	if code != 201 || str(out, "id") != cid || out["requested_by"] == aid {
		t.Fatal("reinvite", code, out)
	}
	for i := 0; i < 20; i++ {
		call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543212"})
	}
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections", a, map[string]any{"phone": "9876543212"}); code != 429 {
		t.Fatal("unlimited lookup", code)
	}
}

func TestPhoneInvitationConcurrentPair(t *testing.T) {
	s := testServer(t)
	a, _ := signup(t, s, "9876543210")
	b, _ := signup(t, s, "9876543211")
	var wg sync.WaitGroup
	results := make(chan int, 2)
	for i, token := range []string{a, b} {
		wg.Add(1)
		go func(i int, token string) {
			defer wg.Done()
			target := []string{"9876543211", "9876543210"}[i]
			code, _ := call(t, s, "POST", "/api/v1/peer-connections", token, map[string]any{"phone": target})
			results <- code
		}(i, token)
	}
	wg.Wait()
	close(results)
	created, conflicts := 0, 0
	for code := range results {
		if code == 201 {
			created++
		}
		if code == 409 {
			conflicts++
		}
	}
	if created != 1 || conflicts != 1 {
		t.Fatal("crossed writes", created, conflicts)
	}
}

func TestPhoneInvitationPendingQuota(t *testing.T) {
 s:=testServer(t);token,uid:=signup(t,s,"9876543210");signup(t,s,"9876543211")
 ctx:=context.Background()
 _,e:=s.Pool.Exec(ctx,`WITH inserted AS (
 INSERT INTO users(display_name,phone_e164,password_hash)
 SELECT 'Peer', '+9199000000'||lpad(i::text,2,'0'), $2 FROM generate_series(1,20) i RETURNING id)
 INSERT INTO peer_connections(user_a_id,user_b_id,requested_by,status)
 SELECT LEAST(id,$1::uuid),GREATEST(id,$1::uuid),$1,'pending' FROM inserted`,uid,s.Config.Admin.PasswordHash)
 if e!=nil {t.Fatal(e)}
 if code,out:=call(t,s,"POST","/api/v1/peer-connections",token,map[string]any{"phone":"9876543211"});code!=429 {t.Fatal("pending quota",code,out)}
}
