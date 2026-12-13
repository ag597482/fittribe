package httpserver

import (
	"inhealth/internal/platform"
	"testing"
)

func TestPasswordConfirmationFailureDoesNotInvalidateSession(t *testing.T) {
	s := testServer(t)
	token, uid := signup(t, s, "9876543210")
	code, _ := call(t, s, "POST", "/api/v1/auth/change-password", token, map[string]any{
		"current_password": "wrong-password", "new_password": "replacement-password-123",
	})
	if code != 403 {
		t.Fatalf("wrong current password: got %d, want 403", code)
	}
	if code, _ = call(t, s, "GET", "/api/v1/me", token, nil); code != 200 {
		t.Fatalf("valid user session rejected: %d", code)
	}
	admin := adminToken(t, s)
	code, _ = call(t, s, "POST", "/api/v1/admin/users/"+uid+"/password-reset", admin, map[string]any{
		"admin_password": "wrong-password", "temporary_password": "temporary-password-123",
		"expected_credential_version": 1, "reason": "account test", "request_id": platform.NewID(),
	})
	if code != 403 {
		t.Fatalf("wrong admin confirmation: got %d, want 403", code)
	}
	if code, _ = call(t, s, "GET", "/api/v1/admin/users?phone=9876543210", admin, nil); code != 200 {
		t.Fatalf("valid admin session rejected: %d", code)
	}
}

func TestPasswordChangeRequiresDifferentPassword(t *testing.T) {
	for _, reset := range []bool{false, true} {
		name := "ordinary change"
		if reset {
			name = "administrator reset"
		}
		t.Run(name, func(t *testing.T) {
			s := testServer(t)
			token, uid := signup(t, s, "9876543210")
			password := "user-password-123"
			if reset {
				password = "temporary-password-123"
				code, _ := call(t, s, "POST", "/api/v1/admin/users/"+uid+"/password-reset", adminToken(t, s), map[string]any{
					"admin_password": "admin-password-123", "temporary_password": password,
					"expected_credential_version": 1, "reason": "account test", "request_id": platform.NewID(),
				})
				if code != 200 {
					t.Fatalf("reset returned %d", code)
				}
				code, login := call(t, s, "POST", "/api/v1/auth/login", "", map[string]any{"phone": "9876543210", "password": password})
				if code != 200 {
					t.Fatalf("login returned %d", code)
				}
				token = login["token"].(string)
			}
			code, _ := call(t, s, "POST", "/api/v1/auth/change-password", token, map[string]any{"current_password": password, "new_password": password})
			if code != 422 {
				t.Fatalf("same password accepted: got %d, want 422", code)
			}
			want := 200
			if reset {
				want = 403
			}
			if code, _ = call(t, s, "GET", "/api/v1/me", token, nil); code != want {
				t.Fatalf("rejected change altered credential or reset restriction: got %d, want %d", code, want)
			}
		})
	}
}
