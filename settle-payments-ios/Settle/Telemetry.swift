import Foundation
import Measure

/// Small helpers around the Measure SDK, so every screen and report carries
/// the same attributes.
enum Telemetry {
    static var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Records a screen view in the session timeline. Tabs and sheets don't
    /// go through a UIKit navigation controller, so we report them ourselves.
    static func screen(_ name: String) {
        Measure.trackScreenView(name, attributes: ["app_version": .string(appVersion)])
    }

    /// The W3C traceparent header for a span, sent with every gateway request
    /// so a backend log line can be matched to the trace in Measure.
    static func traceHeaders(_ span: any Span) -> [String: String] {
        [Measure.getTraceParentHeaderKey(): Measure.getTraceParentHeaderValue(span: span)]
    }

    /// Opens Measure's bug report screen. The report carries the session
    /// timeline and a screenshot, with SwiftUI text masked by default.
    static func reportProblem(from source: String, extra: [String: String] = [:]) {
        var attributes: [String: AttributeValue] = ["source": .string(source)]
        for (key, value) in extra { attributes[key] = .string(value) }
        Measure.launchBugReport(takeScreenshot: true, attributes: attributes)
    }
}
