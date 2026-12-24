import Combine
import Foundation
import Measure
import SettleKit

/// The customer's diagnostics choice, and the one place that starts and stops
/// Measure.
///
/// Measure is initialized with `autoStart: false`, so nothing is collected
/// until the customer agrees. Saying no later stops it at once and clears the
/// customer reference from the SDK.
@MainActor
final class Diagnostics: ObservableObject {
    @Published private(set) var consent: DiagnosticsConsent
    /// Everything the app sends goes through this. Off without consent.
    let telemetry: PrivateTelemetry
    /// Where the Measure server keeps the data, and for how long, shown on
    /// the Privacy screen. Both are set on your Measure server.
    let dataRegion: String
    let retention: String

    private let store: ConsentStore
    /// An internal customer reference, not a phone number or email, so
    /// support can find a customer's sessions when they write in.
    private let customerRef: String

    init(store: ConsentStore, customerRef: String, dataRegion: String, retention: String) {
        self.store = store
        self.customerRef = customerRef
        self.dataRegion = dataRegion
        self.retention = retention
        let consent = store.current
        self.consent = consent
        telemetry = PrivateTelemetry(sink: MeasureTelemetrySink(), enabled: consent.allowsDiagnostics) { violation in
            // A name or value that isn't in TelemetryPolicy. Debug builds stop
            // here so it gets fixed before release; release builds drop it.
            assertionFailure("Telemetry policy: \(violation)")
        }
        if consent.allowsDiagnostics { startCollecting() }
    }

    var needsNotice: Bool { consent.needsNotice }
    var isOn: Bool { consent.allowsDiagnostics }

    func allow() {
        consent = store.grant()
        telemetry.enabled = true
        startCollecting()
    }

    func decline() {
        consent = store.decline()
        telemetry.enabled = false
        Measure.clearUserId()
        Measure.stop()
    }

    private func startCollecting() {
        Measure.start()
        telemetry.setUserId(customerRef)
        // Shake anywhere to report a problem, with the session attached.
        Measure.onShake { Task { @MainActor in Telemetry.reportProblem(from: "shake") } }
    }
}
