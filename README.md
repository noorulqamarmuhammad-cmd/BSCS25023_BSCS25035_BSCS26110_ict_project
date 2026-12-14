# Linkora: Pakistan's Lost & Found Network

*Lost. Found. Reconnected.*

Linkora connects people who lost something with people who found it. It suggests
matches with an explainable scoring algorithm, then protects the handover with a
private, multi-step ownership check. A match is **never** proof of ownership.

## What is in this repository

```
linkora/
├── supabase/
│   ├── migrations/
│   │   ├── 001_schema.sql     tables, constraints, indexes, triggers, Row Level Security
│   │   ├── 002_matching.sql   matching engine (weighted score + explanations)
│   │   ├── 003_workflow.sql   claims, private verification, handover code, search, admin
│   │   ├── 004_storage.sql    image bucket + storage policies
│   │   └── 005_chat.sql       private finder-owner chat (opens after approval)
│   ├── seed.sql               9 test users + sample reports in 8 Pakistani cities
│   └── tests/
│       ├── 00_local_shim.sql  stand-ins for Supabase objects (local Postgres only)
│       ├── 01_flow_test.sql   end-to-end test of the whole journey (20 checks)
│       └── 02_chat_test.sql   chat + own-reports-never-match tests
├── app/                       Flutter app (Android, iOS, web)
│   ├── lib/core/              config, theme, translations (English + Urdu), constants
│   ├── lib/services/api.dart  every call to the backend
│   ├── lib/screens/           home, search, report forms, my reports, claims, admin ...
│   └── test/smoke_test.dart
├── scripts/test_db.sh         runs migrations + seed + DB tests on local PostgreSQL
└── docs/DEPLOYMENT.md         step-by-step setup and deployment
```

## Architecture in one picture

```
Flutter app ──HTTPS──▶ Supabase
                         ├─ Auth (email + password)
                         ├─ Postgres: tables + RLS + SQL functions (matching, verification)
                         └─ Storage: report photos
Maps: OpenStreetMap tiles (flutter_map). Reverse geocoding: Nominatim (on demand).
```

There is no custom server. All rules live in the database as SQL functions, so a
modified app cannot bypass them. This is the key design decision to explain in a viva.

## How matching works (explainable and configurable)

A new report triggers `run_matching_for_report`. Hard rules first: same category,
different owners, found on or after the loss date, within 30 days. Then a weighted score:

| Signal | Default weight |
|---|---|
| Item name similarity (trigram) | 0.25 |
| Description + distinguishing words overlap | 0.20 |
| Colour and brand | 0.20 |
| Distance (10 km radius in one city, 700 km across cities) | 0.20 |
| Days between loss and find | 0.15 |

Score 0.75 or more = **Strong match**, 0.50 to 0.75 = **Possible match**. Every match stores
its reasons ("Matching colour", "About 0.1 km apart"). Weights and thresholds are rows in
`matching_config`, so an admin can tune them without code changes.

## How ownership verification works

1. The finder stores private questions (for example "wallpaper?", "last 4 digits of IMEI").
   Answers marked *exact* are stored only as salted SHA-256 hashes. Answers marked
   *review* are readable only by the finder.
2. The owner sees only the questions. Wrong exact answers reject the claim; the third
   failure flags it for an admin. High-value categories also need written extra proof.
3. The finder approves, rejects, or asks for more proof. Several claimants on one item raise a risk flag.
4. After approval a private in-app chat opens so they can agree where to meet (no phone numbers or emails are shown). The owner gets a single-use 6-digit code (stored hashed, valid 48 hours, 5 tries).
   The finder enters it when they meet, then the owner confirms receipt. Only then is the item "Successfully returned".

Admins can moderate but **cannot read private answers** (blocked by Row Level Security).
No system can guarantee ownership; Linkora uses layered checks and safety guidance instead.

## Run the database tests (no Supabase account needed)

```bash
# needs PostgreSQL 14+ with the pg_trgm and pgcrypto extensions (contrib package)
PGUSER=postgres ./scripts/test_db.sh
```

You should end with `=== ALL DATABASE TESTS PASSED ===`. The test covers: report, match,
claim with wrong then right answers, finder review, handover code, return, duplicates,
multiple claimants, suspicious accounts, unauthorised access, rate limits and public-view privacy.

## Run the app

See `docs/DEPLOYMENT.md`. Short version:

```bash
cd app
cp env.example.json env.json      # fill in your Supabase URL + anon key
flutter create . --project-name linkora --platforms=android,ios,web   # first time only
flutter pub get
flutter run --dart-define-from-file=env.json
```

Seed logins (password `Linkora@123`): `ali@linkora.test`, `ayesha@linkora.test`, `admin@linkora.test` ...

## Honest status and limits

- The database layer is tested end to end (20 automated checks).
- The Flutter app has **not been compiled or run** by the author of this code in the build
  environment (no Flutter SDK was available). Expect to fix a few small compile or version
  issues on first `flutter run`, and test every screen on a real device.
- Not built (planned extensions): phone OTP (needs a paid SMS provider), push notifications to a closed app
  (Firebase Cloud Messaging; in-app and phone alerts while the app is running ARE built), proof-photo uploads for claims, full RTL polish on every screen,
  Edge Functions, in-app chat.
- Nominatim and the public OSM tile server have strict usage policies. For real traffic use a
  commercial tile/geocoding provider.
