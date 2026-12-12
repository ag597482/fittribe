// Package catalog imports the versioned, bundled FitTribe exercise library.
package catalog

import (
	"context"
	_ "embed"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"regexp"
	"strings"
)

//go:embed exercises.json
var data []byte

type Exercise struct {
	Key          string   `json:"key"`
	Name         string   `json:"name"`
	Instructions string   `json:"instructions"`
	Difficulty   string   `json:"difficulty"`
	TrackingType string   `json:"tracking_type"`
	Muscles      []string `json:"muscle_codes"`
	Equipment    []string `json:"equipment_codes"`
}

func Bundled() ([]Exercise, error) {
	var entries []Exercise
	err := json.Unmarshal(data, &entries)
	return entries, err
}

var keyPattern = regexp.MustCompile(`^[a-z0-9]+(-[a-z0-9]+)*$`)
var codePattern = regexp.MustCompile(`^[a-z0-9_-]{1,50}$`)

func Validate(entries []Exercise) error {
	if len(entries) == 0 {
		return fmt.Errorf("catalog is empty")
	}
	seen := map[string]bool{}
	for _, e := range entries {
		if len(e.Key) > 80 || !keyPattern.MatchString(e.Key) || seen[e.Key] || strings.TrimSpace(e.Name) == "" || len(e.Name) > 150 || strings.TrimSpace(e.Instructions) == "" || len(e.Instructions) > 20000 {
			return fmt.Errorf("invalid or duplicate catalog entry %q", e.Key)
		}
		seen[e.Key] = true
		if e.Difficulty != "beginner" && e.Difficulty != "intermediate" && e.Difficulty != "advanced" {
			return fmt.Errorf("invalid difficulty for %s", e.Key)
		}
		if e.TrackingType != "reps_only" && e.TrackingType != "reps_load" && e.TrackingType != "duration" {
			return fmt.Errorf("invalid tracking type for %s", e.Key)
		}
		for _, codes := range [][]string{e.Muscles, e.Equipment} {
			if len(codes) == 0 || len(codes) > 30 {
				return fmt.Errorf("missing or excessive codes for %s", e.Key)
			}
			unique := map[string]bool{}
			for _, code := range codes {
				if !codePattern.MatchString(code) || unique[code] {
					return fmt.Errorf("invalid codes for %s", e.Key)
				}
				unique[code] = true
			}
		}
	}
	return nil
}

// Seed inserts missing catalog keys only. Existing edits, archives and history are preserved.
func Seed(ctx context.Context, pool *pgxpool.Pool, entries []Exercise) (int64, error) {
	if err := Validate(entries); err != nil {
		return 0, err
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		return 0, err
	}
	defer tx.Rollback(ctx)
	var inserted int64
	for _, e := range entries {
		result, err := tx.Exec(ctx, `INSERT INTO exercises (illustration_key,name,instructions,difficulty,tracking_type,muscle_codes,equipment_codes,status) VALUES ($1,$2,$3,$4,$5,$6,$7,'published') ON CONFLICT (illustration_key) DO NOTHING`, e.Key, e.Name, e.Instructions, e.Difficulty, e.TrackingType, e.Muscles, e.Equipment)
		if err != nil {
			return 0, err
		}
		inserted += result.RowsAffected()
	}
	if err = tx.Commit(ctx); err != nil {
		return 0, err
	}
	return inserted, nil
}
