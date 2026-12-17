import Foundation

/// Days are local calendar days, cut at midnight in the phone's time zone,
/// stored as "yyyy-MM-dd" strings. A trip abroad moves the day with you.
public enum DayKey {
    public static func key(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The start of the day a key names, in `calendar`'s time zone.
    public static func date(for key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var c = DateComponents()
        c.year = parts[0]
        c.month = parts[1]
        c.day = parts[2]
        c.hour = 0
        return calendar.date(from: c)
    }

    /// The key `days` days before (negative) or after (positive) `key`.
    public static func adding(_ days: Int, to key: String, calendar: Calendar = .current) -> String {
        guard let d = date(for: key, calendar: calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: d) else { return key }
        return Self.key(for: moved, calendar: calendar)
    }

    /// Keys for the `count` days ending with `endKey`, oldest first.
    public static func range(endingAt endKey: String, count: Int, calendar: Calendar = .current) -> [String] {
        guard count > 0 else { return [] }
        return (0..<count).reversed().map { adding(-$0, to: endKey, calendar: calendar) }
    }
}
