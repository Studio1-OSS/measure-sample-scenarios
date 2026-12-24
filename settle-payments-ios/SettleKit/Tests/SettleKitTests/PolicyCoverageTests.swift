import Foundation
import XCTest
@testable import SettleKit

/// Fails when code sends a span, event, screen or log message that isn't in
/// TelemetryPolicy, so the policy and the code can't drift apart. Debug builds
/// of the app would stop on it anyway; this catches it in CI first.
final class PolicyCoverageTests: XCTestCase {
    private var sources: [String] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var files: [String] = []
        for dir in ["Settle", "SettleKit/Sources"] {
            let enumerator = FileManager.default.enumerator(at: root.appendingPathComponent(dir), includingPropertiesForKeys: nil)
            while let url = enumerator?.nextObject() as? URL {
                guard url.pathExtension == "swift" else { continue }
                files.append((try? String(contentsOf: url, encoding: .utf8)) ?? "")
            }
        }
        return files
    }

    private func names(_ pattern: String) -> Set<String> {
        let regex = try! NSRegularExpression(pattern: pattern)
        var found = Set<String>()
        for text in sources {
            let ns = text as NSString
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                found.insert(ns.substring(with: m.range(at: 1)))
            }
        }
        return found
    }

    func testEveryNameInTheCodeIsInThePolicy() {
        let policy = TelemetryPolicy.settle
        let spans = names(#"startSpan\("([^"]+)""#)
        let events = names(#"trackEvent\("([^"]+)""#)
        let screens = names(#"Telemetry\.screen\("([^"]+)""#).union(["Home", "Activity", "Profile"]) // the tab names
        let logs = names(#"logWarning\("([^"]+)""#)

        XCTAssertFalse(spans.isEmpty)
        XCTAssertEqual(spans.subtracting(policy.spans), [], "spans missing from the policy")
        XCTAssertEqual(events.subtracting(policy.events), [], "events missing from the policy")
        XCTAssertEqual(screens.subtracting(policy.screens), [], "screens missing from the policy")
        XCTAssertEqual(logs.subtracting(policy.logMessages), [], "log messages missing from the policy")
    }

    func testTheAppTalksToMeasureOnlyThroughThePolicy() {
        // Direct SDK calls are allowed only where the policy is applied, or
        // for things that carry no app data.
        let allowed: Set<String> = ["MeasureTelemetry.swift", "Diagnostics.swift", "Telemetry.swift", "SettleApp.swift"]
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let enumerator = FileManager.default.enumerator(at: root.appendingPathComponent("Settle"), includingPropertiesForKeys: nil)
        var offenders: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let calls = ["Measure.trackEvent", "Measure.trackError", "Measure.startSpan", "Measure.log", "Measure.setUserId", "Measure.trackScreenView"]
            let callsSDK = calls.contains { text.contains($0) }
            if !allowed.contains(url.lastPathComponent) && callsSDK {
                offenders.append(url.lastPathComponent)
            }
        }
        XCTAssertEqual(offenders, [], "these files call the Measure SDK directly")
    }
}
