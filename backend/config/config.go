// Package config reads and validates server-private startup configuration.
package config

import (
	"bytes"
	"encoding/base64"
	"errors"
	"io"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"gopkg.in/yaml.v3"
)

type AppConfig struct {
	App      AppSettings      `yaml:"app"`
	Postgres PostgresSettings `yaml:"postgres"`
	Auth     AuthSettings     `yaml:"auth"`
	Admin    AdminSettings    `yaml:"admin"`
	HTTP     HTTPSettings     `yaml:"http"`
	Media    MediaSettings    `yaml:"media"`
	Image    ImageSettings    `yaml:"image"`
}
type AppSettings struct {
	MVPOnly     bool   `yaml:"mvp_only"`
	Name        string `yaml:"name"`
	Environment string `yaml:"environment"`
	ListenAddr  string `yaml:"listen_addr"`
	LogLevel    string `yaml:"log_level"`
}
type PostgresSettings struct {
	URL string `yaml:"url"`
}
type AuthSettings struct {
	UserSigningKey  string `yaml:"user_signing_key"`
	AdminSigningKey string `yaml:"admin_signing_key"`
}
type AdminSettings struct {
	ID                string `yaml:"id"`
	PasswordHash      string `yaml:"password_hash"`
	CredentialVersion int64  `yaml:"credential_version"`
}
type HTTPSettings struct {
	AllowedOrigins []string `yaml:"allowed_origins"`
	AdminOrigins   []string `yaml:"admin_origins"`
	TrustedProxies []string `yaml:"trusted_proxies"`
	CookieSecure   bool     `yaml:"cookie_secure"`
}
type MediaSettings struct {
	Directory     string `yaml:"directory"`
	SigningKey    string `yaml:"signing_key"`
	PublicBaseURL string `yaml:"public_base_url"`
}
type ImageSettings struct {
	Enabled      bool   `yaml:"enabled"`
	Endpoint     string `yaml:"endpoint"`
	APIKey       string `yaml:"api_key"`
	Model        string `yaml:"model"`
	MonthlyLimit int64  `yaml:"monthly_limit"`
	RequestCost  int64  `yaml:"request_cost"`
	Currency     string `yaml:"currency"`
}

var environmentPattern = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)
var substitutionPattern = regexp.MustCompile(`\$\{([A-Za-z_][A-Za-z0-9_]*)\}`)
var argonPattern = regexp.MustCompile(`^\$argon2id\$v=19\$m=([0-9]+),t=([0-9]+),p=([0-9]+)\$([A-Za-z0-9+/]+)\$([A-Za-z0-9+/]+)$`)

func InitGlobalConfig(destination *AppConfig) error {
	if destination == nil {
		return errors.New("configuration destination is required")
	}
	loaded, err := Load(os.Getenv)
	if err != nil {
		return err
	}
	*destination = *loaded
	return nil
}

// Load parses YAML before expanding ${VARIABLE} placeholders. Literal dollar
// signs (including Argon2 PHC hashes) are preserved, and values cannot add YAML keys.
func Load(get func(string) string) (*AppConfig, error) {
	if get == nil {
		return nil, errors.New("environment lookup is required")
	}
	value := func(key, fallback string) string {
		if v := get(key); v != "" {
			return v
		}
		return fallback
	}
	environment := value("ENVIRONMENT", "local")
	if !environmentPattern.MatchString(environment) {
		return nil, errors.New("ENVIRONMENT must be a simple environment name")
	}
	path := filepath.Join(value("CONFIG_LOCATION", "./configs/in-health"), "application-"+environment+".yml")
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, errors.New("cannot read application config; check CONFIG_LOCATION and ENVIRONMENT")
	}
	decoder := yaml.NewDecoder(bytes.NewReader(data))
	var document yaml.Node
	if err = decoder.Decode(&document); err != nil {
		return nil, errors.New("application config must contain valid YAML")
	}
	var extra yaml.Node
	if err = decoder.Decode(&extra); err != io.EOF {
		return nil, errors.New("application config must contain exactly one YAML document")
	}
	database := value("DATABASE_URL", value("URL", get("DATABASE_PUBLIC_URL")))
	lookup := func(key string) string {
		switch key {
		case "ENVIRONMENT":
			return environment
		case "DATABASE_URL":
			return database
		default:
			return get(key)
		}
	}
	expandScalars(&document, lookup)
	encoded, err := yaml.Marshal(&document)
	if err != nil {
		return nil, errors.New("cannot decode application config")
	}
	cfg := &AppConfig{App: AppSettings{Name: "in-health", Environment: environment, ListenAddr: ":8081", LogLevel: "info"}, Admin: AdminSettings{CredentialVersion: 1}, Media: MediaSettings{Directory: "./data/media"}, Image: ImageSettings{Currency: "USD"}}
	decoder = yaml.NewDecoder(bytes.NewReader(encoded))
	decoder.KnownFields(true)
	if err = decoder.Decode(cfg); err != nil {
		return nil, errors.New("application config contains unknown fields or invalid types")
	}
	cfg.App.Environment = environment
	overrides := map[string]*string{"APP_NAME": &cfg.App.Name, "LISTEN_ADDR": &cfg.App.ListenAddr, "LOG_LEVEL": &cfg.App.LogLevel, "USER_SIGNING_KEY": &cfg.Auth.UserSigningKey, "ADMIN_SIGNING_KEY": &cfg.Auth.AdminSigningKey, "ADMIN_ID": &cfg.Admin.ID, "ADMIN_PASSWORD_HASH": &cfg.Admin.PasswordHash, "MEDIA_DIRECTORY": &cfg.Media.Directory, "MEDIA_SIGNING_KEY": &cfg.Media.SigningKey, "MEDIA_PUBLIC_BASE_URL": &cfg.Media.PublicBaseURL, "IMAGE_ENDPOINT": &cfg.Image.Endpoint, "IMAGE_API_KEY": &cfg.Image.APIKey, "IMAGE_MODEL": &cfg.Image.Model, "IMAGE_CURRENCY": &cfg.Image.Currency}
	for key, destination := range overrides {
		*destination = value(key, *destination)
	}
	if database != "" {
		cfg.Postgres.URL = database
	}
	for key, destination := range map[string]*[]string{"ALLOWED_ORIGINS": &cfg.HTTP.AllowedOrigins, "ADMIN_ALLOWED_ORIGINS": &cfg.HTTP.AdminOrigins, "TRUSTED_PROXIES": &cfg.HTTP.TrustedProxies} {
		if raw := get(key); raw != "" {
			*destination = splitList(raw)
		}
	}
	for key, destination := range map[string]*bool{"MVP_ONLY": &cfg.App.MVPOnly, "COOKIE_SECURE": &cfg.HTTP.CookieSecure, "IMAGE_ENABLED": &cfg.Image.Enabled} {
		if raw := get(key); raw != "" {
			parsed, e := strconv.ParseBool(raw)
			if e != nil {
				return nil, errors.New(key + " must be a boolean")
			}
			*destination = parsed
		}
	}
	for key, destination := range map[string]*int64{"ADMIN_CREDENTIAL_VERSION": &cfg.Admin.CredentialVersion, "IMAGE_MONTHLY_LIMIT": &cfg.Image.MonthlyLimit, "IMAGE_REQUEST_COST": &cfg.Image.RequestCost} {
		if raw := get(key); raw != "" {
			parsed, e := strconv.ParseInt(raw, 10, 64)
			if e != nil {
				return nil, errors.New(key + " must be an integer")
			}
			*destination = parsed
		}
	}
	if err = cfg.validate(); err != nil {
		return nil, err
	}
	return cfg, nil
}
func expandScalars(node *yaml.Node, get func(string) string) {
	if node.Kind == yaml.ScalarNode && node.Tag == "!!str" {
		node.Value = substitutionPattern.ReplaceAllStringFunc(node.Value, func(match string) string { return get(match[2 : len(match)-1]) })
	}
	// Mapping keys are deliberately not expanded.
	if node.Kind == yaml.MappingNode {
		for i := 1; i < len(node.Content); i += 2 {
			expandScalars(node.Content[i], get)
		}
		return
	}
	for _, child := range node.Content {
		expandScalars(child, get)
	}
}
func splitList(raw string) []string {
	items := strings.Split(raw, ",")
	for i := range items {
		items[i] = strings.TrimSpace(items[i])
	}
	return items
}
func (c *AppConfig) validate() error {
	if strings.TrimSpace(c.App.Name) == "" {
		return errors.New("application name is required")
	}
	switch c.App.LogLevel {
	case "debug", "info", "warn", "error":
	default:
		return errors.New("LOG_LEVEL must be debug, info, warn or error")
	}
	host, port, err := net.SplitHostPort(c.App.ListenAddr)
	if err != nil || strings.ContainsAny(host, " \t\r\n") {
		return errors.New("LISTEN_ADDR must be a valid host and port")
	}
	p, err := strconv.Atoi(port)
	if err != nil || p < 1 || p > 65535 {
		return errors.New("LISTEN_ADDR port must be between 1 and 65535")
	}
	db, err := url.Parse(c.Postgres.URL)
	if err != nil || (db.Scheme != "postgres" && db.Scheme != "postgresql") || db.Hostname() == "" || strings.Trim(db.Path, "/") == "" {
		return errors.New("DATABASE_URL must be a PostgreSQL connection URL")
	}
	keys := []string{c.Auth.UserSigningKey, c.Auth.AdminSigningKey, c.Media.SigningKey}
	for i, key := range keys {
		if len(key) < 32 {
			return errors.New("user, admin and media signing keys must each contain at least 32 bytes")
		}
		for j := 0; j < i; j++ {
			if keys[j] == key {
				return errors.New("user, admin and media signing keys must be distinct")
			}
		}
	}
	if strings.TrimSpace(c.Admin.ID) == "" || len(c.Admin.ID) > 128 || strings.ContainsAny(c.Admin.ID, "\r\n\x00") || c.Admin.CredentialVersion < 1 {
		return errors.New("admin ID and positive credential version are required")
	}
	if !validPasswordHash(c.Admin.PasswordHash) {
		return errors.New("ADMIN_PASSWORD_HASH must be a bounded Argon2id PHC hash")
	}
	production := c.App.Environment == "prd" || c.App.Environment == "production" || c.App.Environment == "prod"
	if production && !c.HTTP.CookieSecure {
		return errors.New("production requires secure cookies")
	}
	for _, origin := range append(append([]string{}, c.HTTP.AllowedOrigins...), c.HTTP.AdminOrigins...) {
		u, e := url.Parse(origin)
		if e != nil || !validHTTPURL(u) || u.Path != "" || u.RawPath != "" || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || (production && u.Scheme != "https") {
			return errors.New("allowed origins must be HTTP origins without paths; production requires HTTPS")
		}
	}
	for _, userOrigin := range c.HTTP.AllowedOrigins {
		for _, adminOrigin := range c.HTTP.AdminOrigins {
			if userOrigin == adminOrigin {
				return errors.New("user and admin browser origins must be distinct")
			}
		}
	}
	for _, proxy := range c.HTTP.TrustedProxies {
		if net.ParseIP(proxy) == nil {
			if _, _, e := net.ParseCIDR(proxy); e != nil {
				return errors.New("trusted proxies must be IP addresses or CIDR ranges")
			}
		}
	}
	if strings.TrimSpace(c.Media.Directory) == "" {
		return errors.New("media directory is required")
	}
	media, e := url.Parse(c.Media.PublicBaseURL)
	if e != nil || !validHTTPURL(media) || media.RawQuery != "" || media.Fragment != "" || (production && media.Scheme != "https") {
		return errors.New("media public base URL must be HTTP; production requires HTTPS")
	}
	if c.Image.Enabled {
		endpoint, e := url.Parse(c.Image.Endpoint)
		if e != nil || !validHTTPURL(endpoint) || endpoint.Scheme != "https" || endpoint.Fragment != "" {
			return errors.New("enabled image provider requires an HTTPS endpoint")
		}
		if strings.TrimSpace(c.Image.APIKey) == "" || strings.TrimSpace(c.Image.Model) == "" {
			return errors.New("enabled image provider requires API key and model")
		}
		if c.Image.MonthlyLimit < 1 || c.Image.MonthlyLimit > 1_000_000_000 || c.Image.RequestCost < 1 || c.Image.RequestCost > c.Image.MonthlyLimit {
			return errors.New("image cost and monthly budget must be positive bounded minor units; cost cannot exceed budget")
		}
		if len(c.Image.Currency) != 3 || strings.Trim(c.Image.Currency, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") != "" {
			return errors.New("image currency must be a three-letter uppercase code")
		}
	}
	return nil
}
func validHTTPURL(u *url.URL) bool {
	return u != nil && (u.Scheme == "http" || u.Scheme == "https") && u.Hostname() != "" && u.User == nil
}
func validPasswordHash(hash string) bool {
	parts := argonPattern.FindStringSubmatch(hash)
	if len(parts) != 6 {
		return false
	}
	memory, e1 := strconv.ParseUint(parts[1], 10, 32)
	iterations, e2 := strconv.ParseUint(parts[2], 10, 32)
	parallel, e3 := strconv.ParseUint(parts[3], 10, 8)
	if e1 != nil || e2 != nil || e3 != nil || memory < 8192 || memory > 131072 || iterations < 1 || iterations > 5 || parallel < 1 || parallel > 4 || memory < 8*parallel {
		return false
	}
	salt, e1 := base64.RawStdEncoding.DecodeString(parts[4])
	digest, e2 := base64.RawStdEncoding.DecodeString(parts[5])
	return e1 == nil && e2 == nil && len(salt) >= 16 && len(salt) <= 64 && len(digest) == 32
}
