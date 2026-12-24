import Measure
import SettleKit
import SwiftUI

/// The pay flow in one sheet: choose an amount and a bank, follow the payment
/// through the bank, and see the receipt.
struct PaySheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject var payments: PaymentCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch payments.state {
        case .ready:
            if let account = model.account {
                PayForm(account: account, banks: model.banks, lastBankId: model.payments.first?.bankId) { request in
                    Task { await payments.pay(request) }
                }
                .navigationTitle("Pay bill")
            } else {
                ProgressView()
            }
        case .succeeded(let payment):
            ReceiptView(payment: payment, bank: model.bank(id: payment.bankId), card: model.account?.card) {
                dismiss()
            }
            .navigationTitle("Receipt")
        default:
            PaymentProgressView(payments: payments, bank: model.bank(id: payments.inFlight?.bankId))
                .navigationTitle("Payment")
        }
    }
}

struct PayForm: View {
    let account: Account
    let banks: [Bank]
    let lastBankId: String?
    let onPay: (PaymentRequest) -> Void

    @State private var choice: AmountChoice = .outstanding
    @State private var customText = ""
    @State private var bankId: String?
    @FocusState private var customFocused: Bool

    private var statement: Statement { account.statement }

    private var amount: Result<Int, AmountProblem> {
        PaymentAmounts.amount(for: choice, customText: customText, statement: statement)
    }

    var body: some View {
        List {
            Section {
                amountRow(.outstanding, title: "Total due",
                          detail: formatRupees(paise: statement.outstanding))
                amountRow(.minimum, title: "Minimum due",
                          detail: formatRupees(paise: (try? PaymentAmounts.amount(for: .minimum, customText: "", statement: statement).get()) ?? 0))
                amountRow(.custom, title: "Other amount", detail: nil)
                if choice == .custom {
                    HStack {
                        Text("₹").foregroundStyle(.secondary)
                        TextField("Amount", text: $customText)
                            .keyboardType(.decimalPad)
                            .focused($customFocused)
                            .msrMask()
                    }
                    .font(.title3.weight(.semibold))
                }
            } header: {
                Text("Amount")
            } footer: {
                if case .failure(let problem) = amount, choice == .custom, !customText.isEmpty {
                    Text(problem.message).foregroundStyle(.red)
                } else {
                    Text(SettleDate.dueLabel(statement.dueDate, from: .now) + ". Paying the minimum avoids a late fee, but interest applies to the rest.")
                }
            }

            Section("Pay from") {
                ForEach(banks) { bank in
                    Button {
                        bankId = bank.id
                    } label: {
                        HStack(spacing: 12) {
                            BankBadge(bank: bank, size: 30)
                            Text(bank.name).foregroundStyle(.primary)
                            Spacer()
                            if selectedBankId == bank.id {
                                Image(systemName: "checkmark").foregroundStyle(Color.settleAccent).fontWeight(.semibold)
                            }
                        }
                    }
                }
            }

            Section {
                Button {
                    guard case .success(let paise) = amount, let bank = selectedBankId else { return }
                    onPay(PaymentRequest(billId: statement.id, amount: paise, bankId: bank, amountChoice: choice))
                } label: {
                    Text(payTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .msrMask()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canPay)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                Text("You'll approve the payment on your bank's NetBanking page, then come back here.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear { Telemetry.screen("Pay") }
    }

    private var selectedBankId: String? {
        bankId ?? lastBankId.flatMap { id in banks.contains { $0.id == id } ? id : nil } ?? banks.first?.id
    }

    private var canPay: Bool {
        if case .success = amount, selectedBankId != nil { return true }
        return false
    }

    private var payTitle: String {
        if case .success(let paise) = amount { return "Pay \(formatRupees(paise: paise))" }
        return "Pay"
    }

    private func amountRow(_ option: AmountChoice, title: String, detail: String?) -> some View {
        Button {
            choice = option
            customFocused = option == .custom
        } label: {
            HStack {
                Image(systemName: choice == option ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(choice == option ? Color.settleAccent : .secondary)
                Text(title).foregroundStyle(.primary)
                Spacer()
                if let detail {
                    Text(detail).foregroundStyle(.secondary).monospacedDigit().msrMask()
                }
            }
        }
    }
}

/// Where the payment is: being created, at the bank, being confirmed, or failed.
struct PaymentProgressView: View {
    @ObservedObject var payments: PaymentCoordinator
    let bank: Bank?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            switch payments.state {
            case .creating:
                ProgressView().controlSize(.large)
                title("Contacting \(bankName)…")
            case .atBank:
                icon("building.columns", .settleAccent)
                title("Approve the payment with \(bankName)")
                detail("We opened \(bankName)'s NetBanking page. Once you approve, you'll come straight back here.")
                Button("I've approved it. Check status") {
                    Task { await payments.checkStatus() }
                }
            case .confirming:
                ProgressView().controlSize(.large)
                title("Confirming with \(bankName)…")
                detail("This usually takes a few seconds.")
            case .stillProcessing:
                icon("clock.badge.checkmark", .settleAmber)
                title("\(bankName) is still confirming your payment")
                detail("Please don't pay again. Banks can take a few minutes at month end. You can close this; we'll keep the payment on Home until it's confirmed.")
                Button {
                    Task { await payments.checkStatus() }
                } label: {
                    Text("Check again").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            case .failed(let message):
                icon("xmark.octagon.fill", .red)
                title("Payment didn't go through")
                detail(message)
                Button {
                    Task { await payments.retry() }
                } label: {
                    Text("Try again").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                Button("Change amount or bank") { payments.reset() }
            default:
                EmptyView()
            }
            Spacer()
            if let request = payments.inFlight {
                Text("\(formatRupees(paise: request.amount)) to Settle Card Services")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .msrMask()
            }
        }
        .padding(24)
        .multilineTextAlignment(.center)
        .onAppear { Telemetry.screen("PaymentProgress") }
    }

    private var bankName: String { bank?.name ?? "your bank" }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).font(.system(size: 52)).foregroundStyle(color)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.title3.weight(.semibold)).msrUnmask()
    }

    private func detail(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).msrUnmask()
    }
}

struct ReceiptView: View {
    let payment: Payment
    let bank: Bank?
    let card: Card?
    let onDone: () -> Void

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 52)).foregroundStyle(Color.settleMint)
                    Text("Payment successful").font(.title3.weight(.semibold)).msrUnmask()
                    Text(formatRupees(paise: payment.amount)).font(.system(size: 34, weight: .bold)).monospacedDigit().msrMask()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            Section {
                LabeledContent("Paid to", value: card.map { "\($0.name) •••• \($0.last4)" } ?? "Settle card")
                LabeledContent("From", value: bank?.name ?? "NetBanking")
                LabeledContent("For", value: SettleDate.billLabel(payment.billId))
                if let createdAt = payment.createdAt.flatMap(formatTimestamp) {
                    LabeledContent("Date", value: createdAt)
                }
                LabeledContent("Bank reference", value: payment.reference ?? "Pending")
                LabeledContent("Payment ID", value: payment.id)
            }
            .msrMask()
            Section {
                ShareLink(item: receiptText) {
                    Label("Share receipt", systemImage: "square.and.arrow.up")
                }
                Button("Done", action: onDone).fontWeight(.semibold)
            } footer: {
                Text("Your available limit updates within a few minutes.")
            }
        }
        .onAppear { Telemetry.screen("Receipt") }
    }

    private var receiptText: String {
        [
            "Settle payment receipt",
            "Amount: \(formatRupees(paise: payment.amount))",
            "For: \(SettleDate.billLabel(payment.billId))",
            "From: \(bank?.name ?? "NetBanking")",
            "Bank reference: \(payment.reference ?? "Pending")",
            "Payment ID: \(payment.id)",
        ].joined(separator: "\n")
    }
}
