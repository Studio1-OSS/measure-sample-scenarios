import Combine
import Foundation
import SettleKit
import UIKit

/// Publishes `PaymentFlow`'s state to SwiftUI. The flow itself, and its
/// tracing, live in SettleKit, where they are tested.
@MainActor
final class PaymentCoordinator: ObservableObject {
    typealias State = PaymentFlow.State

    @Published private(set) var state: State = .ready
    @Published private(set) var inFlight: PaymentRequest?
    private let flow: PaymentFlow

    init(gateway: PaymentGateway, store: PendingPaymentStore, telemetry: TelemetrySink) {
        flow = PaymentFlow(gateway: gateway, store: store, telemetry: telemetry, bank: SafariBank())
        sync()
        flow.onChange = { [weak self] in self?.sync() }
    }

    var canStart: Bool { flow.canStart }

    func pay(_ request: PaymentRequest) async { await flow.pay(request) }
    func retry() async { await flow.retry() }
    func checkStatus() async { await flow.checkStatus() }
    func reset() { flow.reset() }
    func handleBankReturn(_ url: URL) async { await flow.handleBankReturn(url) }
    func appDidBecomeActive() async { await flow.appDidBecomeActive() }

    private func sync() {
        if state != flow.state { state = flow.state }
        if inFlight != flow.inFlight { inFlight = flow.inFlight }
    }
}

/// Sends the customer to their bank's NetBanking page in Safari.
final class SafariBank: BankOpener {
    @MainActor func open(_ url: URL) async {
        _ = await UIApplication.shared.open(url)
    }
}
