import Foundation

public struct Customer: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let phone: String
    public let email: String
    public let memberSince: String

    public var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

public struct Card: Codable, Equatable, Sendable {
    public let name: String
    public let network: String
    public let last4: String
    /// Amounts in paise.
    public let creditLimit: Int
    public let available: Int
    public let rewardPoints: Int

    /// Share of the credit limit in use, from 0 to 1.
    public var utilization: Double {
        guard creditLimit > 0 else { return 0 }
        return min(1, max(0, Double(creditLimit - available) / Double(creditLimit)))
    }
}

/// The current card statement. All amounts are in paise.
public struct Statement: Codable, Equatable, Sendable {
    public let id: String
    public let period: String
    public let generatedOn: String
    /// `yyyy-MM-dd`.
    public let dueDate: String
    public let totalDue: Int
    public let minimumDue: Int
    /// Paid towards this statement so far.
    public let paid: Int
    public let outstanding: Int
    /// Paid beyond the total due. Almost always the same bill paid twice.
    public let excess: Int

    public var isPaid: Bool { outstanding == 0 }
    /// The minimum due still left to pay, after any part payment.
    public var minimumOutstanding: Int { max(0, min(outstanding, minimumDue - paid)) }
}

public struct Account: Codable, Equatable, Sendable {
    public let customer: Customer
    public let card: Card
    public let statement: Statement
}

public struct CardTransaction: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let merchant: String
    public let category: String
    /// Paise. Negative for refunds.
    public let amount: Int
    /// `yyyy-MM-dd`.
    public let date: String

    public var isRefund: Bool { amount < 0 }
}

public struct Bank: Codable, Equatable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// Brand colour as `#rrggbb`.
    public let color: String

    public init(id: String, name: String, color: String) {
        self.id = id
        self.name = name
        self.color = color
    }

    /// The colour as 0xRRGGBB, or nil if it doesn't parse.
    public var rgb: Int? {
        guard color.hasPrefix("#"), color.count == 7 else { return nil }
        return Int(color.dropFirst(), radix: 16)
    }
}
