# Release checklist

Phase 7 of the build plan. The ✅ items are done in the repo. Everything under "Needs Sudip's yes"
touches Apple's systems, money or something public, so nothing there happens until he says so.

## Done in the repo

- ✅ App icon (placeholder, `scripts/make_icon.py`), also used for the watch app
- ✅ Privacy manifests for the app, widgets, watch app and complication (no tracking, no data collected)
- ✅ Onboarding (Welcome screen), empty states, VoiceOver labels on every card button
- ✅ Privacy policy draft: `docs/privacy-policy.md`
- ✅ App Store text draft: `docs/app-store-listing.md`
- ✅ Screenshots with sample data: the Screenshots workflow (Actions tab) and `docs/screenshots/`

## Decisions needed first

1. **The app's name.** It's needed for the listing, and the bundle ID should match before the first
   upload, because a bundle ID can't change once an app exists in App Store Connect. Today:
   `app.habittracker` (app), `.widgets`, `.watchkitapp`, `.watchkitapp.widgets`, App Group
   `group.app.habittracker`, product `app.habittracker.pro`. The display name lives in
   `APP_DISPLAY_NAME` in `project.yml`.
2. **Support email** for the privacy policy and the listing.
3. **Where the privacy policy is hosted.** The repo is public, so the file's GitHub page works as a
   URL; GitHub Pages (repo Settings > Pages, from `docs/`) gives a cleaner one.

## TestFlight (Dec 28: Sudip asked to prepare it)

The repo is ready: `.github/workflows/testflight.yml` makes a signed build and uploads it, and
`docs/TestFlight.md` lists his steps in order with the exact values. Items 2, 5 and 6 below are
covered there.

## Needs Sudip's yes (in this order)

1. In App Store Connect: accept the Paid Apps agreement and fill in tax and banking (needed for the
   ₹499 unlock).
2. Register the bundle IDs and the App Group in the developer account, with HealthKit on for the
   app and the watch app.
3. Create the app record in App Store Connect.
4. Create the in-app purchase from `docs/app-store-listing.md`, with Family Sharing on.
5. Signing on GitHub: an App Store Connect API key (.p8), added by Sudip as GitHub repository
   secrets. The key never goes in the repo or in chat.
6. A TestFlight workflow: a store build (no `SIDELOAD` flag, so no Pro test switch), signed and
   uploaded. Set `MARKETING_VERSION` to 1.0 for it.
7. TestFlight to Sudip, then a few friends; check the watch app, Health access, reminders and the
   real purchase in the sandbox.
8. Fill in the listing, screenshots, privacy label and age rating, then submit for review.
