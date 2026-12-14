# Update guide: chat + notifications

Do the steps in order. About 15 minutes.

## 1. Update the database (Supabase)
1. Open your project > **SQL Editor** > **New query**.
2. Paste the whole file `supabase/migrations/005_chat.sql` and click **Run**. It must say Success.

## 2. Copy the new app files
In the new zip, open `linkora/app/`. Copy these into your own `app` folder and choose **Replace**:
- the whole `lib` folder
- `pubspec.yaml`

Do NOT replace your `android` folder or your `env.json`.

## 3. Allow notifications on Android
Open `android/app/src/main/AndroidManifest.xml`. Next to the other `<uses-permission ...>` lines (above `<application`), add:
```
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
```

## 4. Turn on "desugaring" (needed by the notification package)
Open `android/app/build.gradle.kts` (or `build.gradle` if you have that instead).

**If the file ends in `.kts`:**
1. Inside `android { ... compileOptions { ... } }` add this line:
   ```
   isCoreLibraryDesugaringEnabled = true
   ```
2. At the bottom of the file add (or add the line inside an existing `dependencies { }` block):
   ```
   dependencies {
       coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
   }
   ```

**If the file is `build.gradle` (Groovy):**
1. Inside `compileOptions { ... }` add: `coreLibraryDesugaringEnabled true`
2. Add at the bottom: 
   ```
   dependencies {
       coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'
   }
   ```

## 5. Rebuild
```
cd C:\Users\Admin\Downloads\Linkora\linkora\app
flutter pub get
flutter build apk --release --dart-define-from-file=env.json
```
Share the new `app-release.apk` from `build\app\outputs\flutter-apk\` (do not open it in VS Code). On each phone install it over the old one. If Android says "App not installed", uninstall the old Linkora first.

## 6. Test with TWO different accounts
Linkora never matches your own reports, so one account cannot test matching.
1. Phone A (finder): sign in, **I FOUND SOMETHING**, add private questions.
2. Phone B (owner): sign in, **I LOST SOMETHING** with a similar item. The "Report saved" box now says whether a match was found.
3. Both phones get an alert (a banner inside the app, or a phone notification if the app is in the background).
4. B: My Reports > Matches > **This is mine: verify**, answer the questions.
5. A: My Reports > Claims > **Approve**.
6. Now both people see a **Chat** button (Matches card for the owner, Claims card for the finder). Use it to agree on a safe public place. The phone icon sends your number only if you choose.
7. B: get the handover code. A: enter it. B: confirm. Done.

## What changed
- **Chat** between finder and owner after the finder approves. Nobody sees the other person's phone number or email unless they send it themselves.
- **Notifications:** bell with a count on Home, My Reports and Profile; a badge on the My Reports tab; a banner when something new arrives; phone notifications; a **Phone alerts** switch in Profile; Android asks for permission after first sign-in.
- **Clear feedback after reporting:** tells you how many matches were found, or why none yet.

## Limits (be honest in your viva)
- Phone notifications work while the app is open or recently in the background. If Android has fully closed the app, the alert shows when the user opens it again. Alerts to a closed app need Firebase Cloud Messaging (free, extra setup, not included).
- Chat is text only.
