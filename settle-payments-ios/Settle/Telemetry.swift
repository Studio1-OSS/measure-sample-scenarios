import Foundation
import Measure
import SettleKit

/// Shortcuts for views: screen views and bug reports, through the policy.
@MainActor
enum Telemetry {
    /// Set once at launch by `SettleApp`.
    static var diagnostics: Diagnostics?

    static var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Records a screen view in the session timeline. Tabs and sheets don't
    /// go through a UIKit navigation controller, so we report them ourselves.
    static func screen(_ name: String) {
        diagnostics?.telemetry.trackScreenView(name)
    }

    /// Opens Measure's bug report screen, if the customer allows diagnostics.
    /// The report carries the session timeline and a screenshot with all text
    /// masked. What the customer types in it is up to them, so the screen
    /// asks them to leave out card and account details.
    static func reportProblem(from source: String, billId: String? = nil) {
        guard let diagnostics, diagnostics.isOn else { return }
        var attributes: TelemetryAttributes = ["source": .string(source)]
        if let billId { attributes["bill_id"] = .string(billId) }
        let allowed = diagnostics.telemetry.filter(attributes).mapValues { value -> AttributeValue in
            if case .string(let s) = value { return .string(s) }
            return .string(value.description)
        }
        Measure.launchBugReport(takeScreenshot: true, attributes: allowed)
    }
}
