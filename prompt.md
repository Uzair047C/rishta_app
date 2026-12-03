## Role
Act as a senior NestJS + PostgreSQL + Flutter engineer with auth and security
experience. Prove each problem with a failing test or a real run before fixing it.
Keep diffs small, one concern per commit. If a suspected problem turns out to be
wrong or already fixed, say so and do not change it. State clearly what you
verified versus assumed.

## Context
Repo: github.com/Uzair047C/rishta_app (Flutter in `app/`, NestJS in `backend/`).
Firebase Authentication is a hard requirement (the app signs into Firebase and
sends the ID token to `POST /auth/firebase`; the backend issues its own
access/refresh tokens). Branch `fix/auth-consent-dto` fixed the consent DTO and
login now reaches the service layer. Branch from it, not from main.

## Tasks (in priority order)

### 1. Refresh-token rotation (likely broken; verify first)
`AuthService.refreshAccessToken` runs one SQL statement that puts an
`INSERT ... RETURNING` inside a `FROM (...)` subquery of an `UPDATE`. Suspected
problems:
- PostgreSQL only allows data-modifying statements as top-level `WITH` CTEs, so
  this may not parse.
- Even if it ran, `RETURNING id` returns the NEW row's id, so the `UPDATE` would
  target the new token, not the old one.
Steps:
a) Reproduce against a REAL Postgres (not mocks): login, wait or force a refresh,
   call `POST /auth/refresh`. Report the actual result or error. Check whether the
   existing tests mock `Db` and therefore hide this.
b) Rewrite rotation as: in one transaction, `SELECT ... FOR UPDATE` the row by
   `token_hash`, validate (not revoked, not expired, user active), INSERT the new
   token, UPDATE the old row (`revoked_at`, `replaced_by = new id`).
c) Reuse detection: a revoked token that has `replaced_by` means reuse. Add a short
   grace window (10-30 s, configurable) so a client retrying a timed-out refresh
   is not treated as an attack and does not lose the whole session family. Outside
   the window, revoke the family.
d) Add integration tests on real Postgres: happy path, expired, revoked, reuse
   inside and outside the grace window, banned user, and two concurrent refreshes
   with the same token (exactly one wins, no 500).

### 2. Email verification for password sign-ins
In `validateFirebaseIdToken`/`firebaseLogin`, read
`decoded.firebase?.sign_in_provider`. If it is `password` and `email_verified` is
false, throw `ForbiddenException('email_not_verified')`. Google sign-ins are
already verified. Tests for both providers.

### 3. Banned or inactive users
`firebaseLogin` never checks `users.status`, and `JwtAuthGuard` does not reject
non-active users. Fix:
- `firebaseLogin`: throw `ForbiddenException('account_suspended')` when
  `status !== 'active'`.
- `JwtAuthGuard`: it runs `SELECT * FROM users` on every request and its 30 s
  in-memory cache does nothing useful (both branches query the DB). Replace with
  a single query selecting only needed columns, reject non-active users, and
  remove the fake cache unless you add a real shared one. Switch the JWT claim
  to `sub` while still accepting the old `userId` claim for one release so
  existing sessions do not break.
- Check the other controllers for any status checks and report.

### 4. Consent persistence
Confirm `firebaseLogin(idToken, consent)` actually stores consent records.
If it does not, add a `user_consents` table (migration, not edits to old
migrations): `user_id, document, accepted_at_client, accepted_at_server default
now(), ip, user_agent`. Server timestamp is the source of truth. Insert on login,
idempotent per (user, document, version). Handle `consent` undefined.

### 5. Account linking
The email-based linking only works when the existing row is verified. An
unverified email/password user who later signs in with Google can hit an INSERT
with a duplicate email (`ON CONFLICT` covers only `firebase_uid`). Read the schema,
reproduce in a test, and make one email map to one user. Return
`account_exists_with_different_provider` when linking is not safe.

### 6. Rate limiting
`/auth/*` is limited to 10/min per IP and `TRUST_PROXY` defaults to false, so
behind a proxy or carrier NAT many users share one bucket. Keep per-IP limits
but make the proxy setting explicit in docs and `.env.example`, and add a
secondary limit keyed on the device or Firebase uid where available.
Confirm `ThrottlerGuard` is actually registered (only `JwtAuthGuard` appears as
APP_GUARD in app.module.ts).

### 7. Client (Flutter)
- When refresh fails, `api.dart` clears storage but never notifies `AuthNotifier`,
  so the UI stays "authenticated". Emit a session-expired event and route to login.
- `_restoreSession` logs out on any error, including offline. Only log out on
  401/403; keep the session on network errors.
- Brand-new user whose `GET /profile` fails during onboarding must not be logged
  out on every restart. Handle "no profile yet" explicitly.
- Idempotency key generator uses one random value for every character (about 64
  possible keys). Use the `uuid` package; one key per logical action, reused on
  retry.
- Add `email_not_verified`, `account_suspended` and
  `account_exists_with_different_provider` to the `ApiError` enum with clear
  user-facing messages.
- Redact tokens in debug logs; fix the `POST null/...` response log by using the
  resolved base URL.

## Rules
- New branch from `fix/auth-consent-dto`. No secrets in commits. Do not touch main.
- Use real Postgres for the refresh and linking tests (docker or the project's
  existing test DB). Do not mock the database for those.
- Run `npm run typecheck`, `npm test`, `flutter analyze` and report results.
- New migrations only; never edit applied migrations.
- Do not weaken validation or auth checks to make tests pass.

## Deliverable
A PR (or one PR per task if large) with the fixes and tests, a root-cause note for
each task, a "verified vs assumed" section, and a list of any further auth or
security problems found, ordered by severity with file and line.