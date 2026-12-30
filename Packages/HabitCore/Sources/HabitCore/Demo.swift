import Foundation

/// Sample data for App Store screenshots (the app's `-screenshots` launch argument).
/// Never written to the real data file.
public enum Demo {
    public static func data(today: String, calendar: Calendar = .current) -> AppData {
        var data = Defaults.newData()
        data.settings.onboarded = true
        data.settings.proUnlocked = true
        let started = DayKey.date(for: DayKey.adding(-60, to: today, calendar: calendar), calendar: calendar) ?? Date()
        let read = data.addCustomHabit(name: "Read 20 pages", icon: "book.fill", color: .orange,
                                       input: .tick, goal: 1, unit: "")
        let stretch = data.addCustomHabit(name: "Stretch", icon: "figure.cooldown", color: .mint,
                                          input: .tick, goal: 1, unit: "")
        for i in data.habits.indices {
            data.habits[i].source = .manual
            data.habits[i].enabled = true
            data.habits[i].created = started
            // Exercise shows a weekly target, so rest days keep its streak.
            if data.habits[i].kind == .exercise { data.habits[i].schedule = .perWeek(4) }
        }
        for i in data.reminders.indices where [.stepsBehind, .water, .weeklyReview].contains(data.reminders[i].kind) {
            data.reminders[i].isOn = true
        }

        let steps = data.habit(.steps)!.id
        let exercise = data.habit(.exercise)!.id
        let sleep = data.habit(.sleep)!.id

        // Two weeks that look like a real person's: mostly on track, a few misses.
        let stepsByDay: [Double] = [9120, 7310, 10450, 8260, 6120, 11890, 8840, 9530, 5480, 8010, 12230, 8770, 9310, 7020]
        let waterGlasses = [8, 7, 9, 8, 6, 8, 8, 9, 5, 8, 8, 7, 8, 8]
        let sleepHours = [7.2, 6.8, 7.5, 7.1, 6.1, 8.0, 7.4, 7.0, 6.4, 7.3, 7.8, 7.1, 6.9, 7.6]
        let misses: Set<Int> = [4, 8]
        for back in 1...14 {
            let day = DayKey.adding(-back, to: today, calendar: calendar)
            let n = back - 1
            data.setTotal(steps, day: day, value: stepsByDay[n])
            if !misses.contains(n) { data.toggleTick(exercise, day: day) }
            if let stretch, n % 5 != 3 { data.toggleTick(stretch.id, day: day) }
            for _ in 0..<waterGlasses[n] { _ = data.logGlassOfWater(day: day, source: .app) }
            data.setTotal(sleep, day: day, value: sleepHours[n])
            if let read, n % 3 != 2 { data.toggleTick(read.id, day: day) }
        }

        // Today, early evening.
        data.setTotal(steps, day: today, value: 6240)
        data.toggleTick(exercise, day: today)
        for _ in 0..<5 { _ = data.logGlassOfWater(day: today, source: .app) }
        data.setTotal(sleep, day: today, value: 7.4)
        if let read { data.setNote(read.id, day: today, note: "Two chapters left in this book") }
        // One medicine, so Today shows a dose card.
        data.medicines.medicines.append(Medicine(name: "Vitamin D3 1000 IU", times: [TimeOfDay(21)],
                                                 startDay: DayKey.adding(-30, to: today, calendar: calendar),
                                                 stock: 24))
        // Most past evening doses marked taken, two left unmarked, so Insights has something to show.
        if let med = data.medicines.medicines.last {
            for back in 1...14 where back != 4 && back != 9 {
                let day = DayKey.adding(-back, to: today, calendar: calendar)
                if let date = DayKey.date(for: day, calendar: calendar),
                   let at = calendar.date(bySettingHour: 21, minute: 5, second: 0, of: date) {
                    data.medicines.doses.append(DoseLog(medicineID: med.id, day: day, slot: TimeOfDay(21), mark: .taken,
                                                        at: at, source: .app, stockUsed: 0))
                }
            }
        }
        // A few past periods so the Cycle screen has a history and a prediction.
        data.cycle.enabled = true
        for (start, length) in [(-74, 5), (-46, 4), (-18, 5)] {
            for d in 0..<length {
                let day = DayKey.adding(start + d, to: today, calendar: calendar)
                let flow: Flow = d < 2 ? .medium : (d == length - 1 ? .light : .medium)
                data.cycle.set(CycleDay(day: day, flow: d == 1 && start == -18 ? .heavy : flow,
                                        symptoms: d == 0 ? [.cramps] : []))
            }
        }
        return data
    }
}
