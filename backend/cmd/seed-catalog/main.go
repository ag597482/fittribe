// seed-catalog imports bundled exercises without changing existing records.
package main

import (
	"context"
	"fmt"
	"inhealth/internal/catalog"
	"inhealth/internal/storage/postgres"
	"os"
	"time"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "Catalog import failed; check DATABASE_URL, migrations and bundled catalog.")
		os.Exit(1)
	}
}
func run() error {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	entries, err := catalog.Bundled()
	if err != nil {
		return err
	}
	if err = catalog.Validate(entries); err != nil {
		return err
	}
	pool, err := postgres.Open(ctx, os.Getenv("DATABASE_URL"))
	if err != nil {
		return err
	}
	defer pool.Close()
	if err = postgres.Migrate(ctx, pool); err != nil {
		return err
	}
	n, err := catalog.Seed(ctx, pool, entries)
	if err == nil {
		fmt.Printf("Catalog ready: %d bundled exercises, %d inserted, %d existing records preserved.\n", len(entries), n, int64(len(entries))-n)
	}
	return err
}
