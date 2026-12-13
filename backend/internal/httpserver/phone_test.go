package httpserver

import (
	"testing"

	"github.com/nyaruka/phonenumbers/v2"
)

func TestPhoneAcceptsOverlappingIndianMobileRanges(t *testing.T) {
	for _, input := range []string{"8317011001", "+918317011001", "+91 83170 11001"} {
		t.Run(input, func(t *testing.T) {
			num, err := phonenumbers.Parse(input, "IN")
			if err != nil {
				t.Fatal(err)
			}
			t.Logf("valid India number=%v, type=%v (mobile=%v, overlapping=%v)", phonenumbers.IsValidNumberForRegion(num, "IN"), phonenumbers.GetNumberType(num), phonenumbers.MOBILE, phonenumbers.FIXED_LINE_OR_MOBILE)
			got, err := phone(input)
			if err != nil || got != "+918317011001" {
				t.Fatalf("phone(%q) = %q, %v; want canonical Indian mobile", input, got, err)
			}
		})
	}
}

func TestPhoneRejectsNonIndianAndNonMobileNumbers(t *testing.T) {
	for _, input := range []string{"123", "1234567890", "+14155552671", "+91 11 2345 6789", "831701100", "83170110011"} {
		t.Run(input, func(t *testing.T) {
			if got, err := phone(input); err == nil {
				t.Fatalf("phone(%q) accepted %q", input, got)
			}
		})
	}
}

func TestOverlappingMobileSignupAndLogin(t *testing.T) {
	s := testServer(t)
	_, id := signup(t, s, "8317011001")
	code, out := call(t, s, "POST", "/api/v1/auth/login", "", map[string]any{"phone": "+91 83170 11001", "password": "user-password-123"})
	if code != 200 {
		t.Fatalf("login returned %d: %v", code, out)
	}
	user := out["user"].(map[string]any)
	if user["id"] != id || user["phone_e164"] != "+918317011001" {
		t.Fatal("login did not resolve the canonical signup identity")
	}
}
