import XCTest
@testable import SettleKit

final class PIIDetectorTests: XCTestCase {
    /// A valid Aadhaar-format number: 11 random digits plus the Verhoeff check digit.
    private func aadhaar(_ base: String) -> String {
        let digits = base.compactMap(\.wholeNumberValue)
        for check in 0...9 where PIIDetector.verhoeff(digits + [check]) {
            return base + String(check)
        }
        fatalError("no check digit")
    }

    func testFindsEachKind() {
        let a = aadhaar("23456789012")
        let text = "Aarav, PAN ABCPE1234F, card 4111 1111 1111 1111, Aadhaar \(a.prefix(4)) \(a.dropFirst(4).prefix(4)) \(a.suffix(4)), +91 98200 41736, aarav.mehta@example.com, UPI aarav@okunity"
        let kinds = Set(PIIDetector.find(in: text).map(\.kind))
        XCTAssertEqual(kinds, Set(PIIKind.allCases))
    }

    func testFindsMobileNumbersInTheirUsualShapes() {
        for number in ["9820041736", "+919820041736", "+91-98200-41736", "09820041736", "98200 41736"] {
            XCTAssertEqual(PIIDetector.find(in: "call \(number)").map(\.kind), [.mobile], number)
        }
    }

    func testLeavesSettleIdentifiersAlone() {
        for safe in [
            "pay_27b9ddbd", "bill_2026_12", "cust_7f3a91", "unity", "checkout.pay", "1845000", "92300",
            "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01", "2026-12-15T05:27:59.081Z",
            "HTTP 422 from /payments (amount_too_small)", "UNI315594790", "1797000000000",
        ] {
            XCTAssertEqual(PIIDetector.find(in: safe), [], safe)
        }
    }

    func testCardNumbersMustPassLuhn() {
        XCTAssertEqual(PIIDetector.find(in: "4111111111111111").map(\.kind), [.cardNumber])
        XCTAssertEqual(PIIDetector.find(in: "4111111111111112"), [])
    }

    func testAadhaarMustPassVerhoeff() {
        let valid = aadhaar("98765432109")
        XCTAssertEqual(PIIDetector.find(in: valid).map(\.kind), [.aadhaar])
        let last = valid.last!.wholeNumberValue!
        let invalid = String(valid.dropLast()) + String((last + 1) % 10)
        XCTAssertFalse(PIIDetector.find(in: invalid).contains { $0.kind == .aadhaar })
    }

    func testTellsUPIIDsFromEmails() {
        XCTAssertEqual(PIIDetector.find(in: "aarav@okunity").map(\.kind), [.upiId])
        XCTAssertEqual(PIIDetector.find(in: "aarav@example.com").map(\.kind), [.email])
    }

    func testRedactsForDisplay() {
        XCTAssertEqual(PIIDetector.redact("Payment for aarav@example.com rejected"), "Payment for [email] rejected")
    }
}
