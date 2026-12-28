# TestFlight builds

Pushes to `main` still build only the unsigned copy for Sideloadly. A signed build for TestFlight
runs only when you start it: GitHub > Actions > **Upload to TestFlight** > Run workflow.
Everything here can be done from a Windows PC and an iPhone. No Mac needed.

In the examples below the bundle ID is `app.daystrong`. Use the one that matches the app's name.

## What TestFlight needs now (only you can do these, in this order)

1. **Pick the app's name**, then set the bundle ID to match. The bundle ID can never change after
   the first upload, and customers don't see it. Claude can do this, or run in Git Bash:
   `sh scripts/set-bundle-id.sh app.daystrong`. The name on the Home Screen is `APP_DISPLAY_NAME`
   in `project.yml`. The upload refuses to run while the bundle ID is still `app.habittracker`.

2. **Register the IDs.** developer.apple.com > Certificates, Identifiers & Profiles > Identifiers > **+**.
   Make the App Group first, then the four App IDs (type App, Bundle ID "Explicit"):

   | Type | Identifier | Description | Capabilities to tick |
   |---|---|---|---|
   | App Groups | `group.app.daystrong` | Daystrong group | |
   | App ID | `app.daystrong` | Daystrong | **HealthKit**, **App Groups** (pick the group above) |
   | App ID | `app.daystrong.widgets` | Daystrong widgets | **App Groups** |
   | App ID | `app.daystrong.watchkitapp` | Daystrong watch | **HealthKit**, **App Groups** |
   | App ID | `app.daystrong.watchkitapp.widgets` | Daystrong watch widgets | **App Groups** |

   For App Groups, after ticking it press **Configure** (or Edit) and select `group.app.daystrong`.
   In-App Purchase is on for every App ID already. Nothing else is needed: alarms (AlarmKit),
   notifications, widgets, Siri shortcuts and the watch link don't need a capability.

3. **Create the app record.** App Store Connect > Apps > **+** > New App.
   - Platforms: iOS. Name: the app's name (it can change until the first App Store release; if
     Apple says it's taken, add a subtitle-like part such as `Daystrong: Habit Tracker`).
   - Primary language: English (U.S.). Bundle ID: `app.daystrong`. SKU: `HABITS001`.
     User access: Full Access.

4. **API key.** The key from UnboxR's TestFlight setup works here too (same Apple team), if you
   still have its `.p8` file. Otherwise: App Store Connect > Users and Access > Integrations >
   App Store Connect API > **+**. Name `GitHub`, Access **Admin** (Xcode needs Admin to create the
   cloud signing certificate itself). Download the `.p8` (only possible once) and note the
   Key ID and the Issuer ID.

5. **Repository secrets.** GitHub > habit-tracker-ios > Settings > Secrets and variables > Actions >
   New repository secret, one for each. Put the key only here, never in the repo or a chat.

   | Secret | Value |
   |---|---|
   | `APPLE_TEAM_ID` | 10-character Team ID (developer.apple.com > Account > Membership details) |
   | `ASC_KEY_ID` | the key's Key ID |
   | `ASC_ISSUER_ID` | the Issuer ID |
   | `ASC_PRIVATE_KEY` | open the `.p8` in Notepad and paste all of it, including the BEGIN and END lines |

6. **Start a build.** Actions > **Upload to TestFlight** > Run workflow (leave "Pro for testing"
   ticked). After 10 to 30 minutes it shows in App Store Connect > your app > TestFlight.

7. **Test it.** TestFlight > Internal Testing > **+** to make a group, add yourself, add the build.
   Install the **TestFlight** app on your iPhone and open the invite.
   - The TestFlight copy is a separate app from the sideloaded one, with its own data. To bring your
     habits over: in the sideloaded app, Settings > Backup > save a backup; in the TestFlight app,
     Settings > Backup > Restore.
   - Check: Apple Health permissions, the widgets, the watch app (Watch app on the iPhone >
     Available apps), reminders, a test alarm a minute ahead, and the Cycle tab.
   - Pro: Settings > Pro has a **Pro for testing** switch in TestFlight builds, because the
     in-app purchase isn't created yet. It never shows in the App Store version.

Export compliance: the app declares it uses no encryption of its own
(`ITSAppUsesNonExemptEncryption` = NO), so App Store Connect doesn't ask about it for each build.

## Only for the App Store release (not needed for TestFlight)

- Support email, and the privacy policy hosted at a public web address (`docs/privacy-policy.md`).
- Paid Apps agreement, tax and banking in App Store Connect > Business, then the ₹499 Pro in-app
  purchase (`app.daystrong.pro`, Non-Consumable, Family Sharing on). After that, Pro can be bought
  in TestFlight with a sandbox account too.
- The final icon (today's is a placeholder), screenshots, the age rating, the privacy label and
  the listing text from `docs/app-store-listing.md`.
- The build sent to App Review: run the workflow with **Pro for testing unticked**.
- Testers outside your developer team (External Testing) need a short Beta App Review and a
  feedback email; internal testing with yourself doesn't.

## Notes

- The build number is this workflow's run number; the version is `MARKETING_VERSION` (1.0) in `project.yml`.
- TestFlight builds stop working 90 days after upload; a newer build replaces them.
- "Check only" on the Run workflow form compiles the store build without signing or uploading,
  and needs no secrets.
- Security: the repo is public, so the workflow runs only when someone with write access starts it,
  only from `main`, never for pull requests, and it uploads no logs or build files.
