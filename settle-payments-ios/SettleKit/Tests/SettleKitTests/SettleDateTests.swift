import XCTest
@testable import SettleKit

final class SettleDateTests: XCTestCase {
    /// 11:30 pm IST on 7 Jan 2027, which is still 7 Jan in IST but 6 Jan 18:00 UTC.
    private let lateOnTheSeventh = SettleDate.parseTimestamp("2027-01-07T23:30:00+05:30")!

    func testFormatsDays() {
        XCTAssertEqual(SettleDate.formatDay("2027-01-08"), "8 Jan")
        XCTAssertEqual(SettleDate.formatDay("2027-01-08", withYear: true), "8 Jan 2027")
        XCTAssertEqual(SettleDate.formatDay("not a date"), "not a date")
    }

    func testCountsDaysInIndia() {
        XCTAssertEqual(SettleDate.daysUntil("2027-01-08", from: lateOnTheSeventh), 1)
        XCTAssertEqual(SettleDate.dueLabel("2027-01-08", from: lateOnTheSeventh), "Due tomorrow")
        XCTAssertEqual(SettleDate.dueLabel("2027-01-07", from: lateOnTheSeventh), "Due today")
        XCTAssertEqual(SettleDate.dueLabel("2027-01-05", from: lateOnTheSeventh), "Overdue by 2 days")
        XCTAssertEqual(SettleDate.dueLabel("2027-01-20", from: lateOnTheSeventh), "Due in 13 days")
    }

    func testLabelsBills() {
        XCTAssertEqual(SettleDate.billLabel("bill_2026_12"), "Dec 2026 bill")
        XCTAssertEqual(SettleDate.billLabel("bill_test_ab12cd"), "bill_test_ab12cd")
    }

    func testParsesGatewayTimestamps() {
        XCTAssertNotNil(SettleDate.parseTimestamp("2026-12-15T05:27:59.081Z"))
        XCTAssertNotNil(SettleDate.parseTimestamp("2026-12-04T10:12:00+05:30"))
        XCTAssertNil(SettleDate.parseTimestamp("yesterday"))
    }
}
