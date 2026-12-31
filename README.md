# Tinystride

A small health-habit app for iPhone: steps from Apple Health with an evening reminder when you're
behind, exercise, water, medicines, a period tracker and up to 3 habits of your own. Every reminder
has its own switch and time. Everything stays on the phone unless you turn on Sync (below). No ads, no tracking.

The name on the Home Screen is set in one place: `APP_DISPLAY_NAME` in `project.yml`.

## What's in this build

- **Today:** the progress ring counts scheduled habits. Tap a card title to open its history and goal.
  Use the separate check, plus, pencil or timer button to log. Hold the card for undo, amounts and notes.
  Water follows your glass size and units. The steps graph covers seven days with today on the right.
  Medicine doses have their own Taken, Skip and Undo actions and stay outside the habit count.
- **Insights:** seven days of activity per habit, monthly reports and the Pro weekly review.
  Tap a habit for its calendar. The optional Cycle tab stays separate.
- **Apple Health:** steps, exercise minutes and workouts (and sleep, with Pro) are read for today and the last 5 weeks.
  Exercise counts as done when you reach your minutes goal, log any workout, or tick it by hand.
- **Reminders:** behind on steps (7 PM, only when you're under the goal, with the steps left), water
  (every few hours in a window, stops once you reach your goal), move break, bedtime, and one per
  custom habit. All off until you turn them on. On iOS 26, bedtime, behind-on-steps, the Sunday
  look-back and custom habit reminders can "Ring as an alarm" (AlarmKit): full screen with sound,
  even in Silent mode or a Focus. On older iOS, or if alarms aren't allowed, they stay notifications.
- **Deleting habits:** long-press a custom habit on Today, open it, or swipe it in Settings > Habits
  to delete it with its history, or archive it to hide it and keep the history (Settings > Archived
  habits brings it back). Built-in habits can't be deleted, only hidden from Today.
- **Settings:** goals, water in glasses or ml, glass size, which habits show, Apple Health on or off.
- **Rest days:** any habit but water can be every day, set weekdays (Mon, Wed, Fri) or a number of
  days a week (4 a week). Rest days don't break the streak, don't count in "2 of 6 done", fade on
  the habit's calendar, and skip that habit's reminders. Streaks, Today, the watch and the Sunday
  look-back all follow the schedule.
- **Backup and restore (free):** Settings > Backup saves everything to a JSON file in Files or iCloud
  Drive, and restores it on this or a new iPhone (this phone's Pro unlock is kept). Restore also
  takes the CSV export and fills in only days that have nothing logged.
- **Sync (free, off until you sign in under Settings > Sync):** keeps an iPhone and an Android phone the
  same: habits, ticks, water and goals. Medicines and Cycle have their own switch and are locked on the
  phone first, with a code only your phones have. The app works the same with no account and with no
  internet. Sign out keeps everything on the phone; Delete account removes the synced copy for good.
- **Period tracker (free, off until turned on in Settings > Cycle):** a Cycle tab with the
  cycle day, the next expected period, buttons for "started" and "ended", a month calendar (logged
  days filled, expected days dashed, an optional fertile-window estimate), flow, symptoms and a note
  per day, and the last six periods with averages. Predictions use the whole history (last 12
  cycles, recent ones weigh more, a missed period doesn't drag the average), show a date range that
  widens when cycles are irregular, and learn the gap between ovulation and the period from
  ovulation tests and waking temperatures logged in the app or read from Apple Health (including
  Apple Watch wrist temperature). They're estimates, not birth control. A period logged by mistake
  can be undone for a few seconds after the tap, or removed later by tapping any of its days and
  choosing "Remove this period" (flow is cleared; symptoms and notes stay). Optional: a heads-up 1 to 7 days before, a Face ID
  lock, and two-way sync of period days with Apple Health (off by default). Cycle data stays on the
  iPhone, isn't shown in widgets or on the watch, and is in the backup file.
- **Widgets:** a water widget (small and medium) with a + button that adds a glass without opening
  the app, a steps widget with a ring, and Lock Screen widgets for both. The steps widget shows the
  count the app last read from Apple Health, so it can be up to about an hour old.
- **Control Center:** a "Log a Glass of Water" button (iOS 18). It can also go on the Action button.
- **Siri and Shortcuts:** "Log water in Habits" and "How many steps today in Habits".

- **Pro (one-time unlock):** sleep from Apple Health (a night counts for the day you wake up),
  the monthly report and the doctor summary PDF, the Sunday look-back with a chart per habit and a
  Sunday 7 PM reminder, CSV export from Settings, and no limit on your own habits.

The Pro purchase works only once it's set up in App Store Connect, which comes with the TestFlight
step. Until then, sideloaded builds have a "Pro for testing" switch on the Pro page (Settings > Unlock
Pro), so every Pro feature can be tried now. Store builds never have that switch.

- **Apple Watch (Pro):** a big + button for water (double tap works too on newer watches), today's
  habits, steps read from Apple Health on the watch, and a water complication for the watch face.
  Glasses tapped on the watch are queued and reach the iPhone even if it's out of reach for a while.

The watch app comes inside the iPhone app. Whether a sideloaded build can install it depends on
Sideloadly; if the watch app doesn't appear in the Watch app's list on your iPhone, it needs the signed
TestFlight build.

Release prep (phase 7) is in `docs/`: the privacy policy, App Store text and the release checklist
(`docs/RELEASE.md`). TestFlight and the App Store come after Sudip's yes.

### Screenshots

Run **Screenshots** from the Actions tab. It builds for the simulator, opens the app with sample
data (the `-screenshots` launch argument, which never touches real data) and saves 6.9-inch iPhone
screenshots, plus Apple Watch ones when the runner has a watch simulator, as the run's artifact and
on the `screenshots` branch. The current set is in `docs/screenshots/` (iPhone 1320 x 2868, Watch 422 x 514).

Widgets, the Control Center button and Siri's water action need the shared App Group. In a
sideloaded build that depends on Sideloadly keeping it; if it doesn't, the widgets say so and the
app's Settings shows a note. A signed TestFlight or App Store build always has it.

## Install on your iPhone (no Mac needed)

From build 11 the app is Tinystride (bundle ID `app.tinystride`), so it installs as a new app next to
an older "Habits" copy. To keep your data: in the old app, Settings > Backup > save a backup; in
Tinystride, Settings > Backup > Restore. Then delete the old app.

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

## TestFlight

A signed build for TestFlight is made only by hand (Actions > Upload to TestFlight). The one-time
setup in App Store Connect and GitHub is in `docs/TestFlight.md`.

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

Choose your Team under **Signing & Capabilities**. The App Group is `group.app.tinystride`;
the bundle ID is `app.tinystride` (it can't change after the first TestFlight upload).

## Project layout

```
HabitTracker/          the app
├─ App/                entry point, app delegate
├─ Intents/            Siri phrases, "Steps Today"
├─ Services/           AppModel (state and actions), Apple Health, notifications, Pro purchase
└─ Views/              Today, habit history, Reminders, Settings, Welcome, Add habit, Pro pages
HabitWidgets/          water and steps widgets, Lock Screen widgets, Control Center button
HabitWatch/            Apple Watch app (water button, today's habits, steps from Health)
HabitWatchWidgets/     watch-face water complication
Shared/                compiled into the app and the widgets: App Group, data access, water actions
Packages/HabitCore/    pure Swift logic, tested on Linux
```
