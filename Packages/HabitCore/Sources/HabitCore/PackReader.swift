import Foundation

/// Turns the text that the phone read from a photo of a medicine strip or box
/// into suggestions for a new medicine: a name, the strength printed on it,
/// what it's counted in, and the pack size. Everything is a suggestion that the
/// person checks before saving. The dose and the times are never read from the
/// pack: the person always sets those.
public enum PackReader {
    public struct Line: Hashable, Sendable {
        public var text: String
        /// The line's height in the photo, from 0 to 1. Bigger print is more likely the name.
        public var height: Double
        public init(_ text: String, height: Double = 0.05) {
            self.text = text
            self.height = height
        }
    }

    public struct Reading: Hashable, Sendable {
        /// The best guess at the name, or nil when nothing looked like one.
        public var name: String?
        /// Other lines that could be the name, best first (the chosen name not included).
        public var otherNames: [String]
        /// "650 mg", "250 mg/5 ml", "500 mg + 125 mg"; nil unless it's printed clearly.
        public var strength: String?
        /// "tablets", "capsules", "ml", "drops", "sachets"; nil when unclear.
        public var unit: String?
        /// The number on the pack, such as 15 for "15 tablets"; nil when unclear.
        public var packCount: Int?
        /// The expiry date as "MM/YYYY", only when it's printed after an expiry word
        /// (Exp, Expiry, Use before…), never the manufacturing date.
        public var expiry: String?
        /// How many lines of text were read at all.
        public var linesRead: Int
        public var isEmpty: Bool { name == nil && strength == nil && unit == nil && packCount == nil && expiry == nil }
    }

    public static func read(_ lines: [Line], year: Int = Calendar(identifier: .gregorian).component(.year, from: Date())) -> Reading {
        let clean = lines
            .map { Line($0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                         .replacingOccurrences(of: "  ", with: " "), height: $0.height) }
            .filter { !$0.text.isEmpty }

        // Strength: from a "contains" line first, else from any line, skipping prices.
        let containsLines = clean.filter { $0.text.lowercased().contains("contain") }
        // The ingredients often wrap onto the next line or two.
        var strengthLines: [String] = []
        for (i, line) in clean.enumerated() where line.text.lowercased().contains("contain") {
            strengthLines.append(line.text)
            for next in clean.dropFirst(i + 1).prefix(2) where !isPriceOrBatch(next.text) && !next.text.lowercased().contains("contain") {
                // Only a line that names an ingredient ("Vitamin D3 250 IU"), not a bare pack size ("60 ml").
                let words = removingStrengths(next.text).lowercased().split(separator: " ")
                    .map { String($0).trimmingCharacters(in: .punctuationCharacters) }
                    .filter { $0.count >= 3 && !formWords.contains($0) && $0.rangeOfCharacter(from: .letters) != nil }
                if !continuesIngredients(next.text) && (strengthMatches(in: next.text).isEmpty || words.isEmpty) { break }
                strengthLines.append(next.text)
            }
        }
        var strengths = strengthLines.flatMap { strengthMatches(in: $0) }
        if strengths.isEmpty {
            for line in clean.sorted(by: { $0.height > $1.height }) where !isPriceOrBatch(line.text) {
                strengths += strengthMatches(in: line.text)
            }
        }
        var unique: [String] = []
        for s in strengths where !unique.contains(s) { unique.append(s) }
        let strength: String? = unique.isEmpty ? nil : unique.prefix(3).joined(separator: " + ")

        // Name candidates: big lines made mostly of letters, not instructions or company text.
        // Lines that also carry a strength ("Paracetamol 650 mg") rank after plain big ones.
        var candidates = clean
            .filter { isNameLike($0.text) }
            .sorted { a, b in
                let sa = !strengthMatches(in: a.text).isEmpty, sb = !strengthMatches(in: b.text).isEmpty
                return sa != sb ? !sa : a.height > b.height
            }
            .map { tidyName(removingStrengths($0.text)) }
            .filter { $0.count >= 3 }
        if let generic = containsLines.lazy.compactMap({ genericName(in: $0.text) }).first {
            candidates.append(generic)
        }
        var names: [String] = []
        for c in candidates where !names.contains(where: { $0.lowercased() == c.lowercased() }) { names.append(c) }

        let all = clean.map(\.text).joined(separator: "\n").lowercased()
        return Reading(name: names.first, otherNames: Array(names.dropFirst().prefix(4)),
                       strength: strength, unit: unit(in: all), packCount: packCount(in: all),
                       expiry: expiry(in: clean.map(\.text)).flatMap { e in
                           // A misread year far in the past isn't a believable expiry date.
                           (Int(e.suffix(4)) ?? 0) >= year - 1 ? e : nil
                       }, linesRead: clean.count)
    }

    // MARK: Expiry

    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    static let expiryWord = try! NSRegularExpression(
        pattern: #"\b(exp(?:iry)?(?:\.|\s)?(?:date|dt)?\.?|e\.?d\.?|use\s+before|best\s+before|use\s+by)\s*[:.\-]?\s*"#,
        options: [.caseInsensitive])
    static let datePattern = try! NSRegularExpression(
        pattern: #"^((\d{1,2})[\s./\-](\d{1,2})[\s./\-](\d{2,4})|(\d{1,2})\s?[./\-]\s?(\d{4}|\d{2})|([a-z]{3})[a-z]*[\s./\-]*(\d{4}|\d{2}))(?!\d)"#,
        options: [.caseInsensitive])

    /// The date that follows an expiry word, as "MM/YYYY". A line can carry both
    /// "Mfg." and "Exp." dates, so only the text right after the expiry word counts.
    static func expiry(in lines: [String]) -> String? {
        var found: Set<String> = []
        for (i, line) in lines.enumerated() {
            let ns = line as NSString
            for m in expiryWord.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                var rest = ns.substring(from: m.range.location + m.range.length)
                // The date can sit on the next line, under the label.
                if rest.trimmingCharacters(in: .whitespaces).isEmpty, i + 1 < lines.count { rest = lines[i + 1] }
                if let d = date(at: rest.trimmingCharacters(in: .whitespaces)) { found.insert(d) }
            }
        }
        return found.count == 1 ? found.first : nil
    }

    static func date(at text: String) -> String? {
        let ns = text as NSString
        guard let m = datePattern.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
        var month: Int?, year: Int?
        if let mm = g(3), let yy = g(4) { month = Int(mm); year = Int(yy) }           // 12/04/2029 → day, month, year
        else if let mm = g(5), let yy = g(6) { month = Int(mm); year = Int(yy) }       // 04/2029, 04.29
        else if let mon = g(7), let yy = g(8), let idx = months.firstIndex(of: mon.lowercased()) { month = idx + 1; year = Int(yy) }
        guard var y = year, let mo = month, (1...12).contains(mo) else { return nil }
        if y < 100 { y += 2000 }
        guard (2000...2099).contains(y) else { return nil }
        return String(format: "%02d/%04d", mo, y)
    }

    // MARK: Pieces

    static let strengthPattern = try! NSRegularExpression(
        pattern: #"(?<![\w.])(\d+(?:[.,]\d+)?)\s?(mg|mcg|µg|ug|g|ml|iu|%)(?:\s?/\s?(\d+(?:[.,]\d+)?)?\s?(ml|g|tab))?(?![a-z])"#,
        options: [.caseInsensitive])

    static func strengthMatches(in text: String) -> [String] {
        let ns = text as NSString
        var out: [String] = []
        for m in strengthPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            // "Each 5 ml contains": the 5 ml is the serving, not the strength.
            let after = ns.substring(from: m.range.location + m.range.length).lowercased()
            if after.trimmingCharacters(in: .whitespaces).hasPrefix("contain") { continue }
            let number = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: ".")
            var unit = ns.substring(with: m.range(at: 2)).lowercased()
            if unit == "ug" || unit == "µg" { unit = "mcg" }
            if unit == "iu" { unit = "IU" }
            var s = unit == "%" ? "\(number)%" : "\(number) \(unit)"
            if m.range(at: 4).location != NSNotFound {
                let per = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) + " " : ""
                s += "/\(per)\(ns.substring(with: m.range(at: 4)).lowercased())"
            }
            out.append(s)
        }
        return out
    }

    /// A wrapped line of an ingredients list: "eq. to Pantoprazole 40 mg", "Vitamin D3 250 IU".
    static func continuesIngredients(_ text: String) -> Bool {
        let l = text.lowercased().trimmingCharacters(in: .whitespaces)
        return l.hasPrefix("eq") || l.hasPrefix("to ") || l.hasPrefix("equivalent") || l.hasPrefix("and ") || l.hasPrefix("+")
    }

    static func removingStrengths(_ text: String) -> String {
        let ns = text as NSString
        let out = strengthPattern.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        return out.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
    }

    static func isPriceOrBatch(_ text: String) -> Bool {
        let l = text.lowercased()
        return ["mrp", "rs.", "rs ", "₹", "batch", "b.no", "mfg", "mfd", "exp", "lic", "price", "°", "store"]
            .contains { l.contains($0) }
    }

    static let skipWords = ["rx", "batch", "b.no", "mfg", "mfd", "exp", "mrp", "lic", "composition", "each",
                            "contain", "store", "keep", "dosage", "directions", "direction", "warning", "schedule",
                            "manufactured", "marketed", "distributed", "caution", "read", "only", "use",
                            "ltd", "limited", "pvt", "inc.", "pharma", "laboratories", "labs", "healthcare",
                            "www", ".com", "@", "price", "rs.", "₹", "reach", "children", "prescription",
                            "physician", "doctor", "protect", "light", "moisture", "temperature",
                            "film coated", "uncoated", "strip", "blister", "made in", "india", "customer"]

    static let formWords: Set<String> = ["tablet", "tablets", "capsule", "capsules", "syrup", "suspension", "ip", "bp", "usp",
                                         "tabs", "gastro-resistant", "gastro", "resistant", "enteric", "coated", "prolonged",
                                         "release", "sustained", "extended", "modified", "oral", "solution", "drops", "sr", "er",
                                         "xr", "dispersible", "chewable", "soft", "gelatin", "and", "&"]

    static func isNameLike(_ text: String) -> Bool {
        let l = text.lowercased()
        if skipWords.contains(where: { l.contains($0) }) { return false }
        if continuesIngredients(text) || l.hasPrefix("‘eq") || l.hasPrefix("'eq") { return false }
        let words = l.split(whereSeparator: { $0 == " " }).map { String($0).trimmingCharacters(in: .punctuationCharacters) }
        if !words.isEmpty, words.allSatisfy({ formWords.contains($0) }) { return false }
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        let total = text.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) }.count
        guard total > 0, letters >= 3 else { return false }
        if Double(letters) / Double(total) < 0.45 { return false }
        if text.count > 32 { return false }
        return true
    }

    /// Drops form words from the end and turns ALL CAPS into Title Case.
    static func tidyName(_ text: String) -> String {
        var words = text.split(separator: " ").map(String.init)
        let trailing: Set<String> = ["tablet", "tablets", "tab", "tabs", "capsule", "capsules", "cap", "caps",
                                     "syrup", "suspension", "ip", "bp", "usp", "i.p.", "b.p."]
        while let last = words.last, words.count > 1, trailing.contains(last.lowercased()) { words.removeLast() }
        let joined = words.joined(separator: " ")
        let hasLower = joined.unicodeScalars.contains { CharacterSet.lowercaseLetters.contains($0) }
        return hasLower ? joined : joined.capitalized
    }

    /// "Each film coated tablet contains: Paracetamol IP 650 mg" → "Paracetamol".
    static func genericName(in text: String) -> String? {
        guard let r = text.range(of: "contains", options: .caseInsensitive) else { return nil }
        var rest = String(text[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: ": ."))
        if let m = strengthPattern.firstMatch(in: rest, range: NSRange(location: 0, length: (rest as NSString).length)) {
            rest = (rest as NSString).substring(to: m.range.location)
        }
        let words = rest.split(separator: " ").map(String.init)
            .filter { !["ip", "bp", "usp", "i.p.", "b.p."].contains($0.lowercased()) }
        let name = words.prefix(3).joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard name.count >= 3, isNameLike(name) else { return nil }
        let hasLower = name.unicodeScalars.contains { CharacterSet.lowercaseLetters.contains($0) }
        return hasLower ? name : name.capitalized
    }

    static func unit(in text: String) -> String? {
        if text.range(of: #"\bcapsules?\b|\bcaps\b|softgel"#, options: .regularExpression) != nil { return "capsules" }
        if text.range(of: #"\btablets?\b|\btabs?\b"#, options: .regularExpression) != nil { return "tablets" }
        if text.range(of: #"\bdrops\b"#, options: .regularExpression) != nil { return "drops" }
        if text.range(of: #"\bsachets?\b"#, options: .regularExpression) != nil { return "sachets" }
        if text.range(of: #"\bsyrup\b|\bsuspension\b|\boral solution\b"#, options: .regularExpression) != nil { return "ml" }
        return nil
    }

    static let packPattern = try! NSRegularExpression(
        pattern: #"(?:(\d{1,3})\s?[x×]\s?)?(\d{1,3})\s?(tablets|tablet|tabs|capsules|capsule|caps|sachets)(?!\s*(?:ip|bp|usp)?\s*contain)"#,
        options: [.caseInsensitive])

    static func packCount(in text: String) -> Int? {
        let ns = text as NSString
        var found: Set<Int> = []
        for m in packPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let n = Int(ns.substring(with: m.range(at: 2))), (2...500).contains(n) else { continue }
            // "10 x 15 tablets" is a box of strips: only the strip size (15) is sure.
            found.insert(n)
        }
        return found.count == 1 ? found.first : nil
    }
}
