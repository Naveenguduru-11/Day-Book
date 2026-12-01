# Daybook

Daybook combines a daily task list with manually recorded spending. The project contains a Flutter app in `app/` and an Express/Mongoose API in `backend/`. Financial data is entered by the user; it does not connect to banks, make payments, or verify account balances.

## What is included

- Accounts, password reset by email, account deletion, categories, tasks, income, expenses, budgets, savings allocations, reviews, notifications, reports and data export.
- Spending tasks can be completed with an amount, with no spending, or with confirmation postponed. Linked expenses remain separate transactions and may be added before or after completion.
- Daily, weekly and monthly analytics, category breakdowns, rule-based recommendations and estimates for future periods. Budget proposals require the user's confirmation.
- An encrypted local journal and queued, idempotent changes for core task and expense workflows. Conflicting changes remain on the device for review.
- Adaptive Flutter navigation, light and dark themes, and native local reminders on supported platforms.

Financial amounts use integer minor units. Available money is opening balance plus recorded income minus recorded expenses and net savings allocations. Estimates are not transactions. Missing amounts are not guessed. Savings allocations are not expenses.

## Start locally

Requirements: Node.js 22+, Flutter stable with Dart 3.7+, and Docker with Compose. You can instead use a MongoDB Atlas cluster or another MongoDB replica set. Multi-document transactions require a replica set.

1. Open a terminal in `backend/`. Copy `.env.example` to `.env`; generate a unique secret with `node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"` and put it in `JWT_SECRET`.
2. Run `docker compose up --build`. It starts the API at `http://localhost:4000`, a local MongoDB replica set, and Mailpit at `http://localhost:8025`. Mailpit receives password reset mail in local development. The sample Compose setup is for development only.
3. In another terminal, enter `app/`, run `flutter pub get`, then `flutter run -d chrome --web-port 8080 --dart-define=API_BASE_URL=http://localhost:4000/api/v1`. Register a new account. The configured CORS origin must match the browser origin.
4. For Android emulator development use `flutter run -d <device> --dart-define=API_BASE_URL=http://10.0.2.2:4000/api/v1`. For physical devices and production, use an HTTPS API reachable from the device, and configure the backend CORS origin where applicable. Release Android builds disallow cleartext HTTP.

Run `flutter devices` to choose an available target. iOS and macOS builds require a Mac with Xcode. Signing, a unique application ID, store registration, and platform permissions must be configured for a release. Do not publish with the example Android debug signing key.

## Test

Run `npm ci` then `npm test` in `backend/`. Unit calculations run by default. The integration suite requires a **dedicated disposable** replica-set database and deletes all of its contents. See `backend/API.md` for `TEST_MONGODB_URI` and detailed commands.

Run `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter build web` from `app/`. Test native reminder delivery and layout on each target device before release; Android, iOS and desktop platform builds need their respective SDKs and signing setup.

## Configure and deploy

Use MongoDB Atlas or another authenticated replica set, a strong unique JWT secret, an HTTPS reverse proxy, restricted CORS origins, a production `WEB_APP_URL`, and a real SMTP server. Keep `.env`, database credentials and signing keys out of source control and the Flutter bundle. Back up MongoDB and test restoration. Set `TRUST_PROXY=true` only if a trusted proxy replaces forwarding headers. `backend/API.md` documents environment variables, endpoint contracts and deployment details.

The Flutter API endpoint is compiled with `--dart-define=API_BASE_URL=https://your-api.example/api/v1`. The browser version needs HTTPS or localhost for secure storage. Password resets require SMTP; a reset request intentionally returns the same response for registered and unregistered addresses. Enter the one-time code from the email in the reset screen.

## Boundaries and release work

- The Flutter app fetches a full authenticated snapshot for offline views; a paginated REST endpoint exists, but snapshot size will grow with account history. Profile large datasets before scaling.
- Device reminders are scheduled on Android, iOS and macOS when notifications are enabled and permitted. Web, Windows and Linux use the in-app notification center; background scheduling and delivery differ by platform. Server maintenance runs while the API is running and when snapshots are requested.
- The optional Firebase client bridge is a starting point only. Firebase project credentials, device-token registration, server-side FCM delivery, service-worker configuration and platform setup are not included. No remote notification delivery is claimed.
- Authentication and encryption use platform storage. Browser storage depends on the browser's security model and must not be treated like a hardware-backed keystore. Locally cached information can remain on a signed-out device so unsent changes are not lost.
- Dates for reports and server maintenance use the configured timezone. Verify device timezone behavior, offline conflict handling, accessibility, notification permissions, and every target platform in your deployment environment.
- This code has not been through an independent security review, load test, app-store review or production deployment. Treat it as development software until those checks, backup/recovery, monitoring and platform release configurations are completed.
- The Insights screen includes spending breakdowns and drilldowns, but not every visualization in the original specification. Monthly plans can save an edited total and selected category allocations; weekly category budgets are not supported. Dismissing a recommendation lasts only while the Insights screen is open, rather than persisting across sessions. Reports can include selected sections and dates.
- The interface currently offers INR, USD, EUR and GBP. The API accepts other ISO currencies, but clients must implement the proper minor-unit precision before using currencies with different decimal rules.
