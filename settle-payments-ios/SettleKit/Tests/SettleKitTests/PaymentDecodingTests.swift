import XCTest
@testable import SettleKit

final class PaymentDecodingTests: XCTestCase {
    func testDecodesGatewayPayment() throws {
        let json = """
        {"id":"pay_41bd895b","billId":"bill_2026_12","amount":1845000,"bankId":"unity",
         "status":"requires_action","actionUrl":"http://localhost:4242/bank/pay_41bd895b",
         "createdAt":"2026-12-15T05:27:59.081Z","reference":null}
        """
        let payment = try JSONDecoder().decode(Payment.self, from: Data(json.utf8))
        XCTAssertEqual(payment.status, .requiresAction)
        XCTAssertEqual(payment.bankId, "unity")
        XCTAssertNil(payment.reference)
        XCTAssertEqual(payment.actionUrl.path, "/bank/pay_41bd895b")
        XCTAssertFalse(payment.status.isFinal)
    }

    func testDecodesAccount() throws {
        let json = """
        {"customer":{"id":"cust_7f3a91","name":"Aarav Mehta","phone":"+91 98200 41736",
          "email":"aarav@example.com","memberSince":"2023-03-14"},
         "card":{"name":"Settle Platinum","network":"Visa","last4":"4417","creditLimit":30000000,
          "available":28155000,"rewardPoints":12480},
         "statement":{"id":"bill_2026_12","period":"21 Nov – 20 Dec 2026","generatedOn":"2026-12-21",
          "dueDate":"2027-01-08","totalDue":1845000,"minimumDue":92300,"paid":0,
          "outstanding":1845000,"excess":0}}
        """
        let account = try JSONDecoder().decode(Account.self, from: Data(json.utf8))
        XCTAssertEqual(account.customer.firstName, "Aarav")
        XCTAssertEqual(account.statement.minimumOutstanding, 92_300)
        XCTAssertFalse(account.statement.isPaid)
        XCTAssertEqual(account.card.utilization, 0.0615, accuracy: 0.0001)
    }

    func testFormatsRupeesWithIndianGrouping() {
        XCTAssertEqual(formatRupees(paise: 1_845_000), "₹18,450")
        XCTAssertEqual(formatRupees(paise: 1_23_45_600), "₹1,23,456")
        XCTAssertEqual(formatRupees(paise: 99_900), "₹999")
        XCTAssertEqual(formatRupees(paise: 92_350), "₹923.50")
        XCTAssertEqual(formatRupees(paise: 92_305), "₹923.05")
        XCTAssertEqual(formatRupees(paise: -120_000), "−₹1,200")
    }

    func testParsesBankColour() {
        XCTAssertEqual(Bank(id: "u", name: "Unity", color: "#1f4e9c").rgb, 0x1F4E9C)
        XCTAssertNil(Bank(id: "u", name: "Unity", color: "blue").rgb)
    }
}
