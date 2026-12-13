package httpserver

import (
	"context"
	"inhealth/internal/platform"
	"time"
)

func (s *Server) addStreak(ctx context.Context, q DB, h map[string]any) error {
	if h == nil {
		return nil
	}
	rows, e := query(ctx, q, "SELECT local_date,value FROM habit_logs WHERE habit_id=$1 AND user_id=$2 ORDER BY local_date DESC", str(h, "id"), str(h, "user_id"))
	if e != nil {
		return e
	}
	values := map[string]float64{}
	for _, r := range rows {
		values[str(r, "local_date")] = number(r, "value")
	}
	start, e := platform.ParseDate(str(h, "start_date"))
	if e != nil {
		return e
	}
	today, _ := platform.ParseDate(platform.Date(s.Now()))
	end := today
	if date := str(h, "archived_from_date"); date != "" {
		a, _ := platform.ParseDate(date)
		if !a.After(today) {
			end = a.AddDate(0, 0, -1)
		}
	}
	days := map[time.Weekday]bool{}
	switch v := h["weekdays"].(type) {
	case []int16:
		for _, d := range v {
			days[time.Weekday(d)] = true
		}
	case []any:
		for _, d := range v {
			switch n := d.(type) {
			case int16:
				days[time.Weekday(n)] = true
			case float64:
				days[time.Weekday(n)] = true
			}
		}
	}
	streak := 0
	for d := end; !d.Before(start); d = d.AddDate(0, 0, -1) {
		if !days[d.Weekday()] {
			continue
		}
		done := values[platform.Date(d)] >= number(h, "target_value")
		if !done && d.Equal(today) {
			continue
		}
		if !done {
			break
		}
		streak++
	}
	h["streak"] = streak
	return nil
}
