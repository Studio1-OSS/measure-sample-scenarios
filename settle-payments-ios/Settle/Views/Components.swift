import Measure
import SettleKit
import SwiftUI

/// A round badge with the bank's initial in its brand colour.
struct BankBadge: View {
    let bank: Bank?
    var size: CGFloat = 36

    var body: some View {
        let color = bank?.rgb.map { Color(rgb: $0) } ?? .gray
        Text(String(bank?.name.prefix(1) ?? "?"))
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .accessibilityHidden(true)
    }
}

struct StatusPill: View {
    let status: PaymentStatus

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: Capsule())
            .msrUnmask()
    }

    private var label: String {
        switch status {
        case .requiresAction: return "Not completed"
        case .processing: return "Processing"
        case .succeeded: return "Paid"
        case .failed: return "Failed"
        }
    }

    private var color: Color {
        switch status {
        case .requiresAction: return .secondary
        case .processing: return .settleAmber
        case .succeeded: return .settleMint
        case .failed: return .red
        }
    }
}

struct PaymentRow: View {
    let payment: Payment
    let bank: Bank?

    var body: some View {
        HStack(spacing: 12) {
            BankBadge(bank: bank)
            VStack(alignment: .leading, spacing: 2) {
                Text(SettleDate.billLabel(payment.billId)).font(.body.weight(.medium)).msrUnmask()
                Text([bank?.name, payment.createdAt.flatMap(formatTimestamp)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .msrUnmask()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(formatRupees(paise: payment.amount)).font(.body.weight(.semibold)).monospacedDigit().msrMask()
                StatusPill(status: payment.status)
            }
        }
        .padding(.vertical, 2)
    }
}

struct TransactionRow: View {
    let transaction: CardTransaction

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.settleAccent)
                .frame(width: 36, height: 36)
                .background(Color.settleAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.merchant).font(.body.weight(.medium))
                Text("\(transaction.category) · \(SettleDate.formatDay(transaction.date))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(transaction.isRefund ? "+" + formatRupees(paise: -transaction.amount) : formatRupees(paise: transaction.amount))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(transaction.isRefund ? Color.settleMint : Color.primary)
                .msrMask()
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch transaction.category {
        case "Food & drinks": return "fork.knife"
        case "Travel": return "airplane"
        case "Groceries": return "cart"
        case "Entertainment": return "ticket"
        case "Shopping": return "bag"
        case "Bills": return "doc.text"
        default: return "creditcard"
        }
    }
}

/// Shown when the account couldn't load.
struct LoadErrorView: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Try again") { Task { await retry() } }.buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

/// "4 Dec, 10:12 am" in the phone's locale and time zone.
func formatTimestamp(_ text: String) -> String? {
    SettleDate.parseTimestamp(text)?.formatted(date: .abbreviated, time: .shortened)
}
