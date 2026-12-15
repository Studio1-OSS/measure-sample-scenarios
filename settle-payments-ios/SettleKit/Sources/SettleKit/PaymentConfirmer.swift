import Foundation

/// Polls the gateway until a payment reaches a final status.
///
/// Banks confirm asynchronously. At month end, settlement can take several
/// seconds after the customer approves. One status check right after the
/// redirect usually sees `processing`, and must not be read as a failure.
public struct PaymentConfirmer: Sendable {
    public struct Result: Equatable, Sendable {
        /// The payment as the gateway last reported it, or nil if no poll succeeded.
        public let payment: Payment?
        public let polls: Int
        public let errors: Int

        /// Last status the gateway reported, or nil if no poll succeeded.
        public var status: PaymentStatus? { payment?.status }
    }

    /// Wait before each poll after the first. About 45 seconds in total.
    public var delays: [TimeInterval] = [1, 2, 3, 5, 8, 8, 8, 10]
    public var requestTimeout: TimeInterval = 10

    private let gateway: PaymentGateway
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    public init(
        gateway: PaymentGateway,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.gateway = gateway
        self.sleep = sleep
    }

    /// Returns as soon as the payment is final, or after the last poll with
    /// the status still `processing` (or unknown, if every poll failed).
    public func confirm(
        paymentId: String,
        headers: [String: String] = [:],
        onPoll: @Sendable (Int, PaymentStatus?) -> Void = { _, _ in }
    ) async throws -> Result {
        var payment: Payment?
        var errors = 0
        for poll in 0...delays.count {
            if poll > 0 { try await sleep(delays[poll - 1]) }
            do {
                payment = try await gateway.fetchPayment(id: paymentId, timeout: requestTimeout, headers: headers)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A timeout or a dropped connection says nothing about the
                // payment. Keep polling.
                errors += 1
            }
            onPoll(poll + 1, payment?.status)
            if payment?.status.isFinal == true {
                return Result(payment: payment, polls: poll + 1, errors: errors)
            }
        }
        return Result(payment: payment, polls: delays.count + 1, errors: errors)
    }
}
