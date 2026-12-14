# Deployment guide

## 1. Create the Supabase project (free tier is enough for a student project)

1. Create an account at supabase.com and a new project. Save the database password.
2. Project Settings > API: copy the **Project URL** and the **anon public key**.
   Never put the `service_role` key in the app or in git.
3. Authentication > Providers: keep **Email** on. For a demo you may turn off
   "Confirm email" so sign-up works instantly; for real use keep it on.
4. Free-tier limits change, so check the current pricing page. Free projects can be paused when inactive.

## 2. Apply the database

Option A: Supabase CLI (recommended)
```bash
npm i -g supabase
supabase login
supabase link --project-ref YOUR-PROJECT-REF
supabase db push          # applies supabase/migrations/001..004
```
Option B: open SQL Editor and run the four files in `supabase/migrations/` in order.

## 3. Create the first admin

Sign up in the app with your own email, then in the SQL Editor run:
```sql
update public.profiles set role = 'admin' where id = (select id from auth.users where email = 'you@example.com');
```

## 4. Optional: load demo data

`supabase/seed.sql` inserts test users directly into `auth.users`. That works on the local
Supabase stack (`supabase start`). On the hosted project, prefer creating users through the
app and skipping the seed, or editing it so only the reports part runs. Never load test
accounts with a known password into a production project.

## 5. Configure and run the app

```bash
cd app
cp env.example.json env.json        # fill SUPABASE_URL and SUPABASE_ANON_KEY (env.json is git-ignored)
flutter create . --project-name linkora --platforms=android,ios,web   # first time only
flutter pub get
flutter run --dart-define-from-file=env.json
```

Platform permissions to add after `flutter create`:
- **Android** `android/app/src/main/AndroidManifest.xml`: `INTERNET`, `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`.
- **iOS** `ios/Runner/Info.plist`: `NSLocationWhenInUseUsageDescription`, `NSPhotoLibraryUsageDescription`.

Build: `flutter build apk --dart-define-from-file=env.json` (Android) or
`flutter build web --dart-define-from-file=env.json` (web; host the `build/web` folder on any static host).

## 6. Test checklist (manual, on a real device)

1. Sign up two accounts (A owner, B finder).
2. B: "I found something" > phone, add 2 private questions with answers.
3. A: "I lost something" > similar phone, same area. A gets a notification and a match in My Reports > Matches.
4. A: "This is mine: verify". Try wrong answers first (rejected), then correct ones.
5. B: My Reports > Claims: review answers, approve.
6. A: get handover code. B: enter the code. A: confirm receipt. Both reports become Returned.
7. Admin account: statistics, suspend a user, remove a report. Confirm admins cannot see private answers.

## 7. Costs and paid services

| Feature | Cost |
|---|---|
| Supabase (DB, auth, storage) | Free tier, then paid. Check limits |
| OpenStreetMap tiles / Nominatim | Free but fair-use only. Use a paid provider for real traffic |
| Phone OTP | Needs a paid SMS provider (not included) |
| Push notifications (FCM) | Free, extra setup (not included) |
| Google Play / App Store accounts | One-time / yearly fee if you publish |
