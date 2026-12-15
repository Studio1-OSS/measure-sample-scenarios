import Combine
import Foundation
import Measure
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
    private var reportedExcess = false
    let gatewayURL: URL

    init(service: AccountService, gatewayURL: URL) {
        self.service = service
        self.gatewayURL = gatewayURL
    }

    func bank(id: String?) -> Bank? {
        banks.first { $0.id == id }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let span = Measure.startSpan(name: "home.load")
        span.setAttribute("first_load", value: account == nil)
        let service = service
        func child(_ name: String) -> (any Span, [String: String]) {
            let child = Measure.startSpan(name: name).setParent(span)
            return (child, Telemetry.traceHeaders(child))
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
            span.setStatus(.ok)
            noteExcessPayment(loaded.0.statement)
        } catch {
            Measure.trackError(error, attributes: ["step": .string("home_load")])
            loadError = "We couldn't load your account. Pull down to try again."
            span.setStatus(.error)
        }
        span.end()
    }

    /// Paying more than the bill is almost always a double payment. Customers
    /// rarely report it until the refund is late, so we record it the first
    /// time a session shows it.
    private func noteExcessPayment(_ statement: Statement) {
        guard statement.excess > 0, !reportedExcess else { return }
        reportedExcess = true
        Measure.trackEvent(name: "excess_payment_seen", attributes: [
            "bill_id": .string(statement.id),
            "excess_paise": .int(statement.excess),
        ])
    }

    nonisolated private static func traced<T: Sendable>(
        _ span: any Span, _ work: @Sendable () async throws -> T
    ) async throws -> T {
        do {
            let value = try await work()
            span.setStatus(.ok).end()
            return value
        } catch {
            span.setStatus(.error).end()
            throw error
        }
    }
}
