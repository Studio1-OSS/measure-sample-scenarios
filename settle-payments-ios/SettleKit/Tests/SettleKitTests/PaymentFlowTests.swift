import Foundation
import XCTest
@testable import SettleKit

/// A gateway that the test scripts: what create returns, and the status each
/// fetch sees.
private final class FakeGateway: PaymentGateway, @unchecked Sendable {
    var createResult: Result<PaymentStatus, Error> = .success(.requiresAction)
    var statuses: [PaymentStatus] = []
    private(set) var creates: [(PaymentRequest, String)] = []

    func createPayment(_ request: PaymentRequest, idempotencyKey: String, headers: [String: String]) async throws -> Payment {
        creates.append((request, idempotencyKey))
        let status = try createResult.get()
        return payment(status, request: request)
    }

    func fetchPayment(id: String, timeout: TimeInterval, headers: [String: String]) async throws -> Payment {
        payment(statuses.isEmpty ? .processing : statuses.removeFirst(), request: nil)
    }

    private func payment(_ status: PaymentStatus, request: PaymentRequest?) -> Payment {
        Payment(id: "pay_0001", billId: "bill_2026_12", amount: request?.amount ?? 1_845_000, bankId: "unity",
                status: status, actionUrl: URL(string: "http://localhost:4242/bank/pay_0001")!,
                reference: status == .succeeded ? "UNI315594790" : nil)
    }
}

/// Stands in for Safari: records the URL and, if asked, redirects straight back.
private final class FakeBank: BankOpener {
    var opened: [URL] = []
    var redirect: ((URL) async -> Void)?
    @MainActor func open(_ url: URL) async {
        opened.append(url)
        await redirect?(URL(string: "settle://payment-return?payment_id=\(url.lastPathComponent)")!)
    }
}

@MainActor
final class PaymentFlowTests: XCTestCase {
    private let request = PaymentRequest(billId: "bill_2026_12", amount: 1_845_000, bankId: "unity", amountChoice: .outstanding)
    private var storeURL: URL!
    private var recorder: RecordingTelemetry!

    override func setUp() async throws {
        storeURL = FileManager.default.temporaryDirectory.appendingPathComponent("pending-\(UUID().uuidString).json")
        recorder = RecordingTelemetry()
    }

    override func tearDown() async throws {
        // Every test in this file ends with the privacy audit.
        recorder.assertNoPersonalData()
        try? FileManager.default.removeItem(at: storeURL)
    }

    private func flow(_ gateway: FakeGateway, bank: FakeBank) -> PaymentFlow {
        let confirmer = PaymentConfirmer(gateway: gateway, sleep: { _ in })
        return PaymentFlow(gateway: gateway, store: PendingPaymentStore(fileURL: storeURL), telemetry: privateTelemetry(recorder),
                           bank: bank, confirmer: confirmer, redirectGrace: 0)
    }

    func testWaitsForTheBankInsteadOfReportingFailure() async {
        let gateway = FakeGateway()
        gateway.statuses = [.processing, .processing, .succeeded]
        let bank = FakeBank()
        let flow = flow(gateway, bank: bank)
        bank.redirect = { await flow.handleBankReturn($0) }

        await flow.pay(request)

        guard case .succeeded(let payment) = flow.state else { return XCTFail("\(flow.state)") }
        XCTAssertEqual(payment.reference, "UNI315594790")
        XCTAssertNil(flow.inFlight)
        let confirm = recorder.spans(named: "payment.confirm").first
        XCTAssertEqual(confirm?.attributes["polls"], .int(3))
        XCTAssertEqual(confirm?.parent, "checkout.pay")
        XCTAssertEqual(recorder.events.first?.1, ["result": .string("succeeded"), "server_status": .string("succeeded")])
        XCTAssertEqual(recorder.spans(named: "checkout.pay").first?.attributes["returned_via"], .string("redirect"))
    }

    func testSurvivesTheAppBeingKilledAtTheBank() async {
        let gateway = FakeGateway()
        let bank = FakeBank() // no redirect: iOS ended the app
        await flow(gateway, bank: bank).pay(request)

        // A new process, the same file on disk.
        gateway.statuses = [.succeeded]
        let relaunched = flow(gateway, bank: FakeBank())
        XCTAssertEqual(relaunched.inFlight, request)
        XCTAssertFalse(relaunched.canStart)
        await relaunched.appDidBecomeActive()

        guard case .succeeded = relaunched.state else { return XCTFail("\(relaunched.state)") }
        let resumed = recorder.spans(named: "checkout.pay").last
        XCTAssertEqual(resumed?.attributes["resumed_from_saved_payment"], .bool(true))
        XCTAssertEqual(resumed?.attributes["returned_via"], .string("relaunch"))
        XCTAssertEqual(resumed?.startedAt, recorder.clock, "backdated to the original tap")
        XCTAssertEqual(gateway.creates.count, 1)
    }

    func testTappingPayAgainChecksTheExistingPayment() async {
        let gateway = FakeGateway()
        await flow(gateway, bank: FakeBank()).pay(request)
        gateway.statuses = [.succeeded]
        let relaunched = flow(gateway, bank: FakeBank())
        await relaunched.pay(request)
        XCTAssertEqual(gateway.creates.count, 1, "never a second payment")
        XCTAssertEqual(recorder.spans(named: "checkout.pay").last?.attributes["returned_via"], .string("pay_tapped"))
    }

    func testStillProcessingIsNotAFailure() async {
        let gateway = FakeGateway()
        let bank = FakeBank()
        let flow = flow(gateway, bank: bank)
        bank.redirect = { await flow.handleBankReturn($0) }
        await flow.pay(request) // every poll sees processing
        XCTAssertEqual(flow.state, .stillProcessing)
        XCTAssertEqual(flow.inFlight, request, "the banner stays up")
        XCTAssertEqual(recorder.events.last?.1["result"], .string("still_processing"))
    }

    func testADeclineEndsThePayment() async {
        let gateway = FakeGateway()
        gateway.statuses = [.failed]
        let bank = FakeBank()
        let flow = flow(gateway, bank: bank)
        bank.redirect = { await flow.handleBankReturn($0) }
        await flow.pay(request)
        guard case .failed = flow.state else { return XCTFail("\(flow.state)") }
        XCTAssertTrue(flow.canStart)
    }

    func testRetryAfterATimeoutReusesTheIdempotencyKey() async {
        let gateway = FakeGateway()
        gateway.createResult = .failure(URLError(.timedOut))
        let flow = flow(gateway, bank: FakeBank())
        await flow.pay(request)
        gateway.createResult = .success(.requiresAction)
        await flow.retry()
        XCTAssertEqual(gateway.creates.count, 2)
        XCTAssertEqual(gateway.creates[0].1, gateway.creates[1].1)
        XCTAssertEqual(recorder.errors.first?.0, .networkTimeout)
    }

    func testGatewayMessagesNeverReachTelemetry() async {
        let gateway = FakeGateway()
        gateway.createResult = .failure(GatewayError(
            statusCode: 422, path: "/payments", code: "amount_too_small",
            message: "Payment for Aarav Mehta (aarav.mehta@example.com, +91 98200 41736) rejected: the minimum is ₹100."
        ))
        let flow = flow(gateway, bank: FakeBank())
        await flow.pay(request)

        XCTAssertEqual(recorder.errors.count, 1)
        XCTAssertEqual(recorder.errors[0].0, .gatewayRejected)
        XCTAssertEqual(recorder.errors[0].1, ["step": .string("create"), "http_status": .int(422), "gateway_code": .string("amount_too_small")])
        XCTAssertFalse(recorder.everythingSent.joined(separator: " ").contains("Aarav"))
    }

    func testAForgedRedirectIsLoggedWithoutWhatWasInIt() async {
        let flow = flow(FakeGateway(), bank: FakeBank())
        await flow.handleBankReturn(URL(string: "settle://payment-return?payment_id=aarav@okunity")!)
        XCTAssertEqual(recorder.logs.count, 1)
        XCTAssertEqual(recorder.logs[0].1, [:], "the payment_id value was refused")
    }

    func testNothingIsSentWithoutConsent() async {
        let gateway = FakeGateway()
        gateway.statuses = [.succeeded]
        let bank = FakeBank()
        let off = PrivateTelemetry(sink: recorder, enabled: false) { XCTFail("\($0)") }
        let flow = PaymentFlow(gateway: gateway, store: PendingPaymentStore(fileURL: storeURL), telemetry: off, bank: bank,
                               confirmer: PaymentConfirmer(gateway: gateway, sleep: { _ in }), redirectGrace: 0)
        bank.redirect = { await flow.handleBankReturn($0) }
        await flow.pay(request)
        guard case .succeeded = flow.state else { return XCTFail("\(flow.state)") }
        XCTAssertTrue(recorder.everythingSent.isEmpty)
    }
}
