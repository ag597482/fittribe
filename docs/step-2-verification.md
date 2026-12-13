# Step 2 verification — 12 December 2026

Scope: verify and complete the imported account flows for the local FitTribe release. Google Cloud deployment and the Today milestone have not started.

## Working account flows

- Sign up with display name, Indian mobile number and password; reject invalid input and duplicate numbers. There is no SMS/OTP verification.
- Log in, restore a saved session, edit the display name, log out locally, and log out all devices.
- Change the password with current-password confirmation. Old sessions and the old password stop working.
- An authenticated administrator can look up an account by phone and reset it after confirming the administrator password. The reset revokes existing sessions and issues restricted temporary access; the user must choose a different password before accessing their health data.
- Ordinary users cannot call administrator routes. A user with temporary credentials can log out without completing the reset.

## Fixes and regression evidence

1. The API accepted an unchanged password, including the temporary password after an administrator reset. The new test failed with HTTP 200 instead of 422; the endpoint now rejects unchanged passwords without altering credentials or lifting restrictions.
2. The required-password-change screen had no logout action. The new widget test failed because the action was absent; it now verifies logout clears the saved restricted credential and returns to login.
3. Wrong current-password or administrator-password confirmation returned HTTP 401, which the client interpreted as session expiration. The live test reproduced the resulting logout and the regression test failed with 401 instead of 403. These confirmation failures now return 403 with an actionable message. Actual invalid sessions continue to return 401.

## Verification results

- `flutter analyze --no-pub`: no issues found.
- `flutter test --no-pub --reporter expanded`: 88 passed, two optional live tests skipped.
- `make -C backend test`: all backend packages passed with the race detector; `go vet ./...` passed. Tests use the separate `fittribe-db` database.
- The release web build with local API/admin URLs succeeded.
- `FITTRIBE_LIVE_ACCOUNTS=1 flutter test --no-pub test/live_account_access_test.dart --reporter expanded` from `frontend/`: passed against the running local API and PostgreSQL. The disposable account was deleted during successful teardown. Repeat using `make account-check` after starting the local backend.
- Chrome checks on the rebuilt web app confirmed blank signup/login/admin validation, password-recovery guidance, and navigation to the separate admin origin and back. Authenticated account mutations were verified through the live client/API test rather than browser automation.
- A widget test verifies the restricted-account logout action at 412-pixel width. This is not a full mobile-browser certification.

## Local review and remaining work

User app: `http://127.0.0.1:18082`. Admin app: `http://127.0.0.1:18083/?screen=admin-login`. The local admin ID is `admin`; generated credentials remain only in ignored local files.

The browser stores bearer credentials in local storage. Production authentication configuration, rate limits, support/operator copy, final feature trimming and deployment remain release-preparation work. The inherited support contact and image assets require review before publication to end users. No cloud resources were created or billed by this step.
