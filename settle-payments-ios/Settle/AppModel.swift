import Combine
import Foundation
import SettleKit

/// Loads the customer's account for Home, Activity and Profile.
///
/// Traced as `home.load`, with one child span per request. The four requests
/// don't depend on each other, so they run in parallel.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var account: Account?
    @Published private(set) var transactions: [CardTransaction] = []
    @Published private(set) var payments: [Payment] = []
    @Published private(set) var banks: [Bank] = []
    @Published private(set) var loadError: String?
    @Published private(set) var isLoading = false

    let service: AccountService
    private let telemetry: TelemetrySink
    private var reportedExcess = false
    let gatewayURL: URL

    init(service: AccountService, gatewayURL: URL, telemetry: TelemetrySink) {
        self.service = service
        self.gatewayURL = gatewayURL
        self.telemetry = telemetry
    }

    func bank(id: String?) -> Bank? {
        banks.first { $0.id == id }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let span = telemetry.startSpan("home.load")
        span.setAttribute("first_load", .bool(account == nil))
        let service = service
        func child(_ name: String) -> (TelemetrySpan, [String: String]) {
            let child = telemetry.startSpan(name, parent: span)
            return (child, child.traceHeaders)
        }
        let (accountSpan, accountHeaders) = child("account.fetch")
        let (spendsSpan, spendsHeaders) = child("transactions.fetch")
        let (paymentsSpan, paymentsHeaders) = child("payments.fetch")
        let (banksSpan, banksHeaders) = child("banks.fetch")

        async let account = Self.traced(accountSpan) { try await service.account(headers: accountHeaders) }
        async let transactions = Self.traced(spendsSpan) { try await service.transactions(headers: spendsHeaders) }
        async let payments = Self.traced(paymentsSpan) { try await service.payments(headers: paymentsHeaders) }
        async let banks = Self.traced(banksSpan) { try await service.banks(headers: banksHeaders) }

        do {
            let loaded = try await (account, transactions, payments, banks)
            self.account = loaded.0
            self.transactions = loaded.1
            self.payments = loaded.2
            self.banks = loaded.3
            loadError = nil
            span.end(ok: true)
            noteExcessPayment(loaded.0.statement)
        } catch {
            telemetry.trackError(ErrorCategory.of(error), ["step": .string("home_load")].merging(ErrorCategory.details(of: error)) { a, _ in a })
            loadError = "We couldn't load your account. Pull down to try again."
            span.end(ok: false)
        }
    }

    /// Paying more than the bill is almost always a double payment. Customers
    /// rarely report it until the refund is late, so we record it the first
    /// time a session shows it. Without the amount: the event only needs to
    /// exist to be counted.
    private func noteExcessPayment(_ statement: Statement) {
        guard statement.excess > 0, !reportedExcess else { return }
        reportedExcess = true
        telemetry.trackEvent("excess_payment_seen", ["bill_id": .string(statement.id)])
    }

    nonisolated private static func traced<T: Sendable>(
        _ span: TelemetrySpan, _ work: @Sendable () async throws -> T
    ) async throws -> T {
        do {
            let value = try await work()
            span.end(ok: true)
            return value
        } catch {
            span.end(ok: false)
            throw error
        }
    }
}
