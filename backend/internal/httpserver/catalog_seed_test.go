package httpserver

import (
	"context"
	"inhealth/internal/catalog"
	"testing"
)

func TestCatalogSeedIsAtomicAndPreservesEdits(t *testing.T) {
	s := testServer(t)
	ctx := context.Background()
	e := catalog.Exercise{Key: "push-up", Name: "Push-up", Instructions: "Lower with control and press back up.", Difficulty: "beginner", TrackingType: "reps_only", Muscles: []string{"chest"}, Equipment: []string{"bodyweight"}}
	n, err := catalog.Seed(ctx, s.Pool, []catalog.Exercise{e})
	if err != nil || n != 1 {
		t.Fatalf("first import %d %v", n, err)
	}
	var id string
	if err = s.Pool.QueryRow(ctx, "UPDATE exercises SET name='Admin edit',version=2 WHERE illustration_key='push-up' RETURNING id").Scan(&id); err != nil {
		t.Fatal(err)
	}
	n, err = catalog.Seed(ctx, s.Pool, []catalog.Exercise{e})
	if err != nil || n != 0 {
		t.Fatalf("repeat import %d %v", n, err)
	}
	u, _ := signup(t, s, "9876543210")
	row := trackCall(t, s, "GET", "/exercises/"+id, u, nil, 200)
	if row["name"] != "Admin edit" || row["illustration_key"] != "push-up" || row["version"] != float64(2) {
		t.Fatal(row)
	}
	e.Key = "new-exercise"
	bad := e
	bad.Key = "../outside"
	if _, err = catalog.Seed(ctx, s.Pool, []catalog.Exercise{e, bad}); err == nil {
		t.Fatal("invalid import accepted")
	}
	var count int
	if err = s.Pool.QueryRow(ctx, "SELECT count(*) FROM exercises").Scan(&count); err != nil || count != 1 {
		t.Fatalf("partial or duplicate import %d %v", count, err)
	}
}
