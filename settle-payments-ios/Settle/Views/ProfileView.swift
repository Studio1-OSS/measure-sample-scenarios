import Measure
import SettleKit
import SwiftUI

struct ProfileView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var diagnostics: Diagnostics

    var body: some View {
        NavigationStack {
            List {
                if let account = model.account {
                    Section {
                        HStack(spacing: 14) {
                            Text(initials(account.customer.name))
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(width: 56, height: 56)
                                .background(Color.settleAccent, in: Circle())
                            // The customer's name, phone and email are personal data.
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.customer.name).font(.headline)
                                Text(account.customer.phone).font(.subheadline).foregroundStyle(.secondary)
                                Text(account.customer.email).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .msrMask()
                        }
                        .padding(.vertical, 4)
                    }

                    Section("Card") {
                        LabeledContent("Card", value: "\(account.card.name) •••• \(account.card.last4)")
                        LabeledContent("Network", value: account.card.network)
                        LabeledContent("Credit limit", value: formatRupees(paise: account.card.creditLimit))
                        LabeledContent("Available", value: formatRupees(paise: account.card.available))
                        LabeledContent("Reward points", value: account.card.rewardPoints.formatted())
                        LabeledContent("Member since", value: SettleDate.formatDay(account.customer.memberSince, withYear: true))
                    }
                    .msrMask()
                } else if let error = model.loadError {
                    LoadErrorView(message: error) { await model.refresh() }
                }

                Section {
                    NavigationLink {
                        PrivacyView(diagnostics: diagnostics)
                    } label: {
                        LabeledContent {
                            Text(diagnostics.isOn ? "On" : "Off")
                        } label: {
                            Label("Privacy & diagnostics", systemImage: "hand.raised")
                        }
                    }
                    Button {
                        Telemetry.reportProblem(from: "profile")
                    } label: {
                        Label("Report a problem", systemImage: "exclamationmark.bubble")
                    }
                    .disabled(!diagnostics.isOn)
                } header: {
                    Text("Help")
                } footer: {
                    Text(diagnostics.isOn
                         ? "You can also shake your phone on any screen. Reports include a screenshot with all text hidden. Please don't type card or account details in the report."
                         : "Bug reports need diagnostics on. You can also write to support@settle.example.")
                }

                Section("About") {
                    LabeledContent("Version", value: Telemetry.appVersion)
                    LabeledContent("Customer ID", value: model.account?.customer.id ?? "–")
                    LabeledContent("Server", value: model.gatewayURL.absoluteString)
                }
            }
            .navigationTitle("Profile")
            .refreshable { await model.refresh() }
        }
    }

    private func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }
}
