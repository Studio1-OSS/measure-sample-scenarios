import Foundation

public enum PaymentStatus: String, Codable, Sendable {
    case requiresAction = "requires_action"
    case processing
    case succeeded
    case failed

    /// Only the gateway can move a payment out of these states.
    public var isFinal: Bool { self == .succeeded || self == .failed }
}

public struct Payment: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let billId: String
    /// Amount in paise.
    public let amount: Int
    public let bankId: String?
    public let status: PaymentStatus
    /// The bank page to send the customer to while `status == .requiresAction`.
    public let actionUrl: URL
    /// ISO 8601 timestamp. See `SettleDate.parseTimestamp`.
    public let createdAt: String?
    /// The bank's reference number, set once the payment succeeds.
    public let reference: String?

    public init(
        id: String, billId: String, amount: Int, bankId: String? = nil,
        status: PaymentStatus, actionUrl: URL, createdAt: String? = nil, reference: String? = nil
    ) {
        self.id = id
        self.billId = billId
        self.amount = amount
        self.bankId = bankId
        self.status = status
        self.actionUrl = actionUrl
        self.createdAt = createdAt
        self.reference = reference
    }
}

/// What the customer asked to pay: how much, towards which bill, from which bank.
public struct PaymentRequest: Codable, Equatable, Sendable {
    public let billId: String
    /// Amount in paise.
    public let amount: Int
    public let bankId: String
    /// How the customer picked the amount, for analytics.
    public let amountChoice: AmountChoice

    public init(billId: String, amount: Int, bankId: String, amountChoice: AmountChoice) {
        self.billId = billId
        self.amount = amount
        self.bankId = bankId
        self.amountChoice = amountChoice
    }
}

/// Formats paise as rupees with Indian digit grouping: ₹1,23,456.
/// Paise are shown only when there are some: ₹923.50.
/// Done by hand so the output is the same on every platform.
public func formatRupees(paise: Int) -> String {
    let sign = paise < 0 ? "−" : ""
    let value = abs(paise)
    var digits = Array(String(value / 100))
    var groups: [String] = []
    if digits.count > 3 {
        groups.insert(String(digits.suffix(3)), at: 0)
        digits.removeLast(3)
        while digits.count > 2 {
            groups.insert(String(digits.suffix(2)), at: 0)
            digits.removeLast(2)
        }
    }
    groups.insert(String(digits), at: 0)
    let fraction = value % 100
    let fractionText = fraction == 0 ? "" : "." + (fraction < 10 ? "0" : "") + String(fraction)
    return sign + "₹" + groups.joined(separator: ",") + fractionText
}
