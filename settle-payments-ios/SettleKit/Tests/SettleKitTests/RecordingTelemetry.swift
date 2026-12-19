import Foundation
import XCTest
@testable import SettleKit

/// Records everything that would have reached Measure, in memory.
final class RecordingTelemetry: TelemetrySink, @unchecked Sendable {
    final class Span: TelemetrySpan {
        let name: String
        let parent: String?
        let startedAt: Int64?
        var attributes: TelemetryAttributes = [:]
        var checkpoints: [String] = []
        var ok: Bool?
        init(name: String, parent: String?, startedAt: Int64?) {
            self.name = name
            self.parent = parent
            self.startedAt = startedAt
        }
        func setAttribute(_ key: String, _ value: TelemetryValue) { attributes[key] = value }
        func setCheckpoint(_ name: String) { checkpoints.append(name) }
        func end(ok: Bool) { self.ok = ok }
        var traceHeaders: [String: String] { ["traceparent": "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01"] }
    }

    private(set) var spans: [Span] = []
    private(set) var events: [(String, TelemetryAttributes)] = []
    private(set) var screens: [String] = []
    private(set) var errors: [(ErrorCategory, TelemetryAttributes)] = []
    private(set) var logs: [(String, TelemetryAttributes)] = []
    private(set) var userIds: [String?] = []
    var clock: Int64 = 1_797_000_000_000

    func now() -> Int64 { clock }

    func startSpan(_ name: String, parent: TelemetrySpan?, startedAt: Int64?) -> TelemetrySpan {
        let span = Span(name: name, parent: (parent as? Span)?.name, startedAt: startedAt)
        spans.append(span)
        return span
    }
    func trackEvent(_ name: String, _ attributes: TelemetryAttributes) { events.append((name, attributes)) }
    func trackScreenView(_ name: String) { screens.append(name) }
    func trackError(_ category: ErrorCategory, _ attributes: TelemetryAttributes) { errors.append((category, attributes)) }
    func logWarning(_ message: String, _ attributes: TelemetryAttributes) { logs.append((message, attributes)) }
    func setUserId(_ id: String?) { userIds.append(id) }

    func spans(named name: String) -> [Span] { spans.filter { $0.name == name } }

    /// Every string that would have left the phone.
    var everythingSent: [String] {
        var out: [String] = []
        for s in spans { out.append(s.name); out += s.checkpoints; out += s.attributes.flatMap { [$0.key, $0.value.description] } }
        for (n, a) in events { out.append(n); out += a.flatMap { [$0.key, $0.value.description] } }
        for (c, a) in errors { out.append(c.rawValue); out += a.flatMap { [$0.key, $0.value.description] } }
        for (m, a) in logs { out.append(m); out += a.flatMap { [$0.key, $0.value.description] } }
        out += screens
        out += userIds.compactMap { $0 }
        return out
    }

    /// The privacy audit: fails the test if anything sent contains personal data.
    func assertNoPersonalData(file: StaticString = #filePath, line: UInt = #line) {
        for text in everythingSent {
            let found = PIIDetector.find(in: text)
            XCTAssertTrue(found.isEmpty, "personal data sent to telemetry: \(found.map(\.kind.rawValue)) in \"\(PIIDetector.redact(text))\"", file: file, line: line)
        }
    }
}

/// Wraps a recorder in the app's policy, and fails the test on any violation.
func privateTelemetry(_ recorder: RecordingTelemetry, enabled: Bool = true, file: StaticString = #filePath, line: UInt = #line) -> PrivateTelemetry {
    PrivateTelemetry(sink: recorder, enabled: enabled) { violation in
        XCTFail("telemetry policy violation: \(violation)", file: file, line: line)
    }
}
