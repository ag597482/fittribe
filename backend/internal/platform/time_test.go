package platform

import (
	"testing"
	"time"
)

func TestISTDateBoundary(t *testing.T) {
	a, _ := time.Parse(time.RFC3339, "2026-11-06T18:29:59Z")
	if Date(a) != "2026-11-06" || Date(a.Add(time.Second)) != "2026-11-07" {
		t.Fatal("IST midnight conversion")
	}
	if Format(a) != "2026-11-06T23:59:59+05:30" {
		t.Fatal("API times must be IST")
	}
}
func TestStrictISTInput(t *testing.T) {
	for _, v := range []string{"2026-11-06T19:30:00Z", "2026-11-06T19:30:00", "2026-02-30T19:30:00+05:30"} {
		if _, e := ParseTime(v); e == nil {
			t.Fatalf("accepted %s", v)
		}
	}
	if _, e := ParseTime("2026-11-06T19:30:00+05:30"); e != nil {
		t.Fatal(e)
	}
}
