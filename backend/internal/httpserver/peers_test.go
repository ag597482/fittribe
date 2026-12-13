package httpserver

import ("testing";"context")

func TestInviteConsentAndBlock(t *testing.T) {
	s := testServer(t)
	a, aid := signup(t, s, "9876543210")
	b, bid := signup(t, s, "9876543211")
	code, out := call(t, s, "POST", "/api/v1/peer-invites", a, map[string]any{})
	if code != 201 {
		t.Fatalf("invite %d %v", code, out)
	}
	secret := out["token"]
	code, out = call(t, s, "POST", "/api/v1/peer-invites/redeem", b, map[string]any{"token": secret})
	if code != 201 {
		t.Fatal(code, out)
	}
	cid := out["id"].(string)
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections/"+cid+"/accept", b, map[string]any{}); code != 403 {
		t.Fatal("requester accepted own request", code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/peer-connections/"+cid+"/accept", a, map[string]any{}); code != 200 {
		t.Fatal(code)
	}
	code, out = call(t, s, "GET", "/api/v1/peers/"+aid+"/progress?week_start=2026-11-02", b, nil)
	if code != 200 {
		t.Fatal(code, out)
	}
	if len(out["metrics"].(map[string]any)) != 0 {
		t.Fatal("default shares data", out)
	}
	if code, _ = call(t, s, "PUT", "/api/v1/peer-connections/"+cid+"/sharing", a, map[string]any{"share_habit_rate": true, "share_workout_count": false, "share_active_days": false}); code != 200 {
		t.Fatal(code)
	}
	code, out = call(t, s, "GET", "/api/v1/peers/"+aid+"/progress?week_start=2026-11-02", b, nil)
	if code != 200 || len(out["metrics"].(map[string]any)) != 1 {
		t.Fatal("projection", out)
	}
	if code, _ = call(t, s, "PUT", "/api/v1/blocks/"+bid, a, map[string]any{}); code != 200 {
		t.Fatal(code)
	}
	if code, _ = call(t, s, "GET", "/api/v1/peers/"+aid+"/progress?week_start=2026-11-02", b, nil); code != 404 {
		t.Fatal("blocked access", code)
	}
	if code, _ = call(t, s, "DELETE", "/api/v1/blocks/"+bid, a, nil); code != 200 {
		t.Fatal(code)
	}
	if code, _ = call(t, s, "GET", "/api/v1/peers/"+aid+"/progress?week_start=2026-11-02", b, nil); code != 404 {
		t.Fatal("unblock restored sharing", code)
	}
	if code, _ = call(t, s, "POST", "/api/v1/peer-invites/redeem", b, map[string]any{"token": secret}); code != 410 {
		t.Fatal("reused invite", code)
	}
}

func TestUppercaseBlockCannotRestoreSharing(t *testing.T){s:=testServer(t);ctx:=context.Background();a:="a0000000-0000-4000-8000-000000000001";b:="b0000000-0000-4000-8000-000000000002";_,e:=s.Pool.Exec(ctx,"INSERT INTO users(id,display_name,phone_e164,password_hash) VALUES($1,'A','+919876543210',$3),($2,'B','+919876543211',$3)",a,b,s.Config.Admin.PasswordHash);if e!=nil{t.Fatal(e)};var cid string;s.Pool.QueryRow(ctx,"INSERT INTO peer_connections(user_a_id,user_b_id,requested_by,status) VALUES($1,$2,$2,'accepted') RETURNING id",a,b).Scan(&cid);s.Pool.Exec(ctx,"INSERT INTO peer_sharing(connection_id,owner_id,share_active_days) VALUES($1,$2,true),($1,$3,true)",cid,a,b);token,_:=s.issue(Principal{a,"user","full",1});other,_:=s.issue(Principal{b,"user","full",1});if code,out:=call(t,s,"PUT","/api/v1/blocks/B0000000-0000-4000-8000-000000000002",token,map[string]any{});code!=200{t.Fatal(out)};if code,out:=call(t,s,"DELETE","/api/v1/blocks/"+b,token,nil);code!=200{t.Fatal(out)};if code,out:=call(t,s,"GET","/api/v1/peers/"+a+"/progress?week_start=2026-11-02",other,nil);code!=404{t.Fatal("block/unblock restored grants",out)}}
