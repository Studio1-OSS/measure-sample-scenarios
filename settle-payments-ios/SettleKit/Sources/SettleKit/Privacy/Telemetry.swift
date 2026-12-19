import Foundation

/// A value Settle may attach to a span or event. No dates, no free-form
/// objects: just short strings, whole numbers and flags.
public enum TelemetryValue: Equatable, Sendable, CustomStringConvertible {
    case string(String)
    case int(Int)
    case bool(Bool)

    public var description: String {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .bool(let b): return String(b)
        }
    }
}

public typealias TelemetryAttributes = [String: TelemetryValue]

public protocol TelemetrySpan: AnyObject {
    func setAttribute(_ key: String, _ value: TelemetryValue)
    func setCheckpoint(_ name: String)
    func end(ok: Bool)
    /// The W3C traceparent header for requests made inside this span.
    var traceHeaders: [String: String] { get }
}

/// Where telemetry goes. The app implements this with the Measure SDK; tests
/// record into memory.
public protocol TelemetrySink: AnyObject {
    /// Milliseconds since 1970, from a clock that survives device clock changes.
    func now() -> Int64
    func startSpan(_ name: String, parent: TelemetrySpan?, startedAt: Int64?) -> TelemetrySpan
    func trackEvent(_ name: String, _ attributes: TelemetryAttributes)
    func trackScreenView(_ name: String)
    /// An error, reduced to its category. The error's message never gets here.
    func trackError(_ category: ErrorCategory, _ attributes: TelemetryAttributes)
    /// A fixed log message from the policy's list, never a formatted string.
    func logWarning(_ message: String, _ attributes: TelemetryAttributes)
    func setUserId(_ id: String?)
}

public extension TelemetrySink {
    func startSpan(_ name: String, parent: TelemetrySpan? = nil) -> TelemetrySpan {
        startSpan(name, parent: parent, startedAt: nil)
    }
}

/// What kind of error happened, without what it said.
///
/// Error messages are where personal data leaks into monitoring: a gateway
/// that echoes the customer's name, a URL with a phone number in it, a
/// decoding error that quotes the response. Settle reports the category and
/// a status code, and keeps the message on the phone.
public enum ErrorCategory: String, CaseIterable, Sendable {
    case networkTimeout = "network_timeout"
    case networkOffline = "network_offline"
    case network = "network_other"
    case gatewayRejected = "gateway_4xx"
    case gatewayFailed = "gateway_5xx"
    case decoding
    case cancelled
    case unknown

    public static func of(_ error: Error) -> ErrorCategory {
        if error is CancellationError { return .cancelled }
        if let gateway = error as? GatewayError { return gateway.statusCode >= 500 ? .gatewayFailed : .gatewayRejected }
        if error is DecodingError { return .decoding }
        if let url = error as? URLError {
            switch url.code {
            case .timedOut: return .networkTimeout
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return .networkOffline
            case .cancelled: return .cancelled
            default: return .network
            }
        }
        return .unknown
    }

    /// Safe details to go with the category: the HTTP status and the
    /// gateway's error code, which are identifiers, not messages.
    public static func details(of error: Error) -> TelemetryAttributes {
        guard let gateway = error as? GatewayError else { return [:] }
        var details: TelemetryAttributes = ["http_status": .int(gateway.statusCode)]
        if let code = gateway.code { details["gateway_code"] = .string(code) }
        return details
    }
}
