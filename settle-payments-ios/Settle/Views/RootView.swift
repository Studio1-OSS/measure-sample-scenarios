import SettleKit
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var payments: PaymentCoordinator
    @ObservedObject var diagnostics: Diagnostics
    @State private var tab: Tab = .home
    @State private var showingPay = false
    @State private var showingNotice = false

    enum Tab: String {
        case home = "Home"
        case activity = "Activity"
        case profile = "Profile"
    }

    var body: some View {
        TabView(selection: $tab) {
            HomeView(model: model, payments: payments,
                     onPay: { showingPay = true },
                     onSeeAllActivity: { tab = .activity })
                .tabItem { Label("Home", systemImage: "creditcard") }
                .tag(Tab.home)
            ActivityView(model: model)
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
                .tag(Tab.activity)
            ProfileView(model: model, diagnostics: diagnostics)
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                .tag(Tab.profile)
        }
        .tint(.settleAccent)
        .sheet(isPresented: $showingPay, onDismiss: { payments.reset() }) {
            PaySheet(model: model, payments: payments)
        }
        .fullScreenCover(isPresented: $showingNotice) {
            DiagnosticsNoticeView(diagnostics: diagnostics) { showingNotice = false }
        }
        .task { await model.refresh() }
        .onAppear {
            showingNotice = diagnostics.needsNotice
            Telemetry.screen(tab.rawValue)
        }
        .onChange(of: tab) { Telemetry.screen($0.rawValue) }
        .onChange(of: payments.state) { state in
            switch state {
            case .confirming:
                // Back from the bank: show the customer where their payment is.
                showingPay = true
            case .succeeded, .failed, .stillProcessing:
                Task { await model.refresh() }
            default:
                break
            }
        }
    }
}
