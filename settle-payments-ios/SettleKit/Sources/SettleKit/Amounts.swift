import Foundation

/// How the customer picked the amount on the pay screen.
public enum AmountChoice: String, Codable, CaseIterable, Sendable {
    case outstanding
    case minimum
    case custom
}

public enum AmountProblem: Error, Equatable, Sendable {
    case empty
    case notANumber
    /// Below the smallest netbanking payment the gateway accepts.
    case belowMinimumPayment(minimum: Int)
    /// More than is left to pay on the statement.
    case aboveOutstanding(outstanding: Int)
    case nothingDue

    public var message: String {
        switch self {
        case .empty: return "Enter an amount."
        case .notANumber: return "Enter an amount in rupees, like 5,000."
        case .belowMinimumPayment(let minimum): return "The smallest payment is \(formatRupees(paise: minimum))."
        case .aboveOutstanding(let outstanding): return "You only owe \(formatRupees(paise: outstanding))."
        case .nothingDue: return "Nothing is due on this statement."
        }
    }
}

public enum PaymentAmounts {
    /// The gateway rejects netbanking payments under ₹100.
    public static let minimumPayment = 100_00

    /// Parses what the customer typed, in rupees, into paise.
    /// Accepts "5000", "5,000", "₹5,000" and "923.50". Returns nil for anything else.
    public static func parseRupees(_ text: String) -> Int? {
        let cleaned = text
            .replacingOccurrences(of: "₹", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2,
              let whole = parts.first, !whole.isEmpty, whole.allSatisfy(\.isASCIIDigit),
              let rupees = Int(whole), rupees < 1_00_00_000
        else { return nil }
        var paise = 0
        if parts.count == 2 {
            let fraction = parts[1]
            guard (1...2).contains(fraction.count), fraction.allSatisfy(\.isASCIIDigit) else { return nil }
            paise = Int(fraction)! * (fraction.count == 1 ? 10 : 1)
        }
        return rupees * 100 + paise
    }

    /// The amount for a choice, or the reason it can't be paid.
    public static func amount(
        for choice: AmountChoice, customText: String, statement: Statement
    ) -> Result<Int, AmountProblem> {
        guard statement.outstanding > 0 else { return .failure(.nothingDue) }
        switch choice {
        case .outstanding:
            return .success(statement.outstanding)
        case .minimum:
            // A minimum due under ₹100 still has to clear the gateway's floor,
            // unless that's everything that's left.
            let minimum = max(statement.minimumOutstanding, min(minimumPayment, statement.outstanding))
            return .success(minimum)
        case .custom:
            if customText.trimmingCharacters(in: .whitespaces).isEmpty { return .failure(.empty) }
            guard let paise = parseRupees(customText) else { return .failure(.notANumber) }
            return validate(paise, statement: statement)
        }
    }

    public static func validate(_ paise: Int, statement: Statement) -> Result<Int, AmountProblem> {
        if statement.outstanding == 0 { return .failure(.nothingDue) }
        if paise > statement.outstanding { return .failure(.aboveOutstanding(outstanding: statement.outstanding)) }
        if paise < minimumPayment && paise != statement.outstanding {
            return .failure(.belowMinimumPayment(minimum: minimumPayment))
        }
        return .success(paise)
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
