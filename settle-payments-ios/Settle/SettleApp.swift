import Measure
import SettleKit
import SwiftUI

@main
struct SettleApp: App {
    @StateObject private var diagnostics: Diagnostics
    @StateObject private var model: AppModel
    @StateObject private var payments: PaymentCoordinator
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        // Initialize Measure first, but don't start it: nothing is collected
        // until the customer agrees (see Diagnostics).
        Measure.initialize(
            with: ClientInfo(
                apiKey: info["MeasureApiKey"] as? String ?? "",
                apiUrl: info["MeasureApiUrl"] as? String ?? ""
            ),
            config: Self.measureConfig
        )
        let diagnostics = Diagnostics(
            store: ConsentStore(storage: UserDefaults.standard),
            customerRef: "cust_7f3a91",
            dataRegion: info["MeasureDataRegion"] as? String ?? "Your Measure server",
            retention: info["MeasureRetention"] as? String ?? "As set on the Measure server"
        )
        Telemetry.diagnostics = diagnostics
        _diagnostics = StateObject(wrappedValue: diagnostics)

        let gatewayURL = URL(string: info["SettleGatewayUrl"] as? String ?? "")
            ?? URL(string: "http://localhost:4242")!
        let client = SettleClient(baseURL: gatewayURL, sessionToken: "demo-session-7f3a91")
        _model = StateObject(wrappedValue: AppModel(service: client, gatewayURL: gatewayURL, telemetry: diagnostics.telemetry))
        // Saved to disk, so a payment survives iOS ending the app while the
        // customer is at their bank.
        let store = (try? PendingPaymentStore.standard())
            ?? PendingPaymentStore(fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("pending-payment.json"))
        _payments = StateObject(wrappedValue: PaymentCoordinator(gateway: client, store: store, telemetry: diagnostics.telemetry))
    }

    /// Measure's settings for a payments app. Most of these are Measure's
    /// defaults already; they're spelled out so a reviewer can see them, and
    /// so an SDK update can't change them quietly.
    ///
    /// These are the starting values. Settings changed on the Measure
    /// dashboard replace them, so the rules that must never change live in
    /// the app's own TelemetryPolicy as well.
    static let measureConfig = BaseMeasureConfig(
        // Nothing is collected until the customer agrees.
        autoStart: false,
        // Never collect request or response bodies. Account and payment
        // responses contain the customer's name, phone and email.
        httpTrackRequestForUrls: [],
        httpTrackResponseForUrls: [],
        // Measure's default blocked headers, plus Settle's session header.
        // Setting this list replaces the defaults, so they're repeated here.
        httpBlockedHeaders: ["Authorization", "Cookie", "Set-Cookie", "Proxy-Authorization",
                             "WWW-Authenticate", "X-Api-Key", "X-Settle-Session"],
        // Mask all text, inputs, images and video in screenshots, on the phone.
        screenshotMaskLevel: .allTextAndMedia,
        // Don't collect the app's os_log output, and drop any log that looks
        // like it contains personal data.
        logAutocollectEnabled: false,
        logIgnorePatterns: PIIDetector.logIgnorePatterns
    )

    var body: some Scene {
        WindowGroup {
            RootView(model: model, payments: payments, diagnostics: diagnostics)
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
