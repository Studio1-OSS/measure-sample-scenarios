import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import SettleKit

/// The privacy audit against the real mock gateway, whose responses and error
/// messages contain the customer's name, email and phone number. Skipped
/// unless SETTLE_GATEWAY_URL is set.
@MainActor
final class PrivacyAuditIntegrationTests: XCTestCase {
    /// Approves at the bank over HTTP, then follows the redirect into the app.
    private final class HTTPBank: BankOpener {
        weak var flow: PaymentFlow?
        func open(_ url: URL) async {
            var approve = URLRequest(url: url.appendingPathComponent("approve"))
            approve.httpMethod = "POST"
            _ = try? await URLSession.shared.data(for: approve)
            await flow?.handleBankReturn(URL(string: "settle://payment-return?payment_id=\(url.lastPathComponent)")!)
        }
    }

    private func setUp(recorder: RecordingTelemetry) throws -> (PaymentFlow, SettleClient) {
        guard let raw = ProcessInfo.processInfo.environment["SETTLE_GATEWAY_URL"], let url = URL(string: raw) else {
            throw XCTSkip("SETTLE_GATEWAY_URL not set")
        }
        let client = SettleClient(baseURL: url)
        let bank = HTTPBank()
        let store = PendingPaymentStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("pending-\(UUID().uuidString).json"))
        let flow = PaymentFlow(gateway: client, store: store, telemetry: privateTelemetry(recorder), bank: bank, redirectGrace: 0)
        bank.flow = flow
        return (flow, client)
    }

    func testAWholePaymentSendsNoPersonalData() async throws {
        let recorder = RecordingTelemetry()
        let (flow, client) = try setUp(recorder: recorder)
        // The account the app loads contains the customer's name, phone and email.
        let account = try await client.account(headers: [:])
        XCTAssertTrue(PIIDetector.contains("\(account.customer.phone) \(account.customer.email)"))

        let bill = "bill_audit_\(UUID().uuidString.prefix(6).lowercased())"
        await flow.pay(PaymentRequest(billId: bill, amount: 50_000, bankId: "unity", amountChoice: .custom))

        guard case .succeeded = flow.state else { return XCTFail("\(flow.state)") }
        XCTAssertFalse(recorder.spans.isEmpty)
        recorder.assertNoPersonalData()
    }

    func testARejectedPaymentNamesTheCustomerButTelemetryDoesNot() async throws {
        let recorder = RecordingTelemetry()
        let (flow, client) = try setUp(recorder: recorder)
        do {
            _ = try await client.createPayment(PaymentRequest(billId: "bill_2026_12", amount: 5_000, bankId: "unity", amountChoice: .custom),
                                               idempotencyKey: UUID().uuidString, headers: [:])
            XCTFail("expected a 422")
        } catch let error as GatewayError {
            let kinds = Set(PIIDetector.find(in: error.message ?? "").map(\.kind))
            XCTAssertEqual(kinds, [.email, .mobile], "the gateway's message really does contain personal data")
            XCTAssertFalse(PIIDetector.contains(error.description), "the error's description, which an error reporter would record, doesn't")
        }

        await flow.pay(PaymentRequest(billId: "bill_2026_12", amount: 5_000, bankId: "unity", amountChoice: .custom))
        XCTAssertEqual(recorder.errors.first?.1["gateway_code"], .string("amount_too_small"))
        recorder.assertNoPersonalData()
    }
}
