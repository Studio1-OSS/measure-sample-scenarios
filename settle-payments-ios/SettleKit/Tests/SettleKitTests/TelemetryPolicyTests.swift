import XCTest
@testable import SettleKit

final class TelemetryPolicyTests: XCTestCase {
    let policy = TelemetryPolicy.settle

    func testAllowsWhatSettleSends() {
        XCTAssertNil(policy.check("bank_id", .string("unity")))
        XCTAssertNil(policy.check("payment_id", .string("pay_27b9ddbd")))
        XCTAssertNil(policy.check("result", .string("still_processing")))
        XCTAssertNil(policy.check("polls", .int(5)))
        XCTAssertNil(policy.check("resumed_from_saved_payment", .bool(true)))
    }

    func testRefusesUnknownKeysAndWrongShapes() {
        XCTAssertEqual(policy.check("email", .string("x")), .unknownAttribute("email"))
        XCTAssertEqual(policy.check("result", .string("maybe")), .invalidValue(key: "result"))
        XCTAssertEqual(policy.check("bank_id", .string("Unity Bank")), .invalidValue(key: "bank_id"))
        XCTAssertEqual(policy.check("polls", .int(500)), .invalidValue(key: "polls"))
        XCTAssertEqual(policy.check("polls", .string("5")), .invalidValue(key: "polls"))
    }

    func testIdentifiersAreAsciiOnly() {
        XCTAssertTrue(TelemetryPolicy.isIdentifier("bill_2026-12:a.b"))
        for bad in ["", "Aarav", "aarav mehta", "jose\u{301}", "josé", "आरव", "a\n", String(repeating: "a", count: 65)] {
            XCTAssertFalse(TelemetryPolicy.isIdentifier(bad), bad)
        }
    }

    func testRefusesPersonalDataEvenInAllowedKeys() {
        XCTAssertEqual(policy.check("payment_id", .string("aarav@okunity")), .personalData(key: "payment_id", kind: .upiId))
        XCTAssertEqual(policy.check("gateway_code", .string("9820041736")), .personalData(key: "gateway_code", kind: .mobile))
        XCTAssertEqual(policy.check("http_status", .int(9_820_041_736)), .personalData(key: "http_status", kind: .mobile))
    }
}

final class PrivateTelemetryTests: XCTestCase {
    func testSendsNothingWithoutConsent() {
        let recorder = RecordingTelemetry()
        let telemetry = privateTelemetry(recorder, enabled: false)
        let span = telemetry.startSpan("checkout.pay")
        span.setAttribute("bank_id", .string("unity"))
        span.end(ok: true)
        telemetry.trackEvent("payment_result_shown", ["result": .string("succeeded")])
        telemetry.trackScreenView("Home")
        telemetry.setUserId("cust_7f3a91")
        XCTAssertTrue(recorder.everythingSent.isEmpty)
        XCTAssertTrue(span is DroppedSpan)
    }

    func testDropsWhatThePolicyDoesNotAllowAndReportsIt() {
        let recorder = RecordingTelemetry()
        var violations: [TelemetryViolation] = []
        let telemetry = PrivateTelemetry(sink: recorder, enabled: true) { violations.append($0) }
        telemetry.trackEvent("payment_result_shown", [
            "result": .string("failed"),
            "customer_email": .string("aarav@example.com"),
            "server_status": .string("processing"),
        ])
        let span = telemetry.startSpan("checkout.pay")
        span.setAttribute("bank_id", .string("aarav@okunity"))
        _ = telemetry.startSpan("debug.dump_account")
        telemetry.setUserId("+91 98200 41736")
        telemetry.logWarning("Payment failed for Aarav", [:])

        XCTAssertEqual(recorder.events.first?.1, ["result": .string("failed"), "server_status": .string("processing")])
        XCTAssertEqual(recorder.spans(named: "checkout.pay").first?.attributes, [:])
        XCTAssertTrue(recorder.spans(named: "debug.dump_account").isEmpty)
        XCTAssertEqual(recorder.userIds, [])
        XCTAssertEqual(recorder.logs.count, 0)
        XCTAssertEqual(violations, [
            .unknownAttribute("customer_email"),
            .personalData(key: "bank_id", kind: .upiId),
            .unknownSpan("debug.dump_account"),
            .personalData(key: "user_id", kind: .mobile),
            .unknownLogMessage("Payment failed for Aarav"),
        ])
    }

    func testClearingTheUserIdAlwaysGoesThrough() {
        let recorder = RecordingTelemetry()
        let telemetry = privateTelemetry(recorder, enabled: false)
        telemetry.setUserId(nil)
        XCTAssertEqual(recorder.userIds.count, 1)
    }
}

final class ConsentTests: XCTestCase {
    final class Memory: ConsentStorage {
        var values: [String: Any] = [:]
        func data(forKey key: String) -> Data? { values[key] as? Data }
        func set(_ value: Any?, forKey key: String) { values[key] = value }
    }

    func testAsksOnceAndRemembers() {
        let memory = Memory()
        let store = ConsentStore(storage: memory)
        XCTAssertTrue(store.current.needsNotice)
        XCTAssertFalse(store.current.allowsDiagnostics)
        store.grant()
        XCTAssertTrue(ConsentStore(storage: memory).current.allowsDiagnostics)
        XCTAssertFalse(ConsentStore(storage: memory).current.needsNotice)
    }

    func testWithdrawingIsAsEasyAsGranting() {
        let store = ConsentStore(storage: Memory())
        store.grant()
        store.decline()
        XCTAssertFalse(store.current.allowsDiagnostics)
        XCTAssertFalse(store.current.needsNotice)
    }

    func testTheNoticeSaysHowToWithdrawAndComplain() {
        // DPDP Act section 5(1)(ii) and (iii).
        XCTAssertTrue(DiagnosticsNotice.rights.contains("turn this off"))
        XCTAssertTrue(DiagnosticsNotice.rights.contains("Data Protection Board"))
    }

    func testANewNoticeVersionAsksAgain() {
        let consent = DiagnosticsConsent.granted(at: Date(), noticeVersion: DiagnosticsNotice.version - 1)
        XCTAssertTrue(consent.needsNotice)
        XCTAssertFalse(consent.allowsDiagnostics)
    }
}
