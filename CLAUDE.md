# Tinystride, the habit tracker iPhone app

## Decisions log
- Read DECISIONS.md before starting work.
- Whenever we settle a design choice, library, scope change or trade-off, add one line to DECISIONS.md: date, the decision, and the reason.
- Never delete old entries. If a decision changes, add a new line that says what it replaces and why.

## The plan
- The build plan is Sudip's doc "Habit tracker iPhone app: build plan" (Dec 16, 2026): 7 phases, Apple frameworks only, free core plus a one-time ₹499 Pro unlock, no ads, no subscription, no analytics, data stays on the phone (except for what a person syncs, see Sync).
- Anything new goes through DECISIONS.md with a reason before it is built (the plan's guard against feature creep).

## Code layout
- `Packages/HabitCore`: models, day totals, streaks, reminder planning, the JSON store. Foundation only, so `swift test --package-path Packages/HabitCore` runs on Linux (the `swift:6.2-noble` Docker image works). Put logic here whenever it doesn't need an Apple-only framework, and test it.
- `HabitTracker/`: SwiftUI app. `Services/AppModel.swift` holds the state and every action; screens call it, never the store directly.
- `HabitWidgets/`: widget extension (water and steps widgets, Lock Screen widgets, Control Center button). It reads `Glance` from HabitCore and never talks to Apple Health.
- `Shared/`: compiled into both the app and the widgets: App Group lookup, `HabitData` (store access, logging water, reloading widgets) and the water App Intents. Anything here must be extension-safe.
- `HabitTracker/Intents/`: Siri phrases and intents that need the app (steps reads Apple Health).
- Pro: `HabitCore/Pro.swift` has the dev-time timer, sleep night rule, `WeekReview` and `CSVExport`; `Services/ProStore.swift` is the StoreKit 2 purchase (product `app.tinystride.pro`, not created in App Store Connect yet); `Views/ProViews.swift` has the paywall, look-back and export. Sideloaded builds are compiled with the `SIDELOAD` flag, which shows a Pro test switch; never ship a store build with it (see TestFlight below for its TestFlight-only switch).
- `HabitWatch/` and `HabitWatchWidgets/`: Apple Watch app and its complication (watchOS 11). The watch has its own storage: the iPhone sends a `WatchSnapshot` (HabitCore/Watch.swift) as WatchConnectivity application context from `Services/WatchLink.swift` on every change; watch water taps come back as queued `WatchTap`s (transferUserInfo) and the phone logs them with source `.watch`, skipping ids it already applied. The watch shows unconfirmed taps on top of the phone's count.
- Data is one JSON file in the App Group folder (`HabitFileStore`). Every change loads the newest copy first, so taps from widgets or Siri aren't lost.

## Android
- `android/` is a separate Kotlin app (see `android/README.md`). It never changes the iPhone app, and `android/core` follows `Packages/HabitCore`: when logic, wording or the saved format changes there, change it in both and run the checks in `android/README.md`.
- Android builds have their own numbers (`androidBuild` in `android/gradle.properties`). Never put its signing key in the repo or in GitHub.

## Building
- No Mac needed. GitHub Actions builds the app (`.github/workflows/build.yml`): HabitCore tests on Linux, then an unsigned IPA on a GitHub Mac, published as a Release. Install with Sideloadly (see README).
- The repo is public, so builds are free, but keep Mac runs few anyway. Work on a branch (only Linux tests run there) and push to main when a phase is ready to build. Don't add Mac jobs that run on every push.
- Ask Sudip first before TestFlight, App Store Connect, signing, changing the bundle ID, setting prices or in-app purchases, or anything else paid or public.
- TestFlight: `.github/workflows/testflight.yml`, started by hand only, with setup in `docs/TestFlight.md`. Store builds never get `SIDELOAD`; `TESTFLIGHT_PRO_SWITCH` shows the Pro test switch only when running from TestFlight, and the build for App Review is uploaded without it. Change bundle IDs only with `scripts/set-bundle-id.sh`.
- Never put keys, certificates or .p8 files in the repo or in chat.
- The app's name lives in one setting, `APP_DISPLAY_NAME` in `project.yml`.

## Health data
- Read only, except water later if the user allows it. Never store Health-read values in iCloud (App Store Guideline 5.1.3(ii)); sync leaves out everything read from Health too.

## Sync
- `HabitCore/Sync*.swift` and `android/core/…/Sync*.kt` are twins: joining rules (`Sync`, `SyncView`, `SyncEngine`), requests (`SyncServer`), the lock for medicines and Cycle (`SyncLock`), the Sync page's logic (`SyncKeeper`). Change both or neither; key names in the files must never change meaning. The app side is `Services/Syncing.swift` with `Views/SyncView.swift`.
- `supabase/test/start.sh` starts a real Supabase in Docker and `check.py` tries to break in. With `SYNC_TEST_SERVER=http://127.0.0.1:54321` the core tests use it; without it they skip those cases. `android/interop/both.py --server` lets both codes share an account.
- A new field in `AppData` that should sync goes in `SyncView` (both). One that shouldn't needs nothing.
- Only the publishable key belongs in the repo. Never a secret or service key, a database password or the Google client secret.
- Save the data first and the sync state after it, never the other way round.
