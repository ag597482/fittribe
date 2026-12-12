.PHONY: backend-up backend-stop backend-check frontend-check account-check today-check habit-check web-build web-user web-admin

backend-up:
	$(MAKE) -C backend run

backend-stop:
	$(MAKE) -C backend stop

backend-check:
	$(MAKE) -C backend test

frontend-check:
	cd frontend && flutter pub get && flutter analyze && flutter test

account-check:
	cd frontend && FITTRIBE_LIVE_ACCOUNTS=1 flutter test --no-pub test/live_account_access_test.dart --reporter expanded

today-check:
	cd frontend && FITTRIBE_LIVE_TODAY=1 flutter test --no-pub test/live_today_test.dart --reporter expanded

habit-check:
	cd frontend && FITTRIBE_LIVE_HABITS=1 flutter test --no-pub test/live_habits_test.dart --reporter expanded

web-build:
	cd frontend && flutter pub get && flutter build web --release --no-web-resources-cdn --pwa-strategy=none --dart-define=API_BASE_URL=http://127.0.0.1:18081/api/v1 --dart-define=ADMIN_WEB_URL=http://127.0.0.1:18083

web-user:
	python3 scripts/serve-web.py --port 18082

web-admin:
	python3 scripts/serve-web.py --port 18083

mvp-check:
	cd frontend && FITTRIBE_LIVE_MVP=1 flutter test --no-pub test/live_mvp_test.dart --reporter expanded

seed-catalog:
	cd backend && docker compose --profile local exec -T api /app/seed-catalog
