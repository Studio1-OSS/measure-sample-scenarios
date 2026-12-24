import Foundation

/// Finds Indian personal and financial identifiers in text.
///
/// Used in two places: the telemetry policy refuses any value that contains
/// one, and the privacy audit test scans everything the app sent.
///
/// Checksums keep false positives down, so payment IDs, amounts and trace IDs
/// don't trip it: card numbers must pass the Luhn check and Aadhaar numbers
/// the Verhoeff check.
public enum PIIKind: String, CaseIterable, Sendable {
    /// Permanent Account Number, the Indian tax ID: ABCPE1234F.
    case pan
    /// A payment card number: 13 to 19 digits, starting 2 to 8, that pass the Luhn check.
    case cardNumber = "card_number"
    /// A 12-digit Aadhaar number that passes the Verhoeff check.
    case aadhaar
    /// An Indian mobile number, with or without +91.
    case mobile
    case email
    /// A UPI ID (virtual payment address): name@bank.
    case upiId = "upi_id"
}

public struct PIIMatch: Equatable, Sendable {
    public let kind: PIIKind
    public let text: String
}

public enum PIIDetector {
    public static func find(in text: String) -> [PIIMatch] {
        var found: [PIIMatch] = []
        func scan(_ pattern: String, _ kind: PIIKind, valid: (String) -> Bool = { _ in true }) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return }
            let ns = text as NSString
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let s = ns.substring(with: m.range)
                if valid(s), !found.contains(where: { $0.text == s }) { found.append(PIIMatch(kind: kind, text: s)) }
            }
        }
        // The 4th letter of a PAN says what kind of holder it is (P for a person, C for a company, ...).
        scan(#"\b[A-Z]{3}[ABCFGHJLPT][A-Z][0-9]{4}[A-Z]\b"#, .pan)
        scan(#"\b[A-Z0-9._%+-]+@[A-Z0-9-]+(\.[A-Z0-9-]+)+\b"#, .email)
        // A UPI ID has a bank handle after the @ and no dot in it, unlike an email.
        scan(#"\b[A-Z0-9._-]{2,}@[A-Z]{2,}\b(?![.@-])"#, .upiId) { s in !found.contains { $0.kind == .email && $0.text.hasPrefix(s) } }
        // Numbers must stand alone: not inside a hex trace ID or a longer number.
        // Card numbers start with a network prefix (2 to 8), which also keeps
        // out millisecond timestamps, which start with 1.
        scan(#"(?<![0-9A-Za-z])[2-8](?:[ -]?\d){12,18}(?![0-9A-Za-z])"#, .cardNumber) { s in
            let d = digits(s)
            return (13...19).contains(d.count) && luhn(d)
        }
        scan(#"(?<![0-9A-Za-z])[2-9][0-9]{3}[ -]?[0-9]{4}[ -]?[0-9]{4}(?![0-9A-Za-z])"#, .aadhaar) { s in
            let d = digits(s)
            return d.count == 12 && verhoeff(d)
        }
        scan(#"(?<![0-9A-Za-z])(?:\+?91[ -]?|0)?[6-9][0-9]{4}[ -]?[0-9]{5}(?![0-9A-Za-z])"#, .mobile) { s in
            let d = digits(s)
            return d.count == 10 || (d.count == 11 && d.first == 0) || (d.count == 12 && d.starts(with: [9, 1]))
        }
        return found
    }

    /// Patterns for Measure's `logIgnorePatterns`: a log whose body matches
    /// one is dropped on the phone. Without the checksums, so broader.
    public static let logIgnorePatterns = [
        #"[A-Z]{3}[ABCFGHJLPT][A-Z][0-9]{4}[A-Z]"#,
        #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+"#,
        #"(?<![0-9])(?:\+?91[ -]?|0)?[6-9][0-9]{4}[ -]?[0-9]{5}(?![0-9])"#,
        #"(?<![0-9])(?:[0-9][ -]?){11,18}[0-9](?![0-9])"#,
    ]

    public static func contains(_ text: String) -> Bool {
        !find(in: text).isEmpty
    }

    /// Replaces each match with its kind, for showing what was caught: "[mobile]".
    public static func redact(_ text: String) -> String {
        find(in: text).reduce(text) { $0.replacingOccurrences(of: $1.text, with: "[\($1.kind.rawValue)]") }
    }

    static func digits(_ s: String) -> [Int] {
        s.compactMap { $0.wholeNumberValue }
    }

    static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            if i % 2 == 1 {
                let doubled = d * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += d
            }
        }
        return sum % 10 == 0
    }

    private static let d: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 2, 3, 4, 0, 6, 7, 8, 9, 5], [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
        [3, 4, 0, 1, 2, 8, 9, 5, 6, 7], [4, 0, 1, 2, 3, 9, 5, 6, 7, 8], [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
        [6, 5, 9, 8, 7, 1, 0, 4, 3, 2], [7, 6, 5, 9, 8, 2, 1, 0, 4, 3], [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
        [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
    ]
    private static let p: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9], [1, 5, 7, 6, 2, 8, 3, 0, 9, 4], [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
        [8, 9, 1, 6, 0, 4, 3, 5, 2, 7], [9, 4, 5, 3, 1, 2, 6, 8, 7, 0], [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
        [2, 7, 9, 3, 8, 0, 6, 4, 1, 5], [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
    ]

    /// The Verhoeff checksum UIDAI uses for the last digit of an Aadhaar number.
    static func verhoeff(_ digits: [Int]) -> Bool {
        var c = 0
        for (i, digit) in digits.reversed().enumerated() {
            c = d[c][p[i % 8][digit]]
        }
        return c == 0
    }
}
