import Measure
import SettleKit
import SwiftUI

@main
struct SettleApp: App {
    @StateObject private var model: AppModel
    @StateObject private var payments: PaymentCoordinator
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        // Start Measure first so it sees launch timing and early crashes.
        Measure.initialize(
            with: ClientInfo(
                apiKey: info["MeasureApiKey"] as? String ?? "",
                apiUrl: info["MeasureApiUrl"] as? String ?? ""
            ),
            config: BaseMeasureConfig()
        )
        // A stable, non-identifying customer ID, so support can find a
        // customer's sessions without putting PII in Measure.
        Measure.setUserId("cust_7f3a91")
        // Shake anywhere to report a problem, with the session attached.
        Measure.onShake {
            Telemetry.reportProblem(from: "shake")
        }

        let gatewayURL = URL(string: info["SettleGatewayUrl"] as? String ?? "")
            ?? URL(string: "http://localhost:4242")!
        let client = SettleClient(baseURL: gatewayURL)
        _model = StateObject(wrappedValue: AppModel(service: client, gatewayURL: gatewayURL))
        // Saved to disk, so a payment survives iOS ending the app while the
        // customer is at their bank.
        let store = (try? PendingPaymentStore.standard())
            ?? PendingPaymentStore(fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("pending-payment.json"))
        _payments = StateObject(wrappedValue: PaymentCoordinator(gateway: client, store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model, payments: payments)
                .monitorWithMsr("Root")
                .onOpenURL { url in
                    Task { await payments.handleBankReturn(url) }
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        Task { await payments.appDidBecomeActive() }
                    }
                }
        }
    }
}
