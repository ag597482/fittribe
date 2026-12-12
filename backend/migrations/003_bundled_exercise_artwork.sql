-- Bundled, immutable illustrations travel with the web build rather than local API disks.
ALTER TABLE exercises ADD COLUMN illustration_key text UNIQUE
  CHECK (illustration_key ~ '^[a-z0-9]+(-[a-z0-9]+)*$' AND length(illustration_key) <= 80);
