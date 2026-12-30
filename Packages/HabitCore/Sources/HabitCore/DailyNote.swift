import Foundation

// MARK: - The daily line

public extension DailyLines {
    /// The line for `day`: the first line on `start` (the first day the person
    /// saw one), the next line each day after, starting over after the last.
    /// Nil when the list is empty or the day is before `start`.
    static func line(for day: String, start: String, in list: [String] = lines,
                     calendar: Calendar = .current) -> String? {
        guard !list.isEmpty,
              let a = DayKey.date(for: start, calendar: calendar),
              let b = DayKey.date(for: day, calendar: calendar) else { return nil }
        let gap = calendar.dateComponents([.day], from: a, to: b).day ?? 0
        guard gap >= 0 else { return list.first }
        return list[gap % list.count]
    }
}

// MARK: - The daily progress note

/// One short, true line about the person's own habits, worked out from what was
/// logged up to yesterday, so it stays the same all day. It only ever mentions
/// what went well. It never counts a planned rest day as a miss, never mentions
/// a miss, and is nil when there's nothing to say.
public enum ProgressNote {
    struct Candidate {
        let key: String
        let text: String
    }

    public static func note(for data: AppData, today: String, calendar: Calendar = .current) -> String? {
        let picks = candidates(data, today: today, calendar: calendar)
        guard !picks.isEmpty else { return nil }
        let dayNumber = Self.dayNumber(today, calendar: calendar)
        var pick = picks[dayNumber % picks.count]
        // Don't repeat yesterday's line when there's anything else to say.
        if picks.count > 1 {
            let yesterday = DayKey.adding(-1, to: today, calendar: calendar)
            let before = candidates(data, today: yesterday, calendar: calendar)
            if !before.isEmpty, before[(dayNumber - 1 + before.count * 1000) % before.count].text == pick.text {
                pick = picks[(dayNumber + 1) % picks.count]
            }
        }
        return pick.text
    }

    static func dayNumber(_ day: String, calendar: Calendar) -> Int {
        guard let date = DayKey.date(for: day, calendar: calendar) else { return 0 }
        return Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    static func candidates(_ data: AppData, today: String, calendar: Calendar) -> [Candidate] {
        let index = DayIndex(data)
        let week = data.settings.weekStartsOn
        let yesterday = DayKey.adding(-1, to: today, calendar: calendar)
        let habits = data.activeHabits
        var out: [Candidate] = []

        for habit in habits {
            // The streak up to yesterday; today not being done yet never counts.
            // The text says "up to yesterday", because the habit card's streak counts today once it's done.
            let streak = index.streak(of: habit, today: yesterday, weekStartsOn: week, calendar: calendar)
            let name = habit.name
            if streak >= 3 {
                let best = bestRun(habit, index: index, before: yesterday, calendar: calendar)
                if habit.schedule.isDaily, streak > best, best >= 2 {
                    out.append(Candidate(key: "best-\(habit.id)",
                                         text: "\(streak) days of \(name.lowercasedForSentence) in a row up to yesterday, your best yet."))
                } else if habit.schedule.isDaily {
                    out.append(Candidate(key: "streak-\(habit.id)",
                                         text: "\(name): \(streak) days in a row up to yesterday."))
                } else {
                    out.append(Candidate(key: "streak-\(habit.id)",
                                         text: "\(name): \(streak) planned days in a row up to yesterday."))
                }
            }
            // Most of the last 7 days (rest days left out of the count).
            let days = DayKey.range(endingAt: yesterday, count: 7, calendar: calendar)
            let planned = days.filter {
                !index.scheduleDay(of: habit, on: $0, today: today, weekStartsOn: week, calendar: calendar).isRest
                    || index.status(of: habit, on: $0).done
            }
            let done = days.filter { index.status(of: habit, on: $0).done }.count
            if planned.count >= 4, done >= 4, done < planned.count, streak < 3 {
                out.append(Candidate(key: "week-\(habit.id)",
                                     text: "\(name) on \(done) of your last \(planned.count) planned days."))
            }
        }

        // Yesterday, every planned habit done.
        let plannedYesterday = habits.filter {
            !index.scheduleDay(of: $0, on: yesterday, today: today, weekStartsOn: week, calendar: calendar).isRest
        }
        if plannedYesterday.count >= 2, plannedYesterday.allSatisfy({ index.status(of: $0, on: yesterday).done }) {
            out.append(Candidate(key: "all-yesterday",
                                 text: "Yesterday you did all \(plannedYesterday.count) of your planned habits."))
        }

        // Ticks so far this month, from the 8th on, so it's a real number.
        let monthStart = String(yesterday.prefix(8)) + "01"
        if yesterday >= String(yesterday.prefix(8)) + "07" {
            let monthDays = DayKey.range(endingAt: yesterday, count: 31, calendar: calendar).filter { $0 >= monthStart }
            let total = monthDays.reduce(0) { sum, day in sum + habits.filter { index.status(of: $0, on: day).done }.count }
            if total >= 10 {
                out.append(Candidate(key: "month", text: "\(total) habits done so far this month."))
            }
        }
        return out
    }

    /// The longest run of done days that ended before `before`, for everyday habits.
    static func bestRun(_ habit: Habit, index: DayIndex, before: String, calendar: Calendar,
                        lookBack: Int = 400) -> Int {
        var best = 0
        var run = 0
        var counting = false
        // Skip the current run that ends on `before`, then measure earlier runs.
        for day in DayKey.range(endingAt: before, count: lookBack, calendar: calendar).reversed() {
            let done = index.status(of: habit, on: day).done
            if !counting {
                if !done { counting = true }
                continue
            }
            if done { run += 1; best = max(best, run) } else { run = 0 }
        }
        return best
    }
}

extension String {
    /// "Water" → "water" inside a sentence; names with capitals inside stay as they are.
    var lowercasedForSentence: String {
        let rest = dropFirst()
        return rest.contains(where: \.isUppercase) ? self : prefix(1).lowercased() + rest
    }
}
