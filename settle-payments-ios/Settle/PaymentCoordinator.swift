import Combine
import Foundation
import Measure
import SettleKit
import UIKit

/// Runs the netbanking flow: create a payment, send the customer to the bank,
/// and confirm the result when the bank redirects back to settle://.
///
/// Traced in Measure as one `checkout.pay` span per payment, with child spans
/// `payment.create`, `payment.bank_handoff` and `payment.confirm`.
///
/// 2.4.1 fixes three ways 2.4.0 told customers a payment failed when it had
/// not, which led them to pay twice:
/// 1. The payment in progress was kept only in memory. If iOS ended the app
///    while the customer was at the bank, the redirect was ignored. It is now
///    saved to disk with `PendingPaymentStore`.
/// 2. One status check with a 5 second timeout decided the result, but banks
///    often take longer to settle. `PaymentConfirmer` now polls for ~45s and
///    "still processing" is shown as its own state, never as a failure.
/// 3. Retry generated a new idempotency key, so the gateway created a second
///    payment. The key is now kept until the payment has a final status.
@MainActor
final class PaymentCoordinator: ObservableObject {
    enum State: Equatable {
        case ready
        case creating
        case atBank
        case confirming
        case stillProcessing
        case succeeded(Payment)
        case failed(String)
    }

    @Published private(set) var state: State = .ready
    /// The payment the customer started and hasn't seen finish, for the
    /// banner on Home. Read from disk, so it survives a relaunch.
    @Published private(set) var inFlight: PaymentRequest?

    private let gateway: PaymentGateway
    private let confirmer: PaymentConfirmer
    private let store: PendingPaymentStore
    private var lastRequest: PaymentRequest?
    private var checkoutSpan: (any Span)?
    private var bankSpan: (any Span)?

    init(gateway: PaymentGateway, store: PendingPaymentStore) {
        self.gateway = gateway
        self.confirmer = PaymentConfirmer(gateway: gateway)
        self.store = store
        syncInFlight()
    }

    /// True while a new payment can be started.
    var canStart: Bool {
        switch state {
        case .ready, .failed: return store.load()?.reachedGateway != true
        default: return false
        }
    }

    func pay(_ request: PaymentRequest) async {
        // A payment that reached the bank is never paid again. Check it instead.
        if store.load()?.reachedGateway == true {
            await resumePendingPayment(via: "pay_tapped")
            return
        }
        guard canStart else { return }
        lastRequest = request
        state = .creating

        // Keep the key from an earlier attempt at the same payment that never
        // got an answer, for example a create request that timed out after the
        // gateway got it.
        var pending = store.load().flatMap { $0.request == request ? $0 : nil } ?? PendingPayment(
            request: request,
            idempotencyKey: UUID().uuidString,
            startedAt: Measure.getCurrentTime()
        )
        try? store.save(pending)

        let checkout = Measure.startSpan(name: "checkout.pay", timestamp: pending.startedAt)
        checkout.setAttribute("method", value: "netbanking")
        checkout.setAttribute("bank_id", value: request.bankId)
        checkout.setAttribute("amount_choice", value: request.amountChoice.rawValue)
        checkoutSpan = checkout

        let create = Measure.startSpan(name: "payment.create").setParent(checkout)
        do {
            let payment = try await gateway.createPayment(
                request,
                idempotencyKey: pending.idempotencyKey,
                headers: Telemetry.traceHeaders(create)
            )
            create.setStatus(.ok).end()
            pending.paymentId = payment.id
            try? store.save(pending)
            syncInFlight()

            guard payment.status == .requiresAction else {
                // The gateway replayed an earlier request with the same key.
                await confirm(pending, via: "idempotent_replay")
                return
            }
            checkout.setCheckpoint("bank_opened")
            bankSpan = Measure.startSpan(name: "payment.bank_handoff").setParent(checkout)
            state = .atBank
            _ = await UIApplication.shared.open(payment.actionUrl)
        } catch {
            create.setStatus(.error).end()
            Measure.trackError(error, attributes: ["step": .string("create")])
            finish(.failed("We couldn't reach your bank. You have not been charged. Try again."), serverStatus: nil)
        }
    }

    /// Pays the same bill, amount and bank again after a failure. Reuses the
    /// idempotency key if the gateway never answered the first time.
    func retry() async {
        guard let lastRequest else { return }
        await pay(lastRequest)
    }

    /// The customer asked where their payment is.
    func checkStatus() async {
        await resumePendingPayment(via: "manual_check")
    }

    /// Back to the pay form, after a receipt or a failure. A payment that is
    /// still with the bank keeps its state.
    func reset() {
        switch state {
        case .ready, .failed, .succeeded: state = .ready
        default: break
        }
    }

    /// Called when the bank redirects to settle://payment-return?payment_id=…
    /// This may be the first thing a relaunched app does.
    func handleBankReturn(_ url: URL) async {
        guard url.host == "payment-return",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "payment_id" })?.value
        else { return }

        guard let pending = store.load(), pending.paymentId == id else {
            Measure.logWarning("Ignoring bank return: no payment in progress",
                               attributes: ["payment_id": .string(id)])
            return
        }
        await confirm(pending, via: "redirect")
    }

    /// Called when the app becomes active, including at launch.
    func appDidBecomeActive() async {
        guard store.load()?.reachedGateway == true else { return }
        if state == .atBank {
            // The bank's redirect usually arrives right after we become
            // active. Give it a moment before checking on our own.
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        await resumePendingPayment(via: checkoutSpan == nil ? "relaunch" : "foreground")
    }

    private func resumePendingPayment(via: String) async {
        guard let pending = store.load(), pending.reachedGateway else { return }
        await confirm(pending, via: via)
    }

    private func confirm(_ pending: PendingPayment, via: String) async {
        guard state != .confirming, let paymentId = pending.paymentId else { return }
        state = .confirming

        let checkout: any Span
        if let checkoutSpan {
            checkout = checkoutSpan
        } else {
            // The app was relaunched mid-payment and the original span ended
            // with the old process, or an earlier check ended it with "still
            // processing". Start it again from the saved tap time so the trace
            // shows the full wait the customer had.
            checkout = Measure.startSpan(name: "checkout.pay", timestamp: pending.startedAt)
            checkout.setAttribute("method", value: "netbanking")
            checkout.setAttribute("bank_id", value: pending.request.bankId)
            checkout.setAttribute("amount_choice", value: pending.request.amountChoice.rawValue)
            // returned_via says why: "relaunch", or "redirect" if the bank's
            // redirect was what launched the app.
            checkout.setAttribute("resumed_from_saved_payment", value: true)
            checkoutSpan = checkout
        }
        bankSpan?.setStatus(.ok).end()
        bankSpan = nil
        checkout.setCheckpoint("app_returned")
        checkout.setAttribute("returned_via", value: via)

        let span = Measure.startSpan(name: "payment.confirm").setParent(checkout)
        let result: PaymentConfirmer.Result
        do {
            result = try await confirmer.confirm(paymentId: paymentId, headers: Telemetry.traceHeaders(span))
        } catch {
            span.setStatus(.error).end()
            finish(.stillProcessing, serverStatus: nil)
            return
        }
        span.setAttribute("polls", value: result.polls)
        span.setAttribute("poll_errors", value: result.errors)
        span.setAttribute("last_server_status", value: result.status?.rawValue ?? "unknown")

        switch result.payment {
        case let payment? where payment.status == .succeeded:
            span.setStatus(.ok).end()
            store.clear()
            finish(.succeeded(payment), serverStatus: payment.status)
        case let payment? where payment.status == .failed:
            // The confirm worked; the bank said no.
            span.setStatus(.ok).end()
            store.clear()
            finish(.failed("Your bank declined the payment. You have not been charged."),
                   serverStatus: payment.status)
        default:
            // Not a failure: keep the pending payment and its key.
            span.setStatus(.error).end()
            finish(.stillProcessing, serverStatus: result.status)
        }
    }

    private func syncInFlight() {
        let pending = store.load()
        inFlight = pending?.reachedGateway == true ? pending?.request : nil
    }

    private func finish(_ result: State, serverStatus: PaymentStatus?) {
        state = result
        syncInFlight()
        let shown: String
        switch result {
        case .succeeded: shown = "succeeded"
        case .stillProcessing: shown = "still_processing"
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
    }
}
