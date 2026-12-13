package postgres

import (
	"context"
	"inhealth/internal/platform"
	"os"
	"testing"
)

func TestSchema(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	p, e := Open(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer p.Close()
	schema := "test_" + platform.NewID()[:8]
	if _, e = p.Exec(ctx, "CREATE SCHEMA "+schema); e != nil {
		t.Fatal(e)
	}
	defer p.Exec(ctx, "DROP SCHEMA "+schema+" CASCADE")
	q, e := Open(ctx, dsn+"&search_path="+schema)
	if e != nil {
		t.Fatal(e)
	}
	defer q.Close()
	if e = Migrate(ctx, q); e != nil {
		t.Fatal(e)
	}
	if e = Migrate(ctx, q); e != nil {
		t.Fatal(e)
	}
	var n int
	if e = q.QueryRow(ctx, "SELECT count(*) FROM information_schema.tables WHERE table_schema=$1 AND table_name <> 'schema_migrations'", schema).Scan(&n); e != nil || n != 21 {
		t.Fatalf("21 domain tables expected, got %d %v", n, e)
	}
	for _, name := range []string{"sessions", "admin_sessions", "exercise_revisions", "habit_schedule_versions"} {
		var n int
		q.QueryRow(ctx, "SELECT count(*) FROM information_schema.tables WHERE table_schema=$1 AND table_name=$2", schema, name).Scan(&n)
		if n != 0 {
			t.Fatal("forbidden table", name)
		}
	}
	q.Exec(ctx, "UPDATE schema_migrations SET checksum='changed'")
	if e = Migrate(ctx, q); e == nil {
		t.Fatal("checksum mismatch accepted")
	}
}
