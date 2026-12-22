import Foundation

/// Everything Settle is allowed to send to Measure, by name.
///
/// Measure's SDK sends custom attributes exactly as the app gives them. So the
/// app decides what's safe: every span, event, screen and log message has to
/// be on these lists, every attribute key has a rule for its value, and every
/// value is scanned for personal data. Anything else is dropped.
///
/// This list is also the answer to "what do you collect?" in a DPDP review,
/// and the Privacy screen in the app shows it to customers.
public struct TelemetryPolicy: Sendable {
    public enum Rule: Sendable, Equatable {
        /// Lowercase letters, digits and `_ . : -`, at most 64 characters, like `pay_27b9ddbd`.
        /// A name in lowercase fits too, so use this only for IDs and codes
        /// that Settle or its gateway makes, never for something a person typed.
        case identifier
        case oneOf(Set<String>)
        case int(ClosedRange<Int>)
        case bool
    }

    public let spans: Set<String>
    public let events: Set<String>
    public let screens: Set<String>
    public let logMessages: Set<String>
    public let attributes: [String: Rule]

    public init(spans: Set<String>, events: Set<String>, screens: Set<String>, logMessages: Set<String>, attributes: [String: Rule]) {
        self.spans = spans
        self.events = events
        self.screens = screens
        self.logMessages = logMessages
        self.attributes = attributes
    }

    /// Why a value didn't pass, if it didn't.
    public func check(_ key: String, _ value: TelemetryValue) -> TelemetryViolation? {
        guard let rule = attributes[key] else { return .unknownAttribute(key) }
        if let pii = PIIDetector.find(in: value.description).first { return .personalData(key: key, kind: pii.kind) }
        switch (rule, value) {
        case (.identifier, .string(let s)) where Self.isIdentifier(s): return nil
        case (.oneOf(let allowed), .string(let s)) where allowed.contains(s): return nil
        case (.int(let range), .int(let i)) where range.contains(i): return nil
        case (.bool, .bool): return nil
        default: return .invalidValue(key: key)
        }
    }

    static func isIdentifier(_ s: String) -> Bool {
        // Bytes, not Characters: a Character range like "a"..."z" also
        // contains letters with combining accents.
        let bytes = s.utf8
        guard (1...64).contains(bytes.count) else { return false }
        return bytes.allSatisfy { byte in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || "_.:-".utf8.contains(byte)
        }
    }
}

public enum TelemetryViolation: Equatable, Sendable, CustomStringConvertible {
    case unknownSpan(String)
    case unknownEvent(String)
    case unknownScreen(String)
    case unknownLogMessage(String)
    case unknownAttribute(String)
    case invalidValue(key: String)
    case personalData(key: String, kind: PIIKind)

    public var description: String {
        switch self {
        case .unknownSpan(let n): return "span \(n) is not in the policy"
        case .unknownEvent(let n): return "event \(n) is not in the policy"
        case .unknownScreen(let n): return "screen \(n) is not in the policy"
        case .unknownLogMessage(let n): return "log message \(n) is not in the policy"
        case .unknownAttribute(let k): return "attribute \(k) is not in the policy"
        case .invalidValue(let k): return "value of \(k) doesn't match its rule"
        case .personalData(let k, let kind): return "value of \(k) contains a \(kind.rawValue)"
        }
    }
}

public extension TelemetryPolicy {
    private static let statuses: Set<String> = ["requires_action", "processing", "succeeded", "failed", "unknown"]

    /// Settle's policy.
    static let settle = TelemetryPolicy(
        spans: [
            "checkout.pay", "payment.create", "payment.bank_handoff", "payment.confirm",
            "home.load", "account.fetch", "transactions.fetch", "payments.fetch", "banks.fetch",
        ],
        events: ["payment_result_shown", "excess_payment_seen"],
        screens: ["Home", "Activity", "Activity.Payments", "Activity.Spends", "Profile", "Privacy", "Pay", "PaymentProgress", "Receipt"],
        logMessages: ["ignoring_bank_return"],
        attributes: [
            // Payments
            "method": .oneOf(["netbanking"]),
            "bank_id": .identifier,
            "amount_choice": .oneOf(Set(AmountChoice.allCases.map(\.rawValue))),
            "returned_via": .oneOf(["redirect", "foreground", "relaunch", "manual_check", "pay_tapped", "idempotent_replay"]),
            "resumed_from_saved_payment": .bool,
            "result": .oneOf(["succeeded", "failed", "still_processing"]),
            "server_status": .oneOf(statuses),
            "last_server_status": .oneOf(statuses),
            "polls": .int(0...100),
            "poll_errors": .int(0...100),
            "payment_id": .identifier,
            "bill_id": .identifier,
            // Home
            "first_load": .bool,
            // Errors
            "step": .oneOf(["create", "confirm", "home_load"]),
            "error_category": .oneOf(Set(ErrorCategory.allCases.map(\.rawValue))),
            "http_status": .int(100...599),
            "gateway_code": .identifier,
            // Bug reports
            "source": .oneOf(["shake", "profile", "excess_payment_banner", "privacy"]),
        ]
    )
}
