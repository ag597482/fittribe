# Step 1 verification — 12 December 2026

Scope: import reusable application source, apply visible FitTribe naming, isolate local resources, document setup and publish the initial public repository. No cloud resources or deployment were created.

## Results

- `flutter pub get`: successful using the imported dependency lockfile.
- `flutter analyze`: no issues found.
- `flutter test --reporter expanded`: 87 passed; one opt-in live API smoke test skipped.
- `flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=http://127.0.0.1:18081/api/v1 --dart-define=ADMIN_WEB_URL=http://127.0.0.1:18083`: successful.
- `make -C backend test`: all backend packages passed with race detection; `go vet ./...` passed. Used the separate `fittribe-db` test database.
- Imported JSON configuration parsed; runtime secrets, local data, dependencies and build outputs are ignored.
- Source scan found no known private-key, GitHub token, Google API-key, OpenAI key, AWS key or service-account credential patterns. This is a basic publication check, not a comprehensive security audit.
- Source repositories were read from committed revisions recorded in `source-provenance.json`; their working trees remain unchanged.
- Font license bytes are preserved. Whitespace checking excludes these third-party license files, which contain inherited CRLF/trailing whitespace.

## Remaining milestones

The local release artifact is a build check, not a cloud deployment. Live account/browser acceptance checks, trimmed MVP scope, support-policy review, production configuration, cloud credit checks and deployment remain later steps. Original native package identifiers are retained; no Android distribution is prepared.
