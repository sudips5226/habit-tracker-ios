# App Store listing (draft)

_Dec 31, 2026: the current listing and store steps are in the App Store package outside the repo; this older draft is kept for history._

Everything here is a draft for Sudip to review before anything goes into App Store Connect.
Character limits are Apple's. The name is still a placeholder.

## Name and subtitle

- **Name (30):** Tinystride _(Sudip picked it on Dec 28; if App Store Connect says it's taken, try "Tinystride: Habit Tracker")_
- **Subtitle (30):** Steps, water and daily habits

## Promotional text (170)

Track steps, exercise, water and medicines with as little tapping as possible. Apple Health fills
in the rest. No ads, no account, no subscription.

## Description (4,000)

A simple tracker for the basics of a healthy day, built to take seconds.

Apple Health fills in your steps and exercise on its own. Tap once for a glass of water or to tick
off a habit of your own. That's most days done.

TODAY AT A GLANCE
• One card per habit with a progress ring and your streak
• Steps and exercise from Apple Health, or log them by hand
• Water in glasses or millilitres, with a one-tap Home Screen widget
• Up to 3 habits of your own, as a tick or a count
• Rest days: set a habit for certain weekdays or a number of days a week, and a planned day off
  never breaks your streak

REMINDERS THAT KNOW WHEN TO STAY QUIET
• A 7 PM nudge only when you're behind on steps, with how many are left
• Water reminders that stop once you reach your goal
• Move break and bedtime reminders
• Every reminder has its own switch and time, and all start off

QUICK LOGGING
• Interactive water widget and Lock Screen widgets
• A Control Center button for water, which can also go on the Action button
• Siri: "Log water" and "How many steps today"

MEDICINES
• Add one from a photo of the strip or box: it reads the names on the pack on your iPhone, you pick the right one, and you set the dose and times
• A big card for each dose with a Taken button
• It turns orange when a dose time passes without a mark
• A stock count that warns you before you run out
• Hide a medicine's name, also in notifications and on the watch
• Tinystride only records what you mark. It gives no dose advice

YOUR MONTH, AND A SUMMARY FOR YOUR DOCTOR
• A monthly report of every habit, with rest days left out
• A PDF of your medicines, water and other logs for the dates you pick, made on your iPhone

A LITTLE ENCOURAGEMENT
• A one-line progress note on Today from your own logs, never a telling-off
• A short daily line, also as a widget that changes each day

PRO, ONE-TIME PURCHASE
• Sunday look-back with a chart for every habit
• Sleep from Apple Health
• Unlimited habits of your own
• Apple Watch app: a big water button, tick habits, mark doses Taken, and a watch-face complication
• Export everything as a CSV file

PERIOD TRACKER (OPTIONAL)
• Log your period, flow and symptoms in a tap
• See when your next period is likely, with a calendar of past and expected days
• A heads-up a few days before, if you want one
• Lock it with Face ID; it stays on your iPhone unless you sync it with Apple Health

YOUR DATA, YOURS TO KEEP
• Back up everything to a file in Files or iCloud Drive, and restore it on a new iPhone
• Restore also reads the CSV export back in

PRIVATE BY DESIGN
Everything stays on your iPhone and Apple Watch. No account, no ads, no analytics, and health data
is never stored in iCloud.

Tinystride works with Apple Health. It reads steps, exercise minutes, workouts and sleep only with your
permission, and syncs period days only if you turn that on.

Period predictions are estimates. They aren't medical advice and can't be used as birth control.
Tinystride doesn't give medical advice. Check with your doctor or pharmacist about your medicines.

## Keywords (100)

habit,tracker,steps,water,hydration,period,cycle,streak,routine,reminder,daily,goals,sleep,widget

## Category

- Primary: Health & Fitness
- Secondary: Productivity

## In-app purchase

- **Type:** Non-consumable
- **Product ID:** app.tinystride.pro (must match the app; change both together if the bundle ID changes)
- **Reference name:** Pro
- **Display name (35):** Tinystride Pro
- **Description (55):** Month report, doctor PDF, Watch app and more
- **Price:** ₹499 (the closest price point Apple offers in India, with matching prices elsewhere)
- **Family Sharing:** on

## App Privacy (nutrition label)

- Data collection: **Data Not Collected** for a first version without the buddy feature. Medicines,
  the doctor PDF and the monthly report all stay on the device too. This still holds with the period tracker: cycle data stays
  on the device (and in Apple Health only if the user turns sync on), and nothing is sent to us or to
  anyone else. Apple counts data as "collected" only when it leaves the device for the developer or a
  third party.
- Privacy policy URL: where docs/privacy-policy.md ends up being hosted
- If the buddy feature ships later (CloudKit sharing between two people), revisit this: the shared
  card (a display name and which habits were done) goes through Apple's iCloud to the other person.
  Tinystride itself can't read it, but check Apple's wording at the time, and add a policy section.

## Age rating

Suggested answers (check the wording when filling it in):
- **Medical or Treatment Information:** None. The app records what the user logs and gives no
  diagnoses, treatment or dose guidance.
- **Health or Wellness Topics:** Yes (period tracker, medicine reminders). Apple's questionnaire
  rates this 9+.
- Everything else: None.

## Notes for App Review

> Tinystride reads steps, exercise minutes, workouts and sleep from HealthKit to fill in daily habits.
> The optional period tracker (Settings > Cycle) can also read and write menstrual flow, but only
> after the user turns on "Sync with Apple Health" in cycle settings. The medicine screen only records
> doses the user marks and reminds at the times they set; it gives no dosage advice. "Add from a photo"
> reads the pack's text on the device (Vision) to suggest names; the user picks the name and sets the dose and times. All data stays on the device. Health access can be skipped; the habits then work
> by hand. The Pro unlock is a single non-consumable purchase (Settings > Unlock Pro). No account
> or login is needed.

## Screenshots

Made by the Screenshots workflow (Actions tab) with sample data:

- iPhone 6.9-inch: today, look-back, habit history, reminders, settings, cycle (in `docs/screenshots/`)
- Apple Watch (422 x 514): water button and today's habits (the watch clock shows the run time, not 9:41)

## Accessibility (App Store accessibility labels)

To fill in only after checking on a real iPhone: VoiceOver, Larger Text, Dark Interface,
Differentiate Without Color, Sufficient Contrast, Reduced Motion.
