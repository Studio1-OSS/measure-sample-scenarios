import Measure
import SettleKit
import SwiftUI

/// Shown at first launch, and again whenever the notice changes. Settle
/// doesn't start Measure until the customer answers.
struct DiagnosticsNoticeView: View {
    @ObservedObject var diagnostics: Diagnostics
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.settleAccent)
                    Text("Help us fix problems faster").font(.title2.weight(.bold)).msrUnmask()
                    Text(DiagnosticsNotice.purpose).foregroundStyle(.secondary).msrUnmask()
                    NoticeList(title: "What Settle shares", items: DiagnosticsNotice.collected, icon: "checkmark.circle", color: .settleMint)
                    NoticeList(title: "What it never shares", items: DiagnosticsNotice.neverCollected, icon: "xmark.circle", color: .red)
                    Text("Stored on Settle's own monitoring server in \(diagnostics.dataRegion). \(DiagnosticsNotice.rights)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .msrUnmask()
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button {
                        diagnostics.allow()
                        onDone()
                    } label: {
                        Text("Share diagnostics").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Not now") {
                        diagnostics.decline()
                        onDone()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .background(.bar)
            }
        }
        .interactiveDismissDisabled()
    }
}

/// Profile → Privacy & diagnostics: the switch, what's collected, and the
/// exact list of names the app may send.
struct PrivacyView: View {
    @ObservedObject var diagnostics: Diagnostics

    var body: some View {
        List {
            Section {
                Toggle("Share diagnostics", isOn: Binding(
                    get: { diagnostics.isOn },
                    set: { $0 ? diagnostics.allow() : diagnostics.decline() }
                ))
            } footer: {
                Text(diagnostics.isOn
                     ? "On. Turning it off stops collection immediately and removes your customer reference from the app's monitoring."
                     : "Off. Settle collects nothing about how the app runs on your phone.")
            }

            Section("Why") {
                Text(DiagnosticsNotice.purpose).msrUnmask()
            }
            Section("What Settle shares") {
                ForEach(DiagnosticsNotice.collected, id: \.self) { Text($0).msrUnmask() }
            }
            Section("What it never shares") {
                ForEach(DiagnosticsNotice.neverCollected, id: \.self) { Text($0).msrUnmask() }
            }
            Section("Your rights") {
                Text(DiagnosticsNotice.rights).msrUnmask()
            }
            Section {
                LabeledContent("Stored in", value: diagnostics.dataRegion)
                LabeledContent("Kept for", value: diagnostics.retention)
            } header: {
                Text("Where it goes")
            } footer: {
                Text("Settle runs its own Measure server, so this data isn't shared with a third-party analytics company.")
            }
            Section {
                DisclosureGroup("Every trace and event the app can send") {
                    let policy = TelemetryPolicy.settle
                    ForEach((policy.spans.sorted() + policy.events.sorted()), id: \.self) {
                        Text($0).font(.footnote.monospaced()).msrUnmask()
                    }
                }
            } footer: {
                Text("This list is built into the app. Anything not on it is dropped before it leaves your phone.")
            }
        }
        .navigationTitle("Privacy & diagnostics")
        .onAppear { Telemetry.screen("Privacy") }
    }
}

private struct NoticeList: View {
    let title: String
    let items: [String]
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).msrUnmask()
            ForEach(items, id: \.self) { item in
                Label {
                    Text(item).msrUnmask()
                } icon: {
                    Image(systemName: icon).foregroundStyle(color)
                }
            }
        }
    }
}
