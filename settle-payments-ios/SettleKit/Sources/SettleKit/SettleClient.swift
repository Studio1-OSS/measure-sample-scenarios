import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol PaymentGateway: Sendable {
    /// Creates a payment. Calls with the same `idempotencyKey` return the
    /// same payment instead of creating a new one.
    func createPayment(_ request: PaymentRequest, idempotencyKey: String, headers: [String: String]) async throws -> Payment
    func fetchPayment(id: String, timeout: TimeInterval, headers: [String: String]) async throws -> Payment
}

/// The customer's card account: statement, spends, banks and past payments.
public protocol AccountService: Sendable {
    func account(headers: [String: String]) async throws -> Account
    func transactions(headers: [String: String]) async throws -> [CardTransaction]
    func payments(headers: [String: String]) async throws -> [Payment]
    func banks(headers: [String: String]) async throws -> [Bank]
}

public struct GatewayError: Error, Equatable, CustomStringConvertible {
    public let statusCode: Int
    public let path: String
    /// The gateway's error code, such as `amount_too_small`, when it sent one.
    public let code: String?
    /// The gateway's message for people. It can name the customer, so the app
    /// may show it but never sends it to telemetry.
    public let message: String?

    public init(statusCode: Int, path: String, code: String?, message: String? = nil) {
        self.statusCode = statusCode
        self.path = path
        self.code = code
        self.message = message
    }

    /// Deliberately leaves out `message`.
    public var description: String { "HTTP \(statusCode) from \(path)" + (code.map { " (\($0))" } ?? "") }
}

/// Talks to the mock gateway in `server/gateway.mjs` over URLSession.
/// On iOS, Measure records every URLSession request automatically.
public struct SettleClient: PaymentGateway, AccountService {
    private let baseURL: URL
    private let session: URLSession
    private let sessionToken: String?

    /// `sessionToken` goes in an `X-Settle-Session` header, which the app
    /// adds to Measure's blocked headers.
    public init(baseURL: URL, session: URLSession = .shared, sessionToken: String? = nil) {
        self.baseURL = baseURL
        self.session = session
        self.sessionToken = sessionToken
    }

    public func createPayment(_ request: PaymentRequest, idempotencyKey: String, headers: [String: String]) async throws -> Payment {
        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("payments"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        if let sessionToken { urlRequest.setValue(sessionToken, forHTTPHeaderField: "X-Settle-Session") }
        headers.forEach { urlRequest.setValue($1, forHTTPHeaderField: $0) }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: [
            "billId": request.billId,
            "amount": request.amount,
            "bankId": request.bankId,
        ])
        return try await send(urlRequest)
    }

    public func fetchPayment(id: String, timeout: TimeInterval, headers: [String: String]) async throws -> Payment {
        try await get("payments/\(id)", timeout: timeout, headers: headers)
    }

    public func account(headers: [String: String]) async throws -> Account {
        try await get("account", headers: headers)
    }

    public func transactions(headers: [String: String]) async throws -> [CardTransaction] {
        try await get("transactions", headers: headers)
    }

    public func payments(headers: [String: String]) async throws -> [Payment] {
        try await get("payments", headers: headers)
    }

    public func banks(headers: [String: String]) async throws -> [Bank] {
        try await get("banks", headers: headers)
    }

    private func get<T: Decodable>(_ path: String, timeout: TimeInterval = 15, headers: [String: String]) async throws -> T {
        var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: timeout)
        if let sessionToken { request.setValue(sessionToken, forHTTPHeaderField: "X-Settle-Session") }
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try await send(request)
    }

    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw GatewayError(statusCode: status, path: request.url?.path ?? "", code: body?["error"] as? String, message: body?["message"] as? String)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
