import Foundation

/// A payment the customer started but we have not seen finish.
///
/// Saved to disk before the app leaves for the bank, because iOS can end the
/// app while the customer is in Safari or their bank's app. Without it, the
/// relaunched app has no idea a payment is in flight and offers Pay again.
public struct PendingPayment: Codable, Equatable, Sendable {
    /// What the customer asked to pay, so a relaunched app can show it.
    public let request: PaymentRequest
    /// Reused for every attempt on this bill until the gateway gives a final
    /// answer, so a retry can never create a second payment.
    public let idempotencyKey: String
    /// `Measure.getCurrentTime()` when the customer tapped Pay, used to
    /// backdate the checkout span if the app is relaunched mid-payment.
    public let startedAt: Int64
    public var paymentId: String?

    /// True once the gateway has created the payment. From then on the
    /// customer may have approved it at the bank, so it must never be paid again.
    public var reachedGateway: Bool { paymentId != nil }

    public init(request: PaymentRequest, idempotencyKey: String, startedAt: Int64, paymentId: String? = nil) {
        self.request = request
        self.idempotencyKey = idempotencyKey
        self.startedAt = startedAt
        self.paymentId = paymentId
    }
}

public final class PendingPaymentStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Stores the file in Application Support, which iOS keeps across launches
    /// and does not purge under storage pressure the way it does Caches.
    public static func standard() throws -> PendingPaymentStore {
        let dir = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        return PendingPaymentStore(fileURL: dir.appendingPathComponent("pending-payment.json"))
    }

    public func load() -> PendingPayment? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(PendingPayment.self, from: data)
    }

    public func save(_ pending: PendingPayment) throws {
        lock.lock(); defer { lock.unlock() }
        try JSONEncoder().encode(pending).write(to: fileURL, options: .atomic)
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL)
    }
}
