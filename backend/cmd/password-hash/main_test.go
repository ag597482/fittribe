package main

import (
	"bytes"
	"inhealth/internal/platform"
	"strings"
	"testing"
)

func TestHashReadsStdin(t *testing.T) {
	var out bytes.Buffer
	if err := run(nil, strings.NewReader("a-sufficiently-long-password\n"), &out); err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(out.String(), "$argon2id$") {
		t.Fatal("missing Argon2id output")
	}
	if !platform.CheckPassword(strings.TrimSpace(out.String()), "a-sufficiently-long-password") {
		t.Fatal("generated hash does not verify")
	}
}
func TestHashRejectsArgumentsAndEmptyInput(t *testing.T) {
	for _, tc := range []struct {
		args  []string
		input string
	}{{[]string{"secret"}, ""}, {nil, "\n"}, {nil, strings.Repeat("x", 1025)}} {
		var out bytes.Buffer
		if err := run(tc.args, strings.NewReader(tc.input), &out); err == nil {
			t.Fatal("unsafe input accepted")
		}
		if out.Len() != 0 {
			t.Fatal("unexpected output")
		}
	}
}
