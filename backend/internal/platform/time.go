package platform

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"strings"
	"time"
	_ "time/tzdata"
)

var IST = func() *time.Location {
	z, e := time.LoadLocation("Asia/Kolkata")
	if e != nil {
		panic(e)
	}
	return z
}()

func Date(t time.Time) string   { return t.In(IST).Format("2006-01-02") }
func Format(t time.Time) string { return t.In(IST).Format(time.RFC3339Nano) }
func ParseTime(v string) (time.Time, error) {
	if !strings.HasSuffix(v, "+05:30") {
		return time.Time{}, errors.New("timestamp must have IST offset +05:30")
	}
	return time.Parse(time.RFC3339Nano, v)
}
func ParseDate(v string) (time.Time, error) { return time.ParseInLocation("2006-01-02", v, IST) }
func NewID() string {
	b := make([]byte, 16)
	if _, e := rand.Read(b); e != nil {
		panic(e)
	}
	b[6] = (b[6] & 15) | 64
	b[8] = (b[8] & 63) | 128
	h := hex.EncodeToString(b)
	return h[:8] + "-" + h[8:12] + "-" + h[12:16] + "-" + h[16:20] + "-" + h[20:]
}
func ValidID(v string) bool {
	if len(v) != 36 || v[8] != '-' || v[13] != '-' || v[18] != '-' || v[23] != '-' {
		return false
	}
	_, e := hex.DecodeString(strings.ReplaceAll(v, "-", ""))
	return e == nil
}
