import Foundation

struct AlpacaCredentials: Equatable {
    var keyID: String
    var secret: String
    var paper: Bool

    var isComplete: Bool { !keyID.isEmpty && !secret.isEmpty }
}

enum AlpacaError: LocalizedError {
    case missingCredentials
    case badURL
    case http(Int, String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "Add your Alpaca API keys in Settings."
        case .badURL:
            return "Invalid Alpaca endpoint."
        case .http(let code, let message):
            return "Alpaca \(code): \(message)"
        case .decoding(let detail):
            return "Could not read Alpaca response: \(detail)"
        }
    }
}

/// Thin async wrapper around the Alpaca Trading API (paper or live).
struct AlpacaClient {
    let credentials: AlpacaCredentials

    private let session: URLSession

    init(credentials: AlpacaCredentials) {
        self.credentials = credentials
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    private var baseURL: URL {
        URL(string: credentials.paper ? "https://paper-api.alpaca.markets" : "https://api.alpaca.markets")!
    }

    // MARK: - Public endpoints

    func account() async throws -> AccountSnapshot {
        let dto: AccountDTO = try await send(try request(path: "v2/account"))
        return AccountSnapshot(
            equity: dto.equity.value,
            lastEquity: dto.lastEquity.value,
            cash: dto.cash.value,
            buyingPower: dto.buyingPower.value,
            currency: dto.currency,
            updatedAt: .now
        )
    }

    func positions() async throws -> [BrokerPosition] {
        let dtos: [PositionDTO] = try await send(try request(path: "v2/positions"))
        return dtos.map {
            BrokerPosition(
                symbol: $0.symbol,
                qty: $0.qty.value,
                avgEntryPrice: $0.avgEntryPrice.value,
                currentPrice: $0.currentPrice.value,
                marketValue: $0.marketValue.value,
                unrealizedPL: $0.unrealizedPL.value,
                unrealizedPLPercent: $0.unrealizedPLPercent.value
            )
        }
    }

    func clock() async throws -> MarketClock {
        let dto: ClockDTO = try await send(try request(path: "v2/clock"))
        return MarketClock(
            isOpen: dto.isOpen,
            nextOpen: dto.nextOpen.flatMap(DateParser.parse),
            nextClose: dto.nextClose.flatMap(DateParser.parse)
        )
    }

    /// Normalised (`BTCUSD`) set of crypto pairs this account can trade.
    func cryptoAssets() async throws -> Set<String> {
        let dtos: [AssetDTO] = try await send(try request(
            path: "v2/assets",
            query: [
                URLQueryItem(name: "asset_class", value: "crypto"),
                URLQueryItem(name: "status", value: "active")
            ]
        ))
        return Set(dtos.map { SymbolMapper.normalized($0.symbol) })
    }

    @discardableResult
    func submitNotionalOrder(symbol: String, side: TradeSide, notional: Double) async throws -> String {
        let body = OrderRequest(
            symbol: symbol,
            side: side.rawValue,
            timeInForce: SymbolMapper.isCrypto(symbol) ? "gtc" : "day",
            notional: notional,
            qty: nil
        )
        return try await submit(body)
    }

    @discardableResult
    func submitQuantityOrder(symbol: String, side: TradeSide, qty: Double) async throws -> String {
        let body = OrderRequest(
            symbol: symbol,
            side: side.rawValue,
            timeInForce: SymbolMapper.isCrypto(symbol) ? "gtc" : "day",
            notional: nil,
            qty: qty
        )
        return try await submit(body)
    }

    /// Hourly closes for a batch of crypto pairs, oldest first. Used by the AI
    /// bot for its market read; equities are not part of the AI universe.
    func cryptoBars(symbols: [String], timeframe: String = "1Hour", limit: Int = 48) async throws -> [String: [Double]] {
        guard !symbols.isEmpty else { return [:] }
        let req = try dataRequest(
            path: "v1beta3/crypto/us/bars",
            query: [
                URLQueryItem(name: "symbols", value: symbols.joined(separator: ",")),
                URLQueryItem(name: "timeframe", value: timeframe),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        )
        let dto: CryptoBarsDTO = try await send(req)
        return (dto.bars ?? [:]).mapValues { $0.map(\.close.value) }
    }

    // MARK: - Internals

    private var dataBaseURL: URL {
        URL(string: "https://data.alpaca.markets")!
    }

    private func dataRequest(path: String, query: [URLQueryItem]) throws -> URLRequest {
        guard credentials.isComplete else { throw AlpacaError.missingCredentials }
        guard var components = URLComponents(url: dataBaseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw AlpacaError.badURL
        }
        components.queryItems = query
        guard let url = components.url else { throw AlpacaError.badURL }

        var req = URLRequest(url: url)
        req.setValue(credentials.keyID, forHTTPHeaderField: "APCA-API-KEY-ID")
        req.setValue(credentials.secret, forHTTPHeaderField: "APCA-API-SECRET-KEY")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func submit(_ body: OrderRequest) async throws -> String {
        var req = try request(path: "v2/orders", method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        let dto: OrderDTO = try await send(req)
        return dto.id
    }

    private func request(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = []
    ) throws -> URLRequest {
        guard credentials.isComplete else { throw AlpacaError.missingCredentials }
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw AlpacaError.badURL
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw AlpacaError.badURL }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(credentials.keyID, forHTTPHeaderField: "APCA-API-KEY-ID")
        req.setValue(credentials.secret, forHTTPHeaderField: "APCA-API-SECRET-KEY")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return req
    }

    private func send<T: Decodable>(_ request: URLRequest, as type: T.Type = T.self) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AlpacaError.http(-1, "No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(ErrorDTO.self, from: data))?.message
                ?? String(data: data, encoding: .utf8)
                ?? "Unknown error"
            throw AlpacaError.http(http.statusCode, message)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AlpacaError.decoding(error.localizedDescription)
        }
    }
}

// MARK: - DTOs

private struct ErrorDTO: Decodable {
    let message: String
}

/// Alpaca returns numeric fields as strings in several endpoints.
private struct FlexDouble: Decodable {
    let value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self) {
            value = Double(string) ?? 0
        } else {
            value = 0
        }
    }
}

private struct AccountDTO: Decodable {
    let equity: FlexDouble
    let lastEquity: FlexDouble
    let cash: FlexDouble
    let buyingPower: FlexDouble
    let currency: String

    enum CodingKeys: String, CodingKey {
        case equity, cash, currency
        case lastEquity = "last_equity"
        case buyingPower = "buying_power"
    }
}

private struct PositionDTO: Decodable {
    let symbol: String
    let qty: FlexDouble
    let avgEntryPrice: FlexDouble
    let currentPrice: FlexDouble
    let marketValue: FlexDouble
    let unrealizedPL: FlexDouble
    let unrealizedPLPercent: FlexDouble

    enum CodingKeys: String, CodingKey {
        case symbol, qty
        case avgEntryPrice = "avg_entry_price"
        case currentPrice = "current_price"
        case marketValue = "market_value"
        case unrealizedPL = "unrealized_pl"
        case unrealizedPLPercent = "unrealized_plpc"
    }
}

private struct ClockDTO: Decodable {
    let isOpen: Bool
    let nextOpen: String?
    let nextClose: String?

    enum CodingKeys: String, CodingKey {
        case isOpen = "is_open"
        case nextOpen = "next_open"
        case nextClose = "next_close"
    }
}

private struct OrderDTO: Decodable {
    let id: String
}

private struct CryptoBarsDTO: Decodable {
    let bars: [String: [CryptoBarDTO]]?
}

private struct CryptoBarDTO: Decodable {
    let close: FlexDouble

    enum CodingKeys: String, CodingKey {
        case close = "c"
    }
}

private struct AssetDTO: Decodable {
    let symbol: String
}

private struct OrderRequest: Encodable {
    let symbol: String
    let side: String
    let type: String = "market"
    let timeInForce: String
    let notional: Double?
    let qty: Double?

    enum CodingKeys: String, CodingKey {
        case symbol, side, type, notional, qty
        case timeInForce = "time_in_force"
    }
}
