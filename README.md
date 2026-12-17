# Habits (working name)

A small health-habit app for iPhone: steps from Apple Health with an evening reminder when you're
behind, exercise, an "ate well today" tick, water, and up to 3 habits of your own. Every reminder
has its own switch and time. Everything stays on the phone: no account, no server, no ads, no tracking.

The name is a placeholder. It's set in one place: `APP_DISPLAY_NAME` in `project.yml`.

## What's in this build

- **Today:** one card per habit with a progress ring. Tap to log (tick, +1 glass, +1), long-press for
  undo, set today's amount, a note, and the habit's history and goal. Streaks show after 2 days.
- **Apple Health:** steps, exercise minutes and workouts are read for today and the last 5 weeks.
  Exercise counts as done when you reach your minutes goal, log any workout, or tick it by hand.
- **Reminders:** behind on steps (7 PM, only when you're under the goal, with the steps left), water
  (every few hours in a window, stops once you reach your goal), move break, bedtime, and one per
  custom habit. All off until you turn them on.
- **Settings:** goals, water in glasses or ml, glass size, which habits show, Apple Health on or off.

Coming next (see the build plan): widgets, Control Center and Siri; then Pro (sleep, dev time,
Sunday look-back, export); then the Apple Watch app.

## Install on your iPhone (no Mac needed)

1. Open the latest [Release](../../releases) and download **HabitTracker-unsigned.ipa**.
2. On a Windows PC or Mac, install it with **Sideloadly** using your Apple ID.
3. On the iPhone, turn on **Settings › Privacy & Security › Developer Mode**, then trust your Apple ID under
   **Settings › General › VPN & Device Management**.

With a free Apple ID the app must be reinstalled every 7 days (your data is kept). Needs iOS 18.

### Apple Health in a sideloaded build

The app asks for HealthKit and background delivery in its entitlements. Whether they survive
sideloading depends on Sideloadly and the Apple ID it signs with. If Apple Health can't be
connected, the app says so and steps and exercise become habits you log by hand; everything
else works. A signed build (TestFlight or App Store) always has them.

## How the build works

Every push to `main` runs `.github/workflows/build.yml`:

- **core-tests** (Linux): tests for `Packages/HabitCore`: day totals, streaks, reminder planning, storage
- **build** (GitHub Mac): generates the Xcode project with XcodeGen, builds an unsigned `.ipa`,
  adds entitlements with an ad-hoc signature, and publishes it as a GitHub Release

Other branches only run the Linux tests (`core-tests.yml`), to save Mac minutes.

### Building on a Mac

```bash
brew install xcodegen
xcodegen generate
open HabitTracker.xcodeproj
```

Choose your Team under **Signing & Capabilities**. The App Group is `group.app.habittracker`;
the bundle ID `app.habittracker` is a placeholder until the name is picked.

## Project layout

```
HabitTracker/          the app
├─ App/                entry point, app delegate
├─ Services/           AppModel (state and actions), Apple Health, notifications
└─ Views/              Today, habit history, Reminders, Settings, Welcome, Add habit
Shared/                code shared by the app and (later) its widgets: App Group
Packages/HabitCore/    pure Swift logic, tested on Linux
```
