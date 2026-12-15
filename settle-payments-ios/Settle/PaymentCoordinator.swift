import Combine
import Foundation
import Measure
import SettleKit
import UIKit

/// Runs the netbanking flow: create a payment, send the customer to the bank,
/// and confirm the result when the bank redirects back to settle://.
///
/// Traced in Measure as one `checkout.pay` span per Pay tap, with child spans
/// `payment.create`, `payment.bank_handoff` and `payment.confirm`.
@MainActor
final class PaymentCoordinator: ObservableObject {
    enum State: Equatable {
        case ready
        case creating
        case atBank
        case confirming
        case succeeded(Payment)
        case failed(String)
    }

    @Published private(set) var state: State = .ready
    /// The payment the customer started and hasn't seen finish, for the
    /// banner on Home.
    @Published private(set) var inFlight: PaymentRequest?

    private let gateway: PaymentGateway
    private var lastRequest: PaymentRequest?
    private var payment: Payment?
    private var checkoutSpan: (any Span)?
    private var bankSpan: (any Span)?

    init(gateway: PaymentGateway) {
        self.gateway = gateway
    }

    /// True while a new payment can be started.
    var canStart: Bool {
        switch state {
        case .ready, .failed: return true
        default: return false
        }
    }

    func pay(_ request: PaymentRequest) async {
        guard canStart else { return }
        lastRequest = request
        inFlight = request
        state = .creating

        let checkout = Measure.startSpan(name: "checkout.pay")
        checkout.setAttribute("method", value: "netbanking")
        checkout.setAttribute("bank_id", value: request.bankId)
        checkout.setAttribute("amount_choice", value: request.amountChoice.rawValue)
        checkoutSpan = checkout

        let create = Measure.startSpan(name: "payment.create").setParent(checkout)
        do {
            let payment = try await gateway.createPayment(
                request,
                idempotencyKey: UUID().uuidString,
                headers: Telemetry.traceHeaders(create)
            )
            create.setStatus(.ok).end()
            self.payment = payment

            checkout.setCheckpoint("bank_opened")
            bankSpan = Measure.startSpan(name: "payment.bank_handoff").setParent(checkout)
            state = .atBank
            _ = await UIApplication.shared.open(payment.actionUrl)
        } catch {
            create.setStatus(.error).end()
            Measure.trackError(error, attributes: ["step": .string("create")])
            finish(.failed("We couldn't reach your bank. Try again."), serverStatus: nil)
        }
    }

    /// Pays the same bill, amount and bank again after a failure.
    func retry() async {
        guard let lastRequest else { return }
        await pay(lastRequest)
    }

    /// Back to the pay form, after a receipt or a failure.
    func reset() {
        guard canStart || isSucceeded else { return }
        state = .ready
    }

    /// Called when the bank redirects to settle://payment-return?payment_id=…
    func handleBankReturn(_ url: URL) async {
        guard url.host == "payment-return",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "payment_id" })?.value
        else { return }

        guard let payment, payment.id == id else {
            Measure.logWarning("Ignoring bank return: no payment in progress",
                               attributes: ["payment_id": .string(id)])
            return
        }

        bankSpan?.setStatus(.ok).end()
        checkoutSpan?.setCheckpoint("app_returned")
        checkoutSpan?.setAttribute("returned_via", value: "redirect")
        state = .confirming

        let confirm = Measure.startSpan(name: "payment.confirm")
        if let checkoutSpan { confirm.setParent(checkoutSpan) }

        var latest: Payment?
        do {
            latest = try await gateway.fetchPayment(id: id, timeout: 5, headers: Telemetry.traceHeaders(confirm))
        } catch {
            Measure.trackError(error, attributes: ["step": .string("confirm")])
        }
        let serverStatus = latest?.status
        confirm.setAttribute("last_server_status", value: serverStatus?.rawValue ?? "unknown")

        if let latest, latest.status == .succeeded {
            confirm.setStatus(.ok).end()
            finish(.succeeded(latest), serverStatus: serverStatus)
        } else {
            confirm.setStatus(.error).end()
            finish(.failed("Payment failed. You have not been charged."), serverStatus: serverStatus)
        }
    }

    private var isSucceeded: Bool {
        if case .succeeded = state { return true }
        return false
    }

    private func finish(_ result: State, serverStatus: PaymentStatus?) {
        state = result
        inFlight = nil
        let shown: String
        switch result {
        case .succeeded: shown = "succeeded"
        default: shown = "failed"
        }
        // What the customer saw, next to what the gateway last said. When
        // these disagree, the customer is about to do something wrong.
        Measure.trackEvent(name: "payment_result_shown", attributes: [
            "result": .string(shown),
            "server_status": .string(serverStatus?.rawValue ?? "unknown"),
        ])
        checkoutSpan?.setAttribute("result", value: shown)
        checkoutSpan?.setStatus(shown == "succeeded" ? .ok : .error).end()
        checkoutSpan = nil
        bankSpan = nil
        if shown == "succeeded" { payment = nil }
    }
}
