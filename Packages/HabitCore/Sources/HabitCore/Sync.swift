import Foundation

// MARK: - Keeping one person's phones in step
//
// Each phone keeps a record of everything it syncs (`SyncRecord`) and writes it to files
// of its own in the person's Google Drive. No phone ever writes another phone's file, so two
// phones can never overwrite each other. A phone reads the other files and joins them into
// its own record. Joining gives the same result in any order and any number of times.
//
// The app itself knows nothing of this: `SyncView` compares the saved data with the record to
// find what changed here, so every existing screen, widget and watch action is covered.
//
// android/core has the same code in Kotlin. The key names and joining rules must stay the same
// in both; the shared cases in SyncScenario prove it.

/// Any JSON value.
public enum SyncValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case list([SyncValue])
    case object([String: SyncValue])

    public var text: String? { if case .string(let s) = self { return s } else { return nil } }
    public var double: Double? { if case .number(let n) = self { return n } else { return nil } }
    public var int: Int? { double.flatMap { $0.rounded() == $0 && abs($0) < 1e15 ? Int($0) : nil } }
    public var flag: Bool? { if case .bool(let b) = self { return b } else { return nil } }
    public var items: [SyncValue]? { if case .list(let l) = self { return l } else { return nil } }
    public subscript(_ key: String) -> SyncValue? { if case .object(let o) = self { return o[key] } else { return nil } }

    /// Text that is the same on both phones, used only to pick one of two values with the same stamp.
    var plain: String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return int.map(String.init) ?? "\(n)"
        case .string(let s): return "\"\(s)\""
        case .list(let l): return "[" + l.map(\.plain).joined(separator: ",") + "]"
        case .object(let o): return "{" + o.keys.sorted().map { "\($0):\(o[$0]!.plain)" }.joined(separator: ",") + "}"
        }
    }
}

extension SyncValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let l = try? c.decode([SyncValue].self) { self = .list(l) }
        else { self = .object(try c.decode([String: SyncValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): if let i = int { try c.encode(i) } else { try c.encode(n) }
        case .string(let s): try c.encode(s)
        case .list(let l): try c.encode(l)
        case .object(let o): try c.encode(o)
        }
    }
}

// MARK: - Clock

/// Stamps that sort in the order things happened, even when the phones' clocks differ: a stamp
/// is always later than every stamp this phone has seen.
public struct SyncClock: Codable, Hashable, Sendable {
    public var ms: Int64 = 0
    public var count: Int = 0

    public init() {}

    public mutating func next(_ now: Date, device: String) -> String {
        let t = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        if t > ms { ms = t; count = 0 } else { count += 1 }
        return Self.stamp(ms, count, device)
    }

    public mutating func see(_ stamp: String) {
        let parts = stamp.split(separator: "-")
        guard parts.count == 3, let t = Int64(parts[0]), let n = Int(parts[1]) else { return }
        if t > ms { ms = t; count = n } else if t == ms { count = max(count, n) }
    }

    public static func stamp(_ ms: Int64, _ count: Int, _ device: String) -> String {
        func pad(_ s: String, _ n: Int) -> String { String(repeating: "0", count: max(0, n - s.count)) + s }
        return "\(pad(String(ms), 15))-\(pad(String(count), 6))-\(device)"
    }

    /// The stamp for a value nobody chose (a fresh install's goal): any chosen value beats it.
    static func unchosen(_ device: String) -> String { stamp(0, 0, device) }
    static func isUnchosen(_ stamp: String) -> Bool { stamp.hasPrefix("000000000000000-") }
}

// MARK: - The record

/// Something that is there or isn't: a log entry, a habit, a note. `n` counts up by one each time
/// it's added or removed, so odd is there and even is removed, and the higher count wins. That
/// needs no clock: what a phone removes stays removed, also if the other phone's clock is wrong.
public struct SyncItem: Codable, Hashable, Sendable {
    public var n: Int
    public var v: SyncValue?

    public init(n: Int = 1, v: SyncValue? = nil) {
        self.n = n
        self.v = v
    }
    public var isThere: Bool { n % 2 == 1 }
}

/// One setting or answer, where the newest choice wins: a goal, a habit's name, a dose's mark.
public struct SyncField: Codable, Hashable, Sendable {
    public var t: String
    public var v: SyncValue

    public init(t: String, v: SyncValue) {
        self.t = t
        self.v = v
    }
}

/// Keys, all lower case letters then parts divided by "/":
///   h/HABIT                     a habit of the person's own (built-in ones are always there)
///   h/HABIT/field               its settings
///   s/field                     the glass size and water unit
///   l/DAY/ID                    one log entry
///   n/DAY/HABIT/ID              one note
///   p/m/ID, p/m/ID/field        a medicine and its settings
///   p/x/DAY/MEDICINE/MINUTES    a dose's mark
///   p/c/field                   cycle settings
///   p/y/DAY/field               one cycle day's flow, symptoms, test and temperature
///   p/z/DAY/ID                  a cycle day's note
/// HABIT is steps, exercise, water or sleep, or the id of the person's own habit.
/// "p/" is what syncs only with the medicines and Cycle switch on.
public struct SyncRecord: Codable, Hashable, Sendable {
    public var items: [String: SyncItem] = [:]
    public var fields: [String: SyncField] = [:]

    public init() {}

    public var isEmpty: Bool { items.isEmpty && fields.isEmpty }

    /// Joins another phone's record into this one. True when it brought something new.
    @discardableResult
    public mutating func join(_ other: SyncRecord) -> Bool {
        var changed = false
        for (k, theirs) in other.items {
            guard let mine = items[k] else { items[k] = theirs; changed = true; continue }
            if theirs.n > mine.n || (theirs.n == mine.n && (theirs.v?.plain ?? "") > (mine.v?.plain ?? "")) {
                items[k] = theirs
                changed = true
            }
        }
        for (k, theirs) in other.fields {
            guard let mine = fields[k] else { fields[k] = theirs; changed = true; continue }
            if theirs.t > mine.t || (theirs.t == mine.t && theirs.v.plain > mine.v.plain) {
                fields[k] = theirs
                changed = true
            }
        }
        return changed
    }

    mutating func add(_ key: String, _ value: SyncValue? = nil) {
        guard let old = items[key] else { items[key] = SyncItem(n: 1, v: value); return }
        if !old.isThere { items[key] = SyncItem(n: old.n + 1, v: value) }
    }

    mutating func remove(_ key: String) {
        if let old = items[key], old.isThere { items[key] = SyncItem(n: old.n + 1) }
    }

    func has(_ key: String) -> Bool { items[key]?.isThere ?? false }
}

// MARK: - Files

/// The record is split into small files, one per month of history, so a tick sends a small file.
public struct SyncFile: Codable, Sendable {
    public static let format = "app.tinystride.sync"
    /// Raised only for a change that older versions of the app would get wrong.
    public static let currentVersion = 1

    public var format = SyncFile.format
    public var version = SyncFile.currentVersion
    public var device: String
    public var part: String
    public var record: SyncRecord

    public enum Problem: Error, Equatable {
        case notASyncFile
        /// Written by a newer version of the app.
        case newerVersion
    }

    public static func read(_ raw: Data) throws -> SyncFile {
        struct Head: Codable { var format: String; var version: Int }
        let d = JSONDecoder()
        guard let head = try? d.decode(Head.self, from: raw), head.format == format else { throw Problem.notASyncFile }
        guard head.version <= currentVersion else { throw Problem.newerVersion }
        guard let file = try? d.decode(SyncFile.self, from: raw) else { throw Problem.notASyncFile }
        return file
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    // MARK: Names

    /// "main", "2026-12", and for medicines and Cycle "p-main", "p-2026-12".
    public static func part(of key: String) -> String {
        let pieces = key.split(separator: "/", omittingEmptySubsequences: false)
        let month = pieces.first(where: isDay).map { String($0.prefix(7)) } ?? "main"
        return pieces.first == "p" ? "p-\(month)" : month
    }

    private static func isDay(_ s: Substring) -> Bool {
        let u = Array(s.utf8)
        return u.count == 10 && u[4] == 45 && u[7] == 45
            && u.enumerated().allSatisfy { $0.offset == 4 || $0.offset == 7 || (48...57).contains($0.element) }
    }

    public static func isPrivate(part: String) -> Bool { part.hasPrefix("p-") }

    /// "tinystride_p-2026-12_3f9a….json"
    public static func name(part: String, device: String) -> String { "tinystride_\(part)_\(device).json" }

    /// The part and device in a file name, or nil for a file that isn't one of these.
    public static func parse(name: String) -> (part: String, device: String)? {
        guard name.hasSuffix(".json") else { return nil }
        let p = name.dropLast(5).split(separator: "_", omittingEmptySubsequences: false)
        guard p.count == 3, p[0] == "tinystride", !p[1].isEmpty, !p[2].isEmpty else { return nil }
        return (String(p[1]), String(p[2]))
    }

    /// The record cut into its files, by part.
    static func split(_ record: SyncRecord, includePrivate: Bool) -> [String: SyncRecord] {
        var out: [String: SyncRecord] = ["main": SyncRecord()]
        for (k, i) in record.items { out[part(of: k), default: SyncRecord()].items[k] = i }
        for (k, f) in record.fields { out[part(of: k), default: SyncRecord()].fields[k] = f }
        return includePrivate ? out : out.filter { !isPrivate(part: $0.key) }
    }
}

/// A short fingerprint of a text, the same on both phones (FNV-1a, 64 bit).
func syncHash(_ bytes: some Sequence<UInt8>) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in bytes { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    let s = String(h, radix: 16)
    return String(repeating: "0", count: 16 - s.count) + s
}
