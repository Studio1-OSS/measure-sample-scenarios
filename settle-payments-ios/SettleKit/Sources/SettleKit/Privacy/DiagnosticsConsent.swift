import Foundation

/// The customer's choice about sharing diagnostics with Settle.
///
/// India's Digital Personal Data Protection Act asks for consent that is
/// free, specific, informed, unconditional and unambiguous (section 6(1)),
/// after a notice that says what is collected and why, how to withdraw and
/// how to complain to the Board (section 5(1)), and as easy to withdraw as to
/// give (section 6(4)). Session data tied to a customer ID is personal data,
/// even without a name in it. So Settle asks before it starts Measure, and
/// stops Measure the moment the customer says no.
public enum DiagnosticsConsent: Codable, Equatable, Sendable {
    case notAsked
    case granted(at: Date, noticeVersion: Int)
    case declined(at: Date)

    public var allowsDiagnostics: Bool {
        if case .granted(_, let version) = self { return version == DiagnosticsNotice.version }
        return false
    }

    /// True when the customer should see the notice: never asked, or they
    /// agreed to an older version of it.
    public var needsNotice: Bool {
        switch self {
        case .notAsked: return true
        case .granted(_, let version): return version != DiagnosticsNotice.version
        case .declined: return false
        }
    }
}

/// What the notice says. Bump `version` when it changes, and customers who
/// agreed to the old one are asked again.
public enum DiagnosticsNotice {
    public static let version = 1
    public static let purpose = "Find and fix problems in the app, like payments that look failed when they went through."
    public static let collected = [
        "App crashes, freezes and errors (the kind of error, not its message)",
        "How long screens and payment steps take",
        "Which screens you open and where you tap",
        "Request timings to our servers (never what was sent or received)",
        "Your device model, OS version and network type",
        "A random customer reference, so support can find your session if you contact us",
    ]
    public static let neverCollected = [
        "Your name, phone number, email or address",
        "Card numbers, account numbers, UPI IDs, PAN or Aadhaar",
        "Amounts you pay, or what you spend on",
        "Anything you type",
        "Screenshots, except in a bug report you choose to send, with text hidden",
    ]
    /// How to change your mind or complain. Section 5(1) of the DPDP Act asks
    /// the notice to say both, including how to complain to the Board.
    public static let rights = "You can turn this off any time in Profile → Privacy & diagnostics. "
        + "Questions or complaints: privacy@settle.example. If we don't resolve them, "
        + "you can complain to the Data Protection Board of India."
}

public protocol ConsentStorage: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: ConsentStorage {}

public final class ConsentStore: @unchecked Sendable {
    private let storage: ConsentStorage
    private let key = "diagnostics_consent"
    private let clock: () -> Date

    public init(storage: ConsentStorage, clock: @escaping () -> Date = Date.init) {
        self.storage = storage
        self.clock = clock
    }

    public var current: DiagnosticsConsent {
        guard let data = storage.data(forKey: key),
              let consent = try? JSONDecoder().decode(DiagnosticsConsent.self, from: data) else { return .notAsked }
        return consent
    }

    @discardableResult
    public func grant() -> DiagnosticsConsent {
        save(.granted(at: clock(), noticeVersion: DiagnosticsNotice.version))
    }

    @discardableResult
    public func decline() -> DiagnosticsConsent {
        save(.declined(at: clock()))
    }

    private func save(_ consent: DiagnosticsConsent) -> DiagnosticsConsent {
        storage.set(try? JSONEncoder().encode(consent), forKey: key)
        return consent
    }
}
