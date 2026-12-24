import Foundation

/// Date helpers for the `yyyy-MM-dd` dates and ISO 8601 timestamps the
/// gateway sends. Statement dates are calendar dates in India, so they are
/// read in IST whatever the phone's time zone is.
public enum SettleDate {
    public static let india = TimeZone(identifier: "Asia/Kolkata")!

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = india
        return calendar
    }

    private static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                     "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// Parses `yyyy-MM-dd` as midnight IST.
    public static func parseDay(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// "8 Jan", or "8 Jan 2027" with `withYear`.
    public static func formatDay(_ text: String, withYear: Bool = false) -> String {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return text }
        let day = "\(parts[2]) \(monthNames[parts[1] - 1])"
        return withYear ? "\(day) \(parts[0])" : day
    }

    /// Whole days from `now` until the start of `day`, counted in IST.
    /// Negative once the day has passed; 0 on the day itself.
    public static func daysUntil(_ day: String, from now: Date) -> Int? {
        guard let due = parseDay(day) else { return nil }
        let today = calendar.startOfDay(for: now)
        return calendar.dateComponents([.day], from: today, to: due).day
    }

    /// "Due today", "Due tomorrow", "Due in 5 days", "Overdue by 2 days".
    public static func dueLabel(_ day: String, from now: Date) -> String {
        guard let days = daysUntil(day, from: now) else { return "Due \(formatDay(day))" }
        switch days {
        case ..<(-1): return "Overdue by \(-days) days"
        case -1: return "Overdue by 1 day"
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        default: return "Due in \(days) days"
        }
    }

    /// "Dec 2026 bill" for `bill_2026_12`; the id itself for anything else.
    public static func billLabel(_ billId: String) -> String {
        let parts = billId.split(separator: "_")
        guard parts.count == 3, parts[0] == "bill", let year = Int(parts[1]),
              let month = Int(parts[2]), (1...12).contains(month) else { return billId }
        return "\(monthNames[month - 1]) \(year) bill"
    }

    /// Parses gateway timestamps, with or without fractional seconds.
    public static func parseTimestamp(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
