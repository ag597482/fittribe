// password-hash reads a password from standard input and prints its Argon2id hash.
package main

import (
	"errors"
	"fmt"
	"inhealth/internal/platform"
	"io"
	"os"
	"strings"
)

func run(args []string, input io.Reader, output io.Writer) error {
	if len(args) != 0 {
		return errors.New("password-hash accepts no arguments; supply the password on standard input")
	}
	raw, err := io.ReadAll(io.LimitReader(input, 1026))
	if err != nil {
		return errors.New("cannot read password")
	}
	password := strings.TrimSuffix(strings.TrimSuffix(string(raw), "\n"), "\r")
	if len(password) == 0 || len(password) > 1024 || strings.ContainsAny(password, "\r\n") {
		return errors.New("password must be a single line of 1 to 1024 bytes")
	}
	hash, err := platform.HashPassword(password)
	if err != nil {
		return err
	}
	_, err = fmt.Fprintln(output, hash)
	return err
}
func main() {
	if err := run(os.Args[1:], os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
