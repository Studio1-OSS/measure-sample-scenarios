import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import SettleKit

/// Runs against the mock gateway. Skipped unless SETTLE_GATEWAY_URL is set:
///
///     node ../server/gateway.mjs &
///     SETTLE_GATEWAY_URL=http://localhost:4242 swift test
final class GatewayIntegrationTests: XCTestCase {
    private func client() throws -> SettleClient {
        guard let raw = ProcessInfo.processInfo.environment["SETTLE_GATEWAY_URL"],
              let url = URL(string: raw) else { throw XCTSkip("SETTLE_GATEWAY_URL not set") }
        return SettleClient(baseURL: url)
    }

    /// A bill no other test pays, so tests don't affect each other.
    private func request(amount: Int = 1_845_000) -> PaymentRequest {
        PaymentRequest(billId: "bill_test_\(UUID().uuidString.prefix(6))", amount: amount,
                       bankId: "unity", amountChoice: .outstanding)
    }

    func testLoadsTheAccount() async throws {
        let client = try client()
        async let account = client.account(headers: [:])
        async let transactions = client.transactions(headers: [:])
        async let banks = client.banks(headers: [:])
        async let payments = client.payments(headers: [:])
        let (statement, spends, bankList, history) = try await (account.statement, transactions, banks, payments)
        XCTAssertEqual(statement.id, "bill_2026_12")
        XCTAssertEqual(statement.outstanding + statement.paid - statement.excess, statement.totalDue)
        XCTAssertFalse(spends.isEmpty)
        XCTAssertEqual(bankList.first?.id, "unity")
        XCTAssertTrue(history.contains { $0.billId == "bill_2026_11" && $0.status == .succeeded })
    }

    func testRejectsAmountsUnderTheFloor() async throws {
        do {
            _ = try await client().createPayment(request(amount: 5_000), idempotencyKey: UUID().uuidString, headers: [:])
            XCTFail("expected a 422")
        } catch let error as GatewayError {
            XCTAssertEqual(error.statusCode, 422)
            XCTAssertEqual(error.code, "amount_too_small")
        }
    }

    private func approveAtBank(_ payment: Payment) async throws {
        var request = URLRequest(url: payment.actionUrl.appendingPathComponent("approve"))
        request.httpMethod = "POST"
        // The gateway answers with a redirect to settle://, which URLSession
        // can't follow. The approval has happened by then.
        _ = try? await URLSession.shared.data(for: request)
    }

    func testOneCheckRightAfterTheRedirectSeesProcessing() async throws {
        let client = try client()
        let payment = try await client.createPayment(request(), idempotencyKey: UUID().uuidString, headers: [:])
        try await approveAtBank(payment)

        // What 2.4.0 did: one check, then "Payment failed".
        let once = try await client.fetchPayment(id: payment.id, timeout: 5, headers: [:])
        XCTAssertEqual(once.status, .processing)

        // What 2.4.1 does.
        let result = try await PaymentConfirmer(gateway: client).confirm(paymentId: payment.id)
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertNotNil(result.payment?.reference)
    }

    func testTheSameKeyReturnsTheSamePayment() async throws {
        let client = try client()
        let request = request()
        let key = UUID().uuidString
        let first = try await client.createPayment(request, idempotencyKey: key, headers: [:])
        let retry = try await client.createPayment(request, idempotencyKey: key, headers: [:])
        XCTAssertEqual(first.id, retry.id)
        XCTAssertEqual(first.status, .requiresAction)
    }
}
