# Tinystride for Android

The Android version of the iPhone app, for the Moto G34 and newer phones (Android 13 and up).
It looks and works like the iPhone app, and backups (`.json`) and medicine files (`.tinystride`)
open on both.

## What's where

- `core/`: the logic, a Kotlin twin of `Packages/HabitCore` with the same tests. No Android in it.
- `app/`: the app. `AppModel` holds the data and every change; `ui/` the screens, `phone/` what needs
  the phone (reminders, steps, Health Connect, photo reading, PDF, lock), `widget/` the widgets.
- `interop/`: a small Swift tool that proves both apps read each other's files.
- `ci/`: the scripts that run the emulator tests.

## Checking

    # the logic, on any computer with a JDK
    TINYSTRIDE_CORE_ONLY=1 gradle :core:test

    # sign-in and sync too, against a real Supabase on this computer (needs Docker)
    ../supabase/test/start.sh && SYNC_TEST_SERVER=http://127.0.0.1:54321 TINYSTRIDE_CORE_ONLY=1 gradle :core:test
    python3 interop/both.py <interop tool> <class path> 12 --server   # the iPhone's and this code on one account

    # the iPhone's code reads what the Android code wrote (run the line above first)
    cd interop && swift run interop check ../core/build/interop

    # after changing HabitCore or interop: make the iPhone-made files again
    cd interop && swift run interop make ../core/src/test/resources/golden

Every push to `android-app` or `android-sync` also builds the app on GitHub and tests it on emulators with the G34's
screen (Android 14, 15 and the newest), including an update over an older build and a restart.
Pictures of every screen land on the `android-screenshots` branch, with made-up data.

## Builds

The build number is `androidBuild` in `gradle.properties`; add one for each build that goes on a phone.
Every push also leaves the phone app, unsigned, on the `android-phone-build` branch. The release key is
kept outside this repo and outside GitHub, and the app is signed with it afterwards. An update only
installs if it's signed with the same key.

`sideload` has the "Pro for testing" switch and is for installing by hand. `store` is without it, for a
Play Store build one day.
