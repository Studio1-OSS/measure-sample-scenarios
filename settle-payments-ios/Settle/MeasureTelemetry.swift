import Foundation
import Measure
import SettleKit

/// Sends Settle's telemetry to Measure. Only ever used behind
/// `PrivateTelemetry`, which decides what may reach it.
final class MeasureTelemetrySink: TelemetrySink {
    private final class MeasureSpan: TelemetrySpan {
        let span: any Span
        init(_ span: any Span) { self.span = span }

        func setAttribute(_ key: String, _ value: TelemetryValue) {
            switch value {
            case .string(let s): span.setAttribute(key, value: s)
            case .int(let i): span.setAttribute(key, value: i)
            case .bool(let b): span.setAttribute(key, value: b)
            }
        }

        func setCheckpoint(_ name: String) { span.setCheckpoint(name) }

        func end(ok: Bool) { span.setStatus(ok ? .ok : .error).end() }

        var traceHeaders: [String: String] {
            [Measure.getTraceParentHeaderKey(): Measure.getTraceParentHeaderValue(span: span)]
        }
    }

    func now() -> Int64 { Measure.getCurrentTime() }

    func startSpan(_ name: String, parent: TelemetrySpan?, startedAt: Int64?) -> TelemetrySpan {
        let span = startedAt.map { Measure.startSpan(name: name, timestamp: $0) } ?? Measure.startSpan(name: name)
        if let parent = parent as? MeasureSpan { span.setParent(parent.span) }
        return MeasureSpan(span)
    }

    func trackEvent(_ name: String, _ attributes: TelemetryAttributes) {
        Measure.trackEvent(name: name, attributes: attributes.measure)
    }

    func trackScreenView(_ name: String) {
        let none: [String: AttributeValue]? = nil
        Measure.trackScreenView(name, attributes: none)
    }

    func trackError(_ category: ErrorCategory, _ attributes: TelemetryAttributes) {
        // Measure groups errors by type and description. Both are the
        // category here, never the original error's message.
        var attributes = attributes.measure
        attributes["error_category"] = .string(category.rawValue)
        Measure.trackError(CategorizedError(category: category), attributes: attributes)
    }

    func logWarning(_ message: String, _ attributes: TelemetryAttributes) {
        Measure.logWarning(message, attributes: attributes.measure)
    }

    func setUserId(_ id: String?) {
        if let id { Measure.setUserId(id) } else { Measure.clearUserId() }
    }
}

/// What Measure sees instead of the original error.
struct CategorizedError: Error, CustomStringConvertible, LocalizedError {
    let category: ErrorCategory
    var description: String { "SettleError.\(category.rawValue)" }
    var errorDescription: String? { description }
}

private extension Dictionary where Key == String, Value == TelemetryValue {
    var measure: [String: AttributeValue] {
        mapValues { value in
            switch value {
            case .string(let s): return .string(s)
            case .int(let i): return .int(i)
            case .bool(let b): return .boolean(b)
            }
        }
    }
}
