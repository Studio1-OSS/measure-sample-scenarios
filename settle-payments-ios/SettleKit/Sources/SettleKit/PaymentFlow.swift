import Foundation

/// Opens the bank's page. The app uses UIApplication; tests approve or
/// decline over HTTP.
public protocol BankOpener: AnyObject {
    @MainActor func open(_ url: URL) async
}

/// Runs the netbanking flow: create a payment, send the customer to the bank,
/// and confirm the result when the bank redirects back to settle://.
///
/// Traced as one `checkout.pay` span per payment, with child spans
/// `payment.create`, `payment.bank_handoff` and `payment.confirm`.
///
/// 2.4.1 fixed three ways 2.4.0 told customers a payment failed when it had
/// not, which led them to pay twice:
/// 1. The payment in progress was kept only in memory. If iOS ended the app
///    while the customer was at the bank, the redirect was ignored. It is now
///    saved to disk with `PendingPaymentStore`.
/// 2. One status check with a 5 second timeout decided the result, but banks
///    often take longer to settle. `PaymentConfirmer` polls for ~45s and
///    "still processing" is its own state, never a failure.
/// 3. Retry generated a new idempotency key, so the gateway created a second
///    payment. The key is now kept until the payment has a final status.
///
/// 2.5.0 moved this flow out of the app into SettleKit, unchanged, so it runs
/// in tests, including the privacy audit of everything it sends.
@MainActor
public final class PaymentFlow {
    public enum State: Equatable, Sendable {
        case ready
        case creating
        case atBank
        case confirming
        case stillProcessing
        case succeeded(Payment)
        case failed(String)
    }

    public private(set) var state: State = .ready { didSet { onChange?() } }
    /// The payment the customer started and hasn't seen finish, for the
    /// banner on Home. Read from disk, so it survives a relaunch.
    public private(set) var inFlight: PaymentRequest? { didSet { onChange?() } }
    public var onChange: (@MainActor () -> Void)?

    private let gateway: PaymentGateway
    private let confirmer: PaymentConfirmer
    private let store: PendingPaymentStore
    private let telemetry: TelemetrySink
    private let bank: BankOpener
    private let redirectGrace: TimeInterval
    private var lastRequest: PaymentRequest?
    private var checkoutSpan: TelemetrySpan?
    private var bankSpan: TelemetrySpan?

    public init(
        gateway: PaymentGateway,
        store: PendingPaymentStore,
        telemetry: TelemetrySink,
        bank: BankOpener,
        confirmer: PaymentConfirmer? = nil,
        redirectGrace: TimeInterval = 1
    ) {
        self.gateway = gateway
        self.confirmer = confirmer ?? PaymentConfirmer(gateway: gateway)
        self.store = store
        self.telemetry = telemetry
        self.bank = bank
        self.redirectGrace = redirectGrace
        syncInFlight()
    }

    /// True while a new payment can be started.
    public var canStart: Bool {
        switch state {
        case .ready, .failed: return store.load()?.reachedGateway != true
        default: return false
        }
    }

    public func pay(_ request: PaymentRequest) async {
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
            startedAt: telemetry.now()
        )
        try? store.save(pending)

        let checkout = telemetry.startSpan("checkout.pay", parent: nil, startedAt: pending.startedAt)
        checkout.setAttribute("method", .string("netbanking"))
        checkout.setAttribute("bank_id", .string(request.bankId))
        checkout.setAttribute("amount_choice", .string(request.amountChoice.rawValue))
        checkoutSpan = checkout

        let create = telemetry.startSpan("payment.create", parent: checkout)
        do {
            let payment = try await gateway.createPayment(
                request,
                idempotencyKey: pending.idempotencyKey,
                headers: create.traceHeaders
            )
            create.end(ok: true)
            pending.paymentId = payment.id
            try? store.save(pending)
            syncInFlight()

            guard payment.status == .requiresAction else {
                // The gateway replayed an earlier request with the same key.
                await confirm(pending, via: "idempotent_replay")
                return
            }
            checkout.setCheckpoint("bank_opened")
            bankSpan = telemetry.startSpan("payment.bank_handoff", parent: checkout)
            state = .atBank
            await bank.open(payment.actionUrl)
        } catch {
            create.end(ok: false)
            // The category and status code, never the error's message: the
            // gateway's messages can quote the customer's name and email.
            telemetry.trackError(ErrorCategory.of(error), ["step": .string("create")].merging(ErrorCategory.details(of: error)) { a, _ in a })
            finish(.failed("We couldn't reach your bank. You have not been charged. Try again."), serverStatus: nil)
        }
    }

    /// Pays the same bill, amount and bank again after a failure. Reuses the
    /// idempotency key if the gateway never answered the first time.
    public func retry() async {
        guard let lastRequest else { return }
        await pay(lastRequest)
    }

    /// The customer asked where their payment is.
    public func checkStatus() async {
        await resumePendingPayment(via: "manual_check")
    }

    /// Back to the pay form, after a receipt or a failure. A payment that is
    /// still with the bank keeps its state.
    public func reset() {
        switch state {
        case .ready, .failed, .succeeded: state = .ready
        default: break
        }
    }

    /// Called when the bank redirects to settle://payment-return?payment_id=…
    /// This may be the first thing a relaunched app does.
    public func handleBankReturn(_ url: URL) async {
        guard url.host == "payment-return",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "payment_id" })?.value
        else { return }

        guard let pending = store.load(), pending.paymentId == id else {
            // The URL comes from outside the app. Only pass the ID on if it
            // looks like one of ours.
            let looksLikeOurs = id.hasPrefix("pay_") && TelemetryPolicy.isIdentifier(id)
            telemetry.logWarning("ignoring_bank_return", looksLikeOurs ? ["payment_id": .string(id)] : [:])
            return
        }
        await confirm(pending, via: "redirect")
    }

    /// Called when the app becomes active, including at launch.
    public func appDidBecomeActive() async {
        guard store.load()?.reachedGateway == true else { return }
        if state == .atBank, redirectGrace > 0 {
            // The bank's redirect usually arrives right after we become
            // active. Give it a moment before checking on our own.
            try? await Task.sleep(nanoseconds: UInt64(redirectGrace * 1_000_000_000))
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

        let checkout: TelemetrySpan
        if let checkoutSpan {
            checkout = checkoutSpan
        } else {
            // The app was relaunched mid-payment and the original span ended
            // with the old process, or an earlier check ended it with "still
            // processing". Start it again from the saved tap time so the trace
            // shows the full wait the customer had.
            checkout = telemetry.startSpan("checkout.pay", parent: nil, startedAt: pending.startedAt)
            checkout.setAttribute("method", .string("netbanking"))
            checkout.setAttribute("bank_id", .string(pending.request.bankId))
            checkout.setAttribute("amount_choice", .string(pending.request.amountChoice.rawValue))
            // returned_via says why: "relaunch", or "redirect" if the bank's
            // redirect was what launched the app.
            checkout.setAttribute("resumed_from_saved_payment", .bool(true))
            checkoutSpan = checkout
        }
        bankSpan?.end(ok: true)
        bankSpan = nil
        checkout.setCheckpoint("app_returned")
        checkout.setAttribute("returned_via", .string(via))

        let span = telemetry.startSpan("payment.confirm", parent: checkout)
        let result: PaymentConfirmer.Result
        do {
            result = try await confirmer.confirm(paymentId: paymentId, headers: span.traceHeaders)
        } catch {
            span.end(ok: false)
            finish(.stillProcessing, serverStatus: nil)
            return
        }
        span.setAttribute("polls", .int(result.polls))
        span.setAttribute("poll_errors", .int(result.errors))
        span.setAttribute("last_server_status", .string(result.status?.rawValue ?? "unknown"))

        switch result.payment {
        case let payment? where payment.status == .succeeded:
            span.end(ok: true)
            store.clear()
            finish(.succeeded(payment), serverStatus: payment.status)
        case let payment? where payment.status == .failed:
            // The confirm worked; the bank said no.
            span.end(ok: true)
            store.clear()
            finish(.failed("Your bank declined the payment. You have not been charged."), serverStatus: payment.status)
        default:
            // Not a failure: keep the pending payment and its key.
            span.end(ok: false)
            finish(.stillProcessing, serverStatus: result.status)
        }
    }

    private func syncInFlight() {
        let pending = store.load()
        let next = pending?.reachedGateway == true ? pending?.request : nil
        if next != inFlight { inFlight = next }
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
        telemetry.trackEvent("payment_result_shown", [
            "result": .string(shown),
            "server_status": .string(serverStatus?.rawValue ?? "unknown"),
        ])
        checkoutSpan?.setAttribute("result", .string(shown))
        checkoutSpan?.end(ok: shown == "succeeded")
        checkoutSpan = nil
        bankSpan = nil
    }
}
