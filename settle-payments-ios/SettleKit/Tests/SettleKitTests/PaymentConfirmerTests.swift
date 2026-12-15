import Foundation
import XCTest
@testable import SettleKit

/// Returns scripted statuses, one per fetch. `nil` simulates a timeout.
private final class ScriptedGateway: PaymentGateway, @unchecked Sendable {
    private var script: [PaymentStatus?]
    private(set) var fetches = 0

    init(_ script: [PaymentStatus?]) { self.script = script }

    func createPayment(_ request: PaymentRequest, idempotencyKey: String, headers: [String: String]) async throws -> Payment {
        fatalError("not used")
    }

    func fetchPayment(id: String, timeout: TimeInterval, headers: [String: String]) async throws -> Payment {
        fetches += 1
        let status = script.isEmpty ? .processing : script.removeFirst()
        guard let status else { throw URLError(.timedOut) }
        return Payment(id: id, billId: "bill", amount: 100, status: status,
                       actionUrl: URL(string: "http://localhost/bank/\(id)")!)
    }
}

final class PaymentConfirmerTests: XCTestCase {
    private let noSleep: @Sendable (TimeInterval) async throws -> Void = { _ in }

    func testKeepsPollingWhileTheBankIsProcessing() async throws {
        let gateway = ScriptedGateway([.processing, .processing, .processing, .succeeded])
        let result = try await PaymentConfirmer(gateway: gateway, sleep: noSleep).confirm(paymentId: "pay_1")
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertEqual(result.payment?.id, "pay_1")
        XCTAssertEqual(result.polls, 4)
        XCTAssertEqual(result.errors, 0)
    }

    func testATimeoutIsNotAFailure() async throws {
        let gateway = ScriptedGateway([nil, nil, .succeeded])
        let result = try await PaymentConfirmer(gateway: gateway, sleep: noSleep).confirm(paymentId: "pay_1")
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertEqual(result.polls, 3)
        XCTAssertEqual(result.errors, 2)
    }

    func testStopsAtADecline() async throws {
        let gateway = ScriptedGateway([.processing, .failed, .succeeded])
        let result = try await PaymentConfirmer(gateway: gateway, sleep: noSleep).confirm(paymentId: "pay_1")
        XCTAssertEqual(result.status, .failed)
        XCTAssertEqual(gateway.fetches, 2)
    }

    func testGivesUpStillProcessingAfterTheLastPoll() async throws {
        let gateway = ScriptedGateway([])
        var confirmer = PaymentConfirmer(gateway: gateway, sleep: noSleep)
        confirmer.delays = [1, 2]
        let result = try await confirmer.confirm(paymentId: "pay_1")
        XCTAssertEqual(result.status, .processing)
        XCTAssertEqual(result.polls, 3)
    }

    func testEveryPollTimingOutLeavesTheStatusUnknown() async throws {
        let gateway = ScriptedGateway([nil, nil, nil])
        var confirmer = PaymentConfirmer(gateway: gateway, sleep: noSleep)
        confirmer.delays = [1, 2]
        let result = try await confirmer.confirm(paymentId: "pay_1")
        XCTAssertNil(result.status)
        XCTAssertEqual(result.errors, 3)
    }
}

final class PendingPaymentStoreTests: XCTestCase {
    private let request = PaymentRequest(billId: "bill_2026_12", amount: 1_845_000, bankId: "unity", amountChoice: .outstanding)

    func testSurvivesARelaunch() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pending-\(UUID().uuidString).json")
        var pending = PendingPayment(request: request, idempotencyKey: "key-1", startedAt: 1_797_000_000_000)
        try PendingPaymentStore(fileURL: url).save(pending)
        XCTAssertFalse(pending.reachedGateway)
        pending.paymentId = "pay_1"
        try PendingPaymentStore(fileURL: url).save(pending)

        // A new store instance stands in for the relaunched app.
        let relaunched = PendingPaymentStore(fileURL: url)
        XCTAssertEqual(relaunched.load(), pending)
        XCTAssertEqual(relaunched.load()?.request.amount, 1_845_000)
        XCTAssertTrue(relaunched.load()?.reachedGateway == true)
        relaunched.clear()
        XCTAssertNil(relaunched.load())
    }
}
