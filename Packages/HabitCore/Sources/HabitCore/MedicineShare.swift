import Foundation

/// A file of medicines to send to someone, for example on WhatsApp, so they can set the
/// same medicines up on their phone (Dec 30, 2026). It holds the list with doses, times
/// and course, and no history, stock or notes. It has Tinystride's own file type
/// (.tinystride). Opening one is treated as untrusted input: it's checked and limited,
/// and nothing is saved until the person checks each medicine.
public enum MedicineShare {
    public static let format = "tinystride.medicines"
    public static let version = 1
    public static let fileExtension = "tinystride"
    public static let typeIdentifier = "app.tinystride.medicines"
    public static let maxBytes = 256 * 1024
    public static let maxMedicines = 50

    public struct Entry: Codable, Hashable, Sendable {
        public var name: String
        public var times: [TimeOfDay]
        public var weekdays: [Int]
        public var perDose: Double
        public var unit: String
        /// The first day as "yyyy-MM-dd", kept so a course ends on the same day on both phones.
        public var startDay: String
        public var courseDays: Int?
        public var followUpMinutes: Int
        public var expiry: String
    }

    struct File: Codable {
        var format: String
        var version: Int
        var created: Date
        var medicines: [Entry]
    }

    public enum Problem: Error, Equatable, Sendable {
        case damaged, newerVersion, empty, tooBig

        public var message: String {
            switch self {
            case .damaged: return "This file couldn't be read. It may be damaged, or it isn't a Tinystride medicine file. Ask for it to be sent again."
            case .newerVersion: return "This file was made by a newer version of Tinystride. Update the app from TestFlight or the App Store, then open it again."
            case .empty: return "This file has no medicines in it."
            case .tooBig: return "This file is too big to be a Tinystride medicine file."
            }
        }
    }

    // MARK: Writing

    public static func data(for medicines: [Medicine], now: Date = Date()) throws -> Data {
        let entries = medicines.prefix(maxMedicines).map { m in
            Entry(name: m.name, times: m.times, weekdays: m.weekdays.sorted(), perDose: m.perDose, unit: m.unit,
                  startDay: m.startDay, courseDays: m.courseDays, followUpMinutes: m.followUpMinutes, expiry: m.expiry)
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return try enc.encode(File(format: format, version: version, created: now, medicines: Array(entries)))
    }

    /// "Medicines from Priya.tinystride", or without the name.
    public static func fileName(from sender: String) -> String {
        let clean = sender.filter { $0.isLetter || $0.isNumber || $0 == " " }.prefix(30)
            .trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "Medicines.\(fileExtension)" : "Medicines from \(clean).\(fileExtension)"
    }

    // MARK: Reading

    /// Reads a file into medicines that aren't saved yet. Every value is checked and kept
    /// within limits; anything odd is dropped or the file is refused.
    public static func read(_ data: Data, today: String, calendar: Calendar = .current) throws -> [Medicine] {
        guard data.count <= maxBytes else { throw Problem.tooBig }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        struct Header: Decodable { var format: String; var version: Int }
        guard let header = try? dec.decode(Header.self, from: data), header.format == format else { throw Problem.damaged }
        guard header.version <= version else { throw Problem.newerVersion }
        guard let file = try? dec.decode(File.self, from: data) else { throw Problem.damaged }
        var out: [Medicine] = []
        for e in file.medicines.prefix(maxMedicines) {
            let name = String(e.name.filter { !$0.isNewline && $0.unicodeScalars.allSatisfy { !$0.properties.isDefaultIgnorableCodePoint } }
                .trimmingCharacters(in: .whitespaces).prefix(80))
            guard !name.isEmpty else { continue }
            let times = Array(Set(e.times.filter { (0...23).contains($0.hour) && (0...59).contains($0.minute) })).sorted().prefix(12)
            let weekdays = Set(e.weekdays.filter { (1...7).contains($0) })
            let unit = String(e.unit.filter { !$0.isNewline }.trimmingCharacters(in: .whitespaces).prefix(20))
            var m = Medicine(name: name, times: Array(times), weekdays: weekdays.isEmpty ? Set(1...7) : weekdays,
                             startDay: today,
                             perDose: e.perDose.isFinite && e.perDose > 0 && e.perDose <= 100 ? e.perDose : 1,
                             unit: unit.isEmpty ? "tablets" : unit,
                             followUpMinutes: Medicine.followUpChoices.contains(e.followUpMinutes) ? e.followUpMinutes : Medicine.defaultFollowUp)
            if let days = e.courseDays, (1...365).contains(days), DayKey.date(for: e.startDay, calendar: calendar) != nil,
               e.startDay.count == 10 {
                // A course keeps its own dates, so it ends on the same day on both phones.
                // One that has already ended starts from today instead.
                m.courseDays = days
                m.startDay = e.startDay
                if m.isFinished(today: today, calendar: calendar) { m.startDay = today }
            }
            let expiry = e.expiry.filter { $0.isNumber || $0 == "/" }
            m.expiry = expiry.count <= 7 ? expiry : ""
            out.append(m)
        }
        guard !out.isEmpty else { throw Problem.empty }
        return out
    }

    /// The person's own medicine with the same name, if any, so the review can say so.
    public static func existing(_ m: Medicine, in data: MedicineData) -> Medicine? {
        let key = { (s: String) in s.lowercased().filter { !$0.isWhitespace } }
        return data.active.first { key($0.name) == key(m.name) }
    }
}
