# DIU Pulse — Smart Events and Club Activities Hub

Final Year Design Project, Department of CSE, Daffodil International University.

- **Developer:** Md. Redwan Hossain Hridoy (ID 0242310005101727)
- **Supervisor:** Ms. Nazmun Nessa Moon, Associate Professor, Dept. of CSE
- **Co-supervisor:** Abdullah Al-Amin, Lecturer, Dept. of CSE

A Flutter (Android) app where DIU students and employees discover campus events,
mark the ones they are Interested in and get reminders; organizer admins publish and manage
their club's or institute's events; Super Admins manage organizers, admins and
the whole system.

## Technology

Flutter 3.38 (Dart 3.10) · Riverpod 3 · Supabase (PostgreSQL with Row Level
Security, Auth with email codes, Storage, Realtime, Edge Functions, pg_cron) ·
Firebase Cloud Messaging and Crashlytics · flutter_local_notifications · Brevo (event emails) ·
GitHub Pages (legal pages) · GitHub releases (APK updates).

## Run

1. `flutter pub get`
2. In Android Studio choose a run configuration: **DIU Pulse (dev)**, **(prod)** or **(demo)**.
   From a terminal: `flutter run --dart-define-from-file=env/dev.json`.
3. `env/*.json` hold the Supabase URL and *publishable* key per environment
   (git-ignored; copy `env/example.json` to create one).
4. Two builds from the same code (CR-25): `--dart-define=DISTRIBUTION=github` (default,
   self-updates from GitHub releases) or `=play` (Google Play in-app updates, no install
   permission). `scripts/build_release.ps1` sets it; deploy and release steps for 1.1 are in
   `docs/UPDATE_1_1_DEPLOY.md` (step-by-step: `docs/SETUP_AND_DEPLOY_GUIDE_1_1.md`).

## Folders

| Folder | Contents |
|---|---|
| `lib/core` | configuration, theme, utilities, shared widgets, services |
| `lib/data` | models, repository interfaces, Supabase and demo implementations |
| `lib/state` | Riverpod providers and controllers |
| `lib/features` | screens, one folder per area |
| `supabase/migrations` | database schema, rules and security, in order |
| `supabase/functions` | Edge Functions (TypeScript / Deno) |
| `supabase/tests` | database security tests |
| `supabase/manual` | one-off SQL you run by hand (e.g. the Original Super Admin) |
| `docs` | step-by-step instructions for each build stage (`RELEASE.md` for release builds) |
| `scripts` | `build_release.ps1` — production release build |
| `store` | Google Play icon and feature graphic |
| `.github/workflows` | CI: analyze, tests, Edge Function checks, database security tests; weekly encrypted production backup |

## Design

Every screen follows **DIU Pulse — UI & Visual Design Guide (v2, for app 1.1)**: Light and
Dark themes, Plus Jakarta Sans (bundled in `assets/fonts/`), Lucide icons. Summary and
decisions: `docs/UPDATE_1_1_DESIGN.md`. Screenshots for the guide:
`flutter test tool/screens/capture_test.dart --update-goldens` (`SCREENS_DARK=1` for Dark).

Progress and decisions: see **BUILD_PROGRESS.md**.

## Tests

- `flutter test` — 139 widget and unit tests on demo data (no network).
- `deno test -A supabase/functions/tests/` — notification rules and link-preview detection (10 tests).
- `supabase/tests/security_rules_test.sql` — 236 database security checks (dev project or a
  local Supabase only; everything is rolled back).
