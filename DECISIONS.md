# Decisions

This file records design decisions for this project, one line each: the date, the decision, and the reason.
Claude Code reads it before starting work and adds a line whenever we settle a design choice, library, scope change or trade-off.
Old entries are never deleted. When a decision changes, a new line says what it replaces and why.

- 2026-12-16: iPhone only to start; Android out of scope. Reason: build for Sudip's own use first and keep the build small.
- 2026-12-16: Free core with a one-time ₹499 Pro unlock; no ads, no subscription. Reason: a generous price is the point of the app.
- 2026-12-16: Data stays on the phone; no account, server or analytics. Reason: privacy, and no running costs.
- 2026-12-16: Apple frameworks only. Reason: none of the jobs need a third-party library.
- 2026-12-16: All reminders free, each with its own switch and time. Reason: reminder control is the app's main value.
- 2026-12-17: Build it the same way as UnboxR and Orimetrix: XcodeGen project, GitHub Actions builds an unsigned IPA on a GitHub Mac, installed with Sideloadly from Windows. Reason: Sudip has no Mac.
- 2026-12-17: Code lives in a new private repo, habit-tracker-ios. Reason: same pattern as his other apps.
- 2026-12-17: Display name "Habits" as a neutral placeholder in APP_DISPLAY_NAME; bundle ID app.habittracker and App Group group.app.habittracker are placeholders too. Reason: the name isn't decided (Tickwell looked free); the bundle ID must be fixed before the first App Store upload, after which it can't change.
- 2026-12-17: Store data as one Codable JSON file in the App Group (HabitCore's HabitFileStore) instead of SwiftData. Reason: with no Mac, the app only compiles on scarce GitHub Mac minutes; plain Codable models compile and test on Linux, and widgets and Siri read the same file easily. The models keep every field optional-or-defaulted so a move to SwiftData or iCloud sync later stays possible.
- 2026-12-17: Pure logic (day totals, streaks, reminder planning, storage, card texts) lives in Packages/HabitCore, tested on a Linux runner before every Mac build. Reason: catches logic bugs without spending Mac minutes.
- 2026-12-17: Mac build runs only on pushes to main, one at a time; other branches run only the Linux tests. Reason: about 90% of December's free Actions minutes were already used (Dec 16), and Mac minutes count ten times.
- 2026-12-17: Minimum iOS 18, iPhone only, portrait. Reason: the plan's target; Control Center buttons need iOS 18.
- 2026-12-17: Water is stored in ml; shown in glasses (default 250 ml) or ml. Default goal 2,000 ml (8 glasses). Reason: one unit in storage keeps totals right when the glass size changes.
- 2026-12-17: Behind-on-steps reminder: the app plans 3 days of notifications ahead (under iOS's 64 limit, capped at 60), drops today's once the goal is met, and re-plans on open, on Apple Health background delivery (hourly observer on step count) and on a background app refresh. Later days use general text because their step count isn't known yet. Reason: iOS can't run a check at exactly 7 PM; this is the plan's approach.
- 2026-12-17: Exercise counts as done when Apple Health shows the minutes goal (default 30) or any workout that day, or when ticked by hand. Reason: the plan's rule.
- 2026-12-17: iOS hides whether read access to Health was refused, so Settings has a switch to log steps and exercise by hand instead. Reason: the plan says refusing Health makes them manual habits; the app can't detect the refusal itself.
- 2026-12-17: Unticking a habit keeps the day's note. Reason: a note like what you ate shouldn't vanish on a mis-tap.
- 2026-12-17: Custom habits are archived, never deleted, and their reminder is switched off. Reason: history stays; the free limit of 3 counts only habits that aren't archived.
- 2026-12-17: Streak counts back from yesterday while today isn't done yet. Reason: the streak shouldn't look lost in the morning.
- 2026-12-17: Repo made public. Reason: GitHub stopped builds when the account's free minutes ran out; Sudip chose public so builds are free.
- 2026-12-17: Widgets, Control Center and Siri read one `Glance` built from the saved data, not Apple Health. Reason: the plan says widgets show the app's saved value; one source keeps every surface's numbers the same.
- 2026-12-17: Widgets refresh when the app saves (including after each Apple Health read) and at midnight. Reason: enough for a daily tracker without a frequent widget timeline.
- 2026-12-17: Separate water intents for the widget, Control Center and Siri, each logging its own source. Reason: history shows where a glass came from; only the Siri one appears in Shortcuts.
- 2026-12-17: "Steps today" in Siri runs in the app and reads Apple Health first, falling back to the saved count. Reason: the freshest answer when the phone is unlocked.
- 2026-12-17: When a sideloaded install has no App Group, the widgets show a note and the + button does nothing. Reason: otherwise the widget would log into its own empty copy and the glass would never reach the app.
- 2026-12-17: Copying water to Apple Health is left for later. Reason: needs write permission and a sharing prompt; reading is enough for daily use now.
- 2026-12-17: Pro unlock through StoreKit 2 with one non-consumable product, app.habittracker.pro; the product, its price and App Store Connect setup wait for Sudip's yes. Reason: one-time purchase per the plan; nothing paid or public without his say.
- 2026-12-17: Sideloaded builds are compiled with a SIDELOAD flag that adds a "Pro for testing" switch, and StoreKit never turns Pro off in them. Reason: the purchase can't work before App Store Connect, and Sudip needs to try the Pro features now. Store builds don't get the flag.
- 2026-12-17: Sleep and dev time stay hidden from Today, widgets and the look-back unless Pro is on; their data is kept. Reason: Pro gating without losing history if Pro is restored later.
- 2026-12-17: A night's sleep counts for the day you wake up: asleep time ending before 6 PM belongs to that day, later naps to the next. Overlapping samples (iPhone and Watch) are merged. Reason: matches how people say "I slept 7 hours last night" and avoids double counting.
- 2026-12-17: The dev-time timer is saved in the data file (start time only), so it survives the app closing. Stopping splits the minutes across midnight and caps a single run at 16 hours. Reason: a forgotten timer shouldn't log a whole day.
- 2026-12-17: The Sunday look-back covers the 7 days up to today and compares days done with the week before; it opens from the Today screen and from the Sunday 7 PM reminder. Reason: the plan's weekly review, with Swift Charts.
- 2026-12-17: CSV export has one row per habit per day: date,habit,kind,value,unit,goal,done,note, water in ml, shared through the iOS share sheet. Reason: opens in any spreadsheet; no server.
- 2026-12-17: Apple Watch app is a single-target watchOS 11 app embedded in the iPhone app, plus a WidgetKit complication; Pro only, as the plan says. Reason: the modern watch app layout, and no WatchKit extension target to maintain.
- 2026-12-17: The iPhone is the only source of truth. It sends the watch a snapshot of today on every change; the watch sends each water tap as a queued message with its own id and day, and the phone ignores an id it has already logged. Reason: an App Group can't be shared between phone and watch, and queued messages arrive even when the phone is out of reach.
- 2026-12-17: The watch adds taps the phone hasn't confirmed yet on top of the phone's count, and forgets unconfirmed taps after a week. Reason: the count goes up the moment you tap, without double counting once the phone catches up.
- 2026-12-17: On the watch, steps are the higher of Apple Health on the watch and the iPhone's saved count. Reason: the plan has the watch read steps itself; the higher number avoids showing an older count.
- 2026-12-17: The watch list is read-only apart from water; ticking other habits from the watch is left for later. Reason: the plan's watch scope is the habits list and a water button.
- 2026-12-17: The water complication shows the count the watch app last saved and starts again at 0 after midnight. Reason: complications can't ask the iPhone; it updates whenever you tap or open the watch app.
- 2026-12-17: App Store screenshots come from a manual Screenshots workflow that runs the app in the simulator with a `-screenshots` launch argument: sample data from HabitCore's `Demo`, kept in a temporary folder, with no permission prompts, notifications or StoreKit. Reason: no Mac; sample data looks real without showing anyone's own logs.
- 2026-12-17: Cleaner placeholder icon (the check mark now sits inside the ring), drawn by scripts/make_icon.py and shared by the watch app. Reason: the old check mark poked through the ring; the real icon waits for the name.
- 2026-12-17: Privacy policy and App Store text are drafts in docs/, with the support email and effective date left as placeholders. Reason: the email isn't decided, and a personal address shouldn't go into a public repo without Sudip's say.
- 2026-12-17: Privacy label answer is "Data Not Collected". Reason: nothing leaves the device; Apple handles purchases and opt-in crash reports.
- 2026-12-17: The Screenshots workflow also pushes the pictures to a screenshots branch, and the current set is kept in docs/screenshots/. Reason: run artifacts can't be downloaded from Claude's environment, but git can.
- 2026-12-17: Habits can have rest days: every day, set weekdays, or N days a week (1 to 6). Rest days are skipped by the streak, and for N a week up to 7 minus N missed days each week count as rest. Water stays every day. Reason: Sudip asked for it before launch; losing a streak to a planned rest day is a common reason people quit habit apps.
- 2026-12-17: Backup and restore are free, in Settings: a full JSON backup saved wherever the user picks (Files, iCloud Drive), and restore that also reads the CSV export back in, filling only empty days. CSV export stays Pro. Reason: Sudip asked for getting data back now; keeping your own data safe shouldn't need Pro.
- 2026-12-17: iCloud sync stays for after launch. Reason: it needs an iCloud container on the App ID and a signed build with that entitlement from Sudip's developer account, and sideloaded builds drop it, so it can only be tested through TestFlight; the backup file in iCloud Drive covers moving phones until then.
