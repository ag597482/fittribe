package platform

import "testing"

func TestPassword(t *testing.T) {
	h, e := HashPassword("safe-password-123")
	if e != nil {
		t.Fatal(e)
	}
	if !CheckPassword(h, "safe-password-123") || CheckPassword(h, "wrong-password") || CheckPassword("invalid", "safe-password-123") {
		t.Fatal("password validation")
	}
	if _, e = HashPassword("short"); e == nil {
		t.Fatal("short password accepted")
	}
}
