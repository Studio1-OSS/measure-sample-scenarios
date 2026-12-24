import Foundation

/// Sits between the app and Measure, and lets through only what the policy
/// allows, and nothing at all without the customer's consent.
///
/// A dropped name or value is reported to `onViolation`. Debug builds and
/// tests fail on it, so a new attribute can't be shipped without being added
/// to the policy first. Release builds drop it quietly.
public final class PrivateTelemetry: TelemetrySink, @unchecked Sendable {
    private let sink: TelemetrySink
    private let policy: TelemetryPolicy
    private let onViolation: (TelemetryViolation) -> Void
    private let lock = NSLock()
    private var _enabled: Bool

    public init(
        sink: TelemetrySink,
        policy: TelemetryPolicy = .settle,
        enabled: Bool,
        onViolation: @escaping (TelemetryViolation) -> Void
    ) {
        self.sink = sink
        self.policy = policy
        self._enabled = enabled
        self.onViolation = onViolation
    }

    /// Whether the customer has agreed to share diagnostics.
    public var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _enabled }
        set { lock.lock(); _enabled = newValue; lock.unlock() }
    }

    public func now() -> Int64 { sink.now() }

    public func startSpan(_ name: String, parent: TelemetrySpan?, startedAt: Int64?) -> TelemetrySpan {
        guard enabled else { return DroppedSpan() }
        guard policy.spans.contains(name) else {
            onViolation(.unknownSpan(name))
            return DroppedSpan()
        }
        let innerParent = (parent as? PolicySpan)?.inner
        return PolicySpan(sink.startSpan(name, parent: innerParent, startedAt: startedAt), owner: self)
    }

    public func trackEvent(_ name: String, _ attributes: TelemetryAttributes) {
        guard enabled else { return }
        guard policy.events.contains(name) else { return onViolation(.unknownEvent(name)) }
        sink.trackEvent(name, filter(attributes))
    }

    public func trackScreenView(_ name: String) {
        guard enabled else { return }
        guard policy.screens.contains(name) else { return onViolation(.unknownScreen(name)) }
        sink.trackScreenView(name)
    }

    public func trackError(_ category: ErrorCategory, _ attributes: TelemetryAttributes) {
        guard enabled else { return }
        sink.trackError(category, filter(attributes))
    }

    public func logWarning(_ message: String, _ attributes: TelemetryAttributes) {
        guard enabled else { return }
        guard policy.logMessages.contains(message) else { return onViolation(.unknownLogMessage(message)) }
        sink.logWarning(message, filter(attributes))
    }

    public func setUserId(_ id: String?) {
        guard let id else { return sink.setUserId(nil) }
        guard enabled else { return }
        if let pii = PIIDetector.find(in: id).first { return onViolation(.personalData(key: "user_id", kind: pii.kind)) }
        guard TelemetryPolicy.isIdentifier(id) else { return onViolation(.invalidValue(key: "user_id")) }
        sink.setUserId(id)
    }

    /// The attributes the policy allows, for APIs outside this wrapper such as bug reports.
    public func filter(_ attributes: TelemetryAttributes) -> TelemetryAttributes {
        var safe: TelemetryAttributes = [:]
        for (key, value) in attributes {
            if let violation = policy.check(key, value) {
                onViolation(violation)
            } else {
                safe[key] = value
            }
        }
        return safe
    }

    fileprivate func allows(_ key: String, _ value: TelemetryValue) -> Bool {
        if let violation = policy.check(key, value) {
            onViolation(violation)
            return false
        }
        return true
    }
}

private final class PolicySpan: TelemetrySpan {
    let inner: TelemetrySpan
    private weak var owner: PrivateTelemetry?

    init(_ inner: TelemetrySpan, owner: PrivateTelemetry) {
        self.inner = inner
        self.owner = owner
    }

    func setAttribute(_ key: String, _ value: TelemetryValue) {
        if owner?.allows(key, value) == true { inner.setAttribute(key, value) }
    }

    func setCheckpoint(_ name: String) {
        if TelemetryPolicy.isIdentifier(name) { inner.setCheckpoint(name) }
    }

    func end(ok: Bool) { inner.end(ok: ok) }

    var traceHeaders: [String: String] { inner.traceHeaders }
}

/// A span that records nothing: telemetry is off, or the name isn't allowed.
public final class DroppedSpan: TelemetrySpan {
    public init() {}
    public func setAttribute(_ key: String, _ value: TelemetryValue) {}
    public func setCheckpoint(_ name: String) {}
    public func end(ok: Bool) {}
    public var traceHeaders: [String: String] { [:] }
}
