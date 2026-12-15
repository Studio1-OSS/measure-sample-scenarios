import XCTest
@testable import SettleKit

final class AmountsTests: XCTestCase {
    private func statement(outstanding: Int = 1_845_000, minimumDue: Int = 92_300, paid: Int = 0) -> Statement {
        Statement(id: "bill", period: "", generatedOn: "", dueDate: "2027-01-08",
                  totalDue: outstanding + paid, minimumDue: minimumDue, paid: paid,
                  outstanding: outstanding, excess: 0)
    }

    func testParsesWhatPeopleType() {
        XCTAssertEqual(PaymentAmounts.parseRupees("5000"), 500_000)
        XCTAssertEqual(PaymentAmounts.parseRupees("5,000"), 500_000)
        XCTAssertEqual(PaymentAmounts.parseRupees(" ₹5,000 "), 500_000)
        XCTAssertEqual(PaymentAmounts.parseRupees("923.5"), 92_350)
        XCTAssertEqual(PaymentAmounts.parseRupees("923.05"), 92_305)
        XCTAssertNil(PaymentAmounts.parseRupees(""))
        XCTAssertNil(PaymentAmounts.parseRupees("12.345"))
        XCTAssertNil(PaymentAmounts.parseRupees("1e5"))
        XCTAssertNil(PaymentAmounts.parseRupees("-500"))
        XCTAssertNil(PaymentAmounts.parseRupees(".50"))
    }

    func testOutstandingAndMinimum() {
        let s = statement()
        XCTAssertEqual(PaymentAmounts.amount(for: .outstanding, customText: "", statement: s), .success(1_845_000))
        XCTAssertEqual(PaymentAmounts.amount(for: .minimum, customText: "", statement: s), .success(92_300))
    }

    func testMinimumAfterAPartPayment() {
        // ₹500 of the ₹923 minimum is paid. ₹423 is left, above the ₹100 floor.
        let s = statement(outstanding: 1_795_000, paid: 50_000)
        XCTAssertEqual(PaymentAmounts.amount(for: .minimum, customText: "", statement: s), .success(42_300))
    }

    func testMinimumNeverGoesUnderTheGatewayFloor() {
        let s = statement(outstanding: 1_755_000, paid: 90_000)
        XCTAssertEqual(PaymentAmounts.amount(for: .minimum, customText: "", statement: s), .success(10_000))
    }

    func testCustomAmounts() {
        let s = statement()
        XCTAssertEqual(PaymentAmounts.amount(for: .custom, customText: "5,000", statement: s), .success(500_000))
        XCTAssertEqual(PaymentAmounts.amount(for: .custom, customText: "", statement: s), .failure(.empty))
        XCTAssertEqual(PaymentAmounts.amount(for: .custom, customText: "abc", statement: s), .failure(.notANumber))
        XCTAssertEqual(PaymentAmounts.amount(for: .custom, customText: "50", statement: s),
                       .failure(.belowMinimumPayment(minimum: 10_000)))
        XCTAssertEqual(PaymentAmounts.amount(for: .custom, customText: "20000", statement: s),
                       .failure(.aboveOutstanding(outstanding: 1_845_000)))
    }

    func testASmallBalanceCanBeClearedBelowTheFloor() {
        let s = statement(outstanding: 4_000, paid: 1_841_000)
        XCTAssertEqual(PaymentAmounts.amount(for: .custom, customText: "40", statement: s), .success(4_000))
        XCTAssertEqual(PaymentAmounts.amount(for: .minimum, customText: "", statement: s), .success(4_000))
    }

    func testNothingDue() {
        let s = statement(outstanding: 0, paid: 1_845_000)
        XCTAssertEqual(PaymentAmounts.amount(for: .outstanding, customText: "", statement: s), .failure(.nothingDue))
    }
}
