import Measure
import SettleKit
import SwiftUI

struct HomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var payments: PaymentCoordinator
    let onPay: () -> Void
    let onSeeAllActivity: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let account = model.account {
                        CardFace(card: account.card)
                        if let request = payments.inFlight {
                            InFlightBanner(request: request, bank: model.bank(id: request.bankId), action: onPay)
                        }
                        if account.statement.excess > 0 {
                            ExcessPaymentBanner(excess: account.statement.excess, billId: account.statement.id)
                        }
                        StatementCard(
                            statement: account.statement,
                            payDisabled: payments.inFlight != nil,
                            onPay: onPay
                        )
                        RewardsCard(points: account.card.rewardPoints)
                        recentSpends
                    } else if let error = model.loadError {
                        LoadErrorView(message: error) { await model.refresh() }
                    } else {
                        ProgressView().padding(.vertical, 80)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(greeting)
            .refreshable { await model.refresh() }
        }
    }

    private var greeting: String {
        guard let name = model.account?.customer.firstName else { return "Settle" }
        return "Hi, \(name)"
    }

    private var recentSpends: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent spends").font(.headline).msrUnmask()
                Spacer()
                Button("See all", action: onSeeAllActivity).font(.subheadline)
            }
            VStack(spacing: 10) {
                ForEach(model.transactions.prefix(4)) { transaction in
                    TransactionRow(transaction: transaction)
                    if transaction.id != model.transactions.prefix(4).last?.id { Divider() }
                }
            }
            .settleCard()
        }
    }
}

/// The card itself: network, masked number and how much limit is left.
struct CardFace: View {
    let card: Card

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(card.name).font(.headline).msrUnmask()
                Spacer()
                Text(card.network.uppercased()).font(.headline.italic()).msrUnmask()
            }
            Text("••••  ••••  ••••  \(card.last4)")
                .font(.system(.title3, design: .monospaced))
                .msrMask()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Available").font(.caption).opacity(0.8).msrUnmask()
                    Spacer()
                    Text("\(formatRupees(paise: card.available)) of \(formatRupees(paise: card.creditLimit))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .msrMask()
                }
                ProgressView(value: card.utilization)
                    .tint(.white)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [.settleInk, .settleAccent], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }
}

struct StatementCard: View {
    let statement: Statement
    let payDisabled: Bool
    let onPay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Statement").font(.headline).msrUnmask()
                Spacer()
                Text(statement.period).font(.caption).foregroundStyle(.secondary).msrUnmask()
            }

            if statement.isPaid {
                Label("Paid in full. Nothing due.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(Color.settleMint)
                    .font(.title3.weight(.semibold))
                    .msrUnmask()
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total due").font(.subheadline).foregroundStyle(.secondary).msrUnmask()
                    Text(formatRupees(paise: statement.outstanding))
                        .font(.system(size: 36, weight: .bold))
                        .monospacedDigit()
                        .msrMask()
                    Text(SettleDate.dueLabel(statement.dueDate, from: .now) + " · " + SettleDate.formatDay(statement.dueDate, withYear: true))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.settleAmber)
                        .msrUnmask()
                }
            }

            Divider()
            HStack {
                LabeledValue(title: "Minimum due", value: formatRupees(paise: statement.minimumOutstanding))
                Spacer()
                LabeledValue(title: "Paid so far", value: formatRupees(paise: statement.paid))
            }

            if !statement.isPaid {
                Button(action: onPay) {
                    Text(payDisabled ? "Payment in progress" : "Pay bill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(payDisabled)
            }
        }
        .settleCard()
    }
}

private struct LabeledValue: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary).msrUnmask()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().msrMask()
        }
    }
}

/// A payment the customer started and hasn't seen finish.
struct InFlightBanner: View {
    let request: PaymentRequest
    let bank: Bank?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "hourglass").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    // msrMask on tappable views: Measure records a tapped view's
                    // first line of text unless the view is masked explicitly.
                    Text("Payment of \(formatRupees(paise: request.amount)) in progress")
                        .font(.subheadline.weight(.semibold))
                        .msrMask()
                    Text("Waiting on \(bank?.name ?? "your bank"). Tap to see where it is.")
                        .font(.caption)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }
            .foregroundStyle(Color.settleAmber)
            .padding(14)
            .background(Color.settleAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// Paid more than the bill: almost always the same bill paid twice.
struct ExcessPaymentBanner: View {
    let excess: Int
    let billId: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("You paid \(formatRupees(paise: excess)) more than your bill", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .msrMask()
            Text("The extra amount stays on your card as credit and is used for your next spends. Contact us if you want it refunded.")
                .font(.caption)
            Button("Contact support") {
                Telemetry.reportProblem(from: "excess_payment_banner", billId: billId)
            }
            .font(.caption.weight(.semibold))
        }
        .foregroundStyle(.red)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct RewardsCard: View {
    let points: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .foregroundStyle(Color.settleAccent)
                .frame(width: 36, height: 36)
                .background(Color.settleAccent.opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("\(points.formatted()) reward points").font(.subheadline.weight(.semibold))
                Text("Worth \(formatRupees(paise: points * 25)) on travel bookings").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .settleCard()
    }
}
