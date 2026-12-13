package config

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const testHash = "$argon2id$v=19$m=65536,t=3,p=1$c2FsdHNhbHRzYWx0c2FsdA$MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE"

func fixture(t *testing.T, extra string) map[string]string {
	t.Helper()
	dir := t.TempDir()
	data := `app:
  name: in-health
  environment: local
  listen_addr: ':8081'
  log_level: info
postgres:
  url: '${DATABASE_URL}'
auth:
  user_signing_key: '${USER_SIGNING_KEY}'
  admin_signing_key: '${ADMIN_SIGNING_KEY}'
admin:
  id: admin
  password_hash: '${ADMIN_PASSWORD_HASH}'
  credential_version: 1
http:
  allowed_origins: ['http://localhost:3000']
  cookie_secure: false
media:
  directory: ./data/media
  signing_key: '${MEDIA_SIGNING_KEY}'
  public_base_url: http://localhost:18081
image:
  enabled: false
` + extra
	if err := os.WriteFile(filepath.Join(dir, "application-local.yml"), []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
	return map[string]string{"CONFIG_LOCATION": dir, "DATABASE_URL": "postgres://test:password@localhost:5432/inhealth?sslmode=disable", "USER_SIGNING_KEY": strings.Repeat("u", 32), "ADMIN_SIGNING_KEY": strings.Repeat("a", 32), "MEDIA_SIGNING_KEY": strings.Repeat("m", 32), "ADMIN_PASSWORD_HASH": testHash}
}
func TestLoadValidDefaults(t *testing.T) {
	env := fixture(t, "")
	cfg, err := Load(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if cfg.App.Name != "in-health" || cfg.Image.Enabled || cfg.Admin.CredentialVersion != 1 {
		t.Fatalf("unexpected settings: %+v", cfg.App)
	}
}
func TestExpansionCannotInjectYAML(t *testing.T) {
	env := fixture(t, "")
	env["USER_SIGNING_KEY"] = "secret-with-quotes-'\nhttp:\n  cookie_secure: true\n" + strings.Repeat("x", 32)
	cfg, err := Load(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Auth.UserSigningKey != env["USER_SIGNING_KEY"] || cfg.HTTP.CookieSecure {
		t.Fatal("scalar expansion changed configuration structure")
	}
	if cfg.Admin.PasswordHash != testHash {
		t.Fatal("Argon2 dollar markers were expanded twice")
	}
}
func TestDatabaseAlias(t *testing.T) {
	env := fixture(t, "")
	env["URL"] = env["DATABASE_URL"]
	delete(env, "DATABASE_URL")
	cfg, err := Load(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Postgres.URL != env["URL"] {
		t.Fatal("URL alias not applied")
	}
}
func TestRejectInvalidEnvironmentOverrides(t *testing.T) {
	cases := map[string]map[string]string{
		"short user key":                 {"USER_SIGNING_KEY": "short"},
		"shared admin key":               {"ADMIN_SIGNING_KEY": strings.Repeat("u", 32)},
		"shared media key":               {"MEDIA_SIGNING_KEY": strings.Repeat("a", 32)},
		"bad hash":                       {"ADMIN_PASSWORD_HASH": "plaintext"},
		"excessive hash memory":          {"ADMIN_PASSWORD_HASH": strings.Replace(testHash, "m=65536", "m=9999999999", 1)},
		"unsupported hash iterations":    {"ADMIN_PASSWORD_HASH": strings.Replace(testHash, "t=3", "t=6", 1)},
		"bad admin version":              {"ADMIN_CREDENTIAL_VERSION": "0"},
		"bad admin version type":         {"ADMIN_CREDENTIAL_VERSION": "two"},
		"bad database":                   {"DATABASE_URL": "https://localhost/db"},
		"bad origin path":                {"ALLOWED_ORIGINS": "https://example.com/path"},
		"wildcard origin":                {"ALLOWED_ORIGINS": "*"},
		"bad proxy":                      {"TRUSTED_PROXIES": "proxy.example.com"},
		"bad boolean":                    {"COOKIE_SECURE": "maybe"},
		"bad listen port":                {"LISTEN_ADDR": ":99999"},
		"bad log level":                  {"LOG_LEVEL": "everything"},
		"bad media url":                  {"MEDIA_PUBLIC_BASE_URL": "javascript:alert(1)"},
		"enabled image missing settings": {"IMAGE_ENABLED": "true"},
		"negative cost":                  {"IMAGE_ENABLED": "true", "IMAGE_ENDPOINT": "https://images.example.com/generate", "IMAGE_API_KEY": "provider-key", "IMAGE_MODEL": "test", "IMAGE_MONTHLY_LIMIT": "5000", "IMAGE_REQUEST_COST": "-1", "IMAGE_CURRENCY": "USD"},
		"cost exceeds budget":            {"IMAGE_ENABLED": "true", "IMAGE_ENDPOINT": "https://images.example.com/generate", "IMAGE_API_KEY": "provider-key", "IMAGE_MODEL": "test", "IMAGE_MONTHLY_LIMIT": "5000", "IMAGE_REQUEST_COST": "5001", "IMAGE_CURRENCY": "USD"},
	}
	for name, overrides := range cases {
		t.Run(name, func(t *testing.T) {
			env := fixture(t, "")
			for k, v := range overrides {
				env[k] = v
			}
			if _, err := Load(func(k string) string { return env[k] }); err == nil {
				t.Fatal("expected invalid configuration rejection")
			}
		})
	}
}
func TestProductionRequiresHTTPSAndSecureCookies(t *testing.T) {
	env := fixture(t, "")
	data, err := os.ReadFile(filepath.Join(env["CONFIG_LOCATION"], "application-local.yml"))
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(filepath.Join(env["CONFIG_LOCATION"], "application-prd.yml"), data, 0600); err != nil {
		t.Fatal(err)
	}
	env["ENVIRONMENT"] = "prd"
	if _, err = Load(func(k string) string { return env[k] }); err == nil {
		t.Fatal("insecure production configuration accepted")
	}
	env["COOKIE_SECURE"] = "true"
	env["ALLOWED_ORIGINS"] = "https://app.example.com"
	env["MEDIA_PUBLIC_BASE_URL"] = "https://api.example.com"
	cfg, err := Load(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if cfg.App.Environment != "prd" {
		t.Fatal("environment selection must override YAML")
	}
}
func TestUnknownFieldsRejected(t *testing.T) {
	env := fixture(t, "unknown_setting: true\n")
	if _, err := Load(func(k string) string { return env[k] }); err == nil {
		t.Fatal("unknown field accepted")
	}
}
func TestEnabledProviderValid(t *testing.T) {
	env := fixture(t, "")
	for k, v := range map[string]string{"IMAGE_ENABLED": "true", "IMAGE_ENDPOINT": "https://images.example.com/generate", "IMAGE_API_KEY": "provider-key", "IMAGE_MODEL": "test", "IMAGE_MONTHLY_LIMIT": "5000", "IMAGE_REQUEST_COST": "20", "IMAGE_CURRENCY": "USD"} {
		env[k] = v
	}
	cfg, err := Load(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	if !cfg.Image.Enabled || cfg.Image.RequestCost != 20 {
		t.Fatal("provider overrides not applied")
	}
}
