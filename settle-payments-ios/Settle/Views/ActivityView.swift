import Measure
import SettleKit
import SwiftUI

struct ActivityView: View {
    @ObservedObject var model: AppModel
    @State private var segment: Segment = .payments

    enum Segment: String, CaseIterable {
        case payments = "Bill payments"
        case spends = "Card spends"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $segment) {
                        ForEach(Segment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                switch segment {
                case .payments:
                    if model.payments.isEmpty {
                        empty("No payments yet")
                    } else {
                        Section {
                            ForEach(model.payments) { payment in
                                PaymentRow(payment: payment, bank: model.bank(id: payment.bankId))
                            }
                        } footer: {
                            Text("Payments that are still processing can take up to an hour to show as paid.")
                        }
                    }
                case .spends:
                    if model.transactions.isEmpty {
                        empty("No spends on this statement")
                    } else {
                        Section(model.account?.statement.period ?? "This statement") {
                            ForEach(model.transactions) { TransactionRow(transaction: $0) }
                        }
                    }
                }
            }
            .navigationTitle("Activity")
            .refreshable { await model.refresh() }
            .onChange(of: segment) { Telemetry.screen($0 == .payments ? "Activity.Payments" : "Activity.Spends") }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .listRowBackground(Color.clear)
    }
}
