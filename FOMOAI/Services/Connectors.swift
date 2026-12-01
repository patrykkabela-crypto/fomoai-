import Foundation

/// A source of FOMO traders and their trades.
///
/// FOMO (the App Store app) does not expose a public API, so the app ships with
/// three interchangeable connectors: a simulated feed, a manual importer, and a
/// user-hosted bridge that can be pointed at any endpoint that mirrors FOMO data.
@MainActor
protocol FOMOConnecting: AnyObject {
    var title: String { get }
    var subtitle: String { get }
    func loadTraders() async throws -> [Trader]
    func recentTrades(limit: Int) async throws -> [TraderTrade]
    func pollNewTrades(since: Date) async throws -> [TraderTrade]
}

// MARK: - Demo

@MainActor
final class DemoFOMOConnector: FOMOConnecting {
    let title = "FOMO Demo Feed"
    let subtitle = "Simulated traders · new fills stream while the app is open"

    private var rng = SeededGenerator(seed: UInt64(Date().timeIntervalSince1970))
    private var trades: [TraderTrade]

    init() {
        trades = DemoData.seedTrades()
    }

    func loadTraders() async throws -> [Trader] {
        DemoData.traders
    }

    func recentTrades(limit: Int) async throws -> [TraderTrade] {
        Array(trades.sorted { $0.executedAt > $1.executedAt }.prefix(limit))
    }

    func pollNewTrades(since: Date) async throws -> [TraderTrade] {
        if rng.double(in: 0...1) < 0.5 {
            trades.append(DemoData.randomTrade(rng: &rng))
        }
        return trades
            .filter { $0.executedAt > since }
            .sorted { $0.executedAt < $1.executedAt }
    }
}

// MARK: - Imported

@MainActor
final class ImportedFOMOConnector: FOMOConnecting {
    let title = "Imported FOMO Data"
    let subtitle = "Trades you pasted, imported, or scanned"

    private let traders: [Trader]
    private let trades: [TraderTrade]

    init(traders: [Trader], trades: [TraderTrade]) {
        self.traders = traders
        self.trades = trades
    }

    func loadTraders() async throws -> [Trader] {
        traders
    }

    func recentTrades(limit: Int) async throws -> [TraderTrade] {
        Array(trades.sorted { $0.executedAt > $1.executedAt }.prefix(limit))
    }

    func pollNewTrades(since: Date) async throws -> [TraderTrade] {
        trades.filter { $0.executedAt > since }
    }
}

// MARK: - Bridge

enum BridgeError: LocalizedError {
    case badURL
    case http(Int)
    case badPayload

    var errorDescription: String? {
        switch self {
        case .badURL: return "Add a valid bridge URL in FOMO Connect."
        case .http(let code): return "Bridge returned HTTP \(code)."
        case .badPayload: return "Bridge response did not match the expected schema."
        }
    }
}

/// Talks to a small server you host. Expected endpoints:
///   GET /traders  -> { "traders": [...] }
///   GET /trades?since=ISO8601&limit=50 -> { "trades": [...] }
/// See README for the full JSON contract.
@MainActor
final class BridgeFOMOConnector: FOMOConnecting {
    let title = "FOMO API Bridge"
    let subtitle = "Your own endpoint mirroring FOMO"

    private let baseURL: String
    private let token: String
    private let session: URLSession

    init(baseURL: String, token: String) {
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = token
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: config)
    }

    func loadTraders() async throws -> [Trader] {
        let json = try await get(path: "traders", query: [])
        let items = Self.array(from: json, key: "traders")
        return items.compactMap(Self.trader(from:))
    }

    func recentTrades(limit: Int) async throws -> [TraderTrade] {
        let json = try await get(path: "trades", query: [URLQueryItem(name: "limit", value: String(limit))])
        let items = Self.array(from: json, key: "trades")
        return items.compactMap { Self.trade(from: $0) }.sorted { $0.executedAt > $1.executedAt }
    }

    func pollNewTrades(since: Date) async throws -> [TraderTrade] {
        let formatter = ISO8601DateFormatter()
        let json = try await get(path: "trades", query: [
            URLQueryItem(name: "since", value: formatter.string(from: since)),
            URLQueryItem(name: "limit", value: "100")
        ])
        let items = Self.array(from: json, key: "trades")
        return items.compactMap { Self.trade(from: $0) }.sorted { $0.executedAt < $1.executedAt }
    }

    // MARK: Networking

    private func get(path: String, query: [URLQueryItem]) async throws -> Any {
        guard !baseURL.isEmpty,
              var components = URLComponents(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/" + path) else {
            throw BridgeError.badURL
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw BridgeError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    // MARK: Parsing

    private static func array(from json: Any, key: String) -> [[String: Any]] {
        if let dict = json as? [String: Any], let items = dict[key] as? [[String: Any]] {
            return items
        }
        if let items = json as? [[String: Any]] {
            return items
        }
        return []
    }

    private static func trader(from dict: [String: Any]) -> Trader? {
        guard let name = (dict["name"] as? String) ?? (dict["handle"] as? String) else { return nil }
        let handle = ImportParser.normalizeHandle((dict["handle"] as? String) ?? name)
        let id = (dict["id"] as? String) ?? ("bridge-" + ImportParser.slug(handle))
        let rawRisk = Int(double(dict["risk_score"] ?? dict["riskScore"]))
        let risk = rawRisk == 0 ? 3 : max(1, min(5, rawRisk))

        return Trader(
            id: id,
            name: name,
            handle: handle,
            bio: (dict["bio"] as? String) ?? "Synced from your FOMO bridge.",
            strategy: (dict["strategy"] as? String) ?? "FOMO",
            ytdReturn: double(dict["ytd_return"] ?? dict["ytdReturn"]),
            monthReturn: double(dict["month_return"] ?? dict["monthReturn"]),
            winRate: double(dict["win_rate"] ?? dict["winRate"]),
            maxDrawdown: double(dict["max_drawdown"] ?? dict["maxDrawdown"]),
            followers: Int(double(dict["followers"])),
            riskScore: risk,
            sparkline: (dict["sparkline"] as? [Double]) ?? [0, 0.01, 0.005, 0.02],
            symbols: (dict["symbols"] as? [String]) ?? [],
            source: .bridge,
            updatedAt: .now
        )
    }

    private static func trade(from dict: [String: Any]) -> TraderTrade? {
        guard let symbol = (dict["symbol"] as? String)?.uppercased() else { return nil }
        let sideString = ((dict["side"] as? String) ?? "buy").lowercased()
        let side: TradeSide = (sideString == "sell" || sideString == "s") ? .sell : .buy
        let qty = double(dict["qty"] ?? dict["quantity"])
        let price = double(dict["price"])
        let dateString = (dict["executed_at"] as? String) ?? (dict["date"] as? String) ?? ""
        let date = DateParser.parse(dateString) ?? .now
        let traderID = (dict["trader_id"] as? String) ?? (dict["traderID"] as? String) ?? "bridge-unknown"

        return TraderTrade(
            id: (dict["id"] as? String) ?? UUID().uuidString,
            traderID: traderID,
            symbol: symbol,
            side: side,
            quantity: qty,
            price: price,
            executedAt: date,
            note: dict["note"] as? String
        )
    }

    private static func double(_ value: Any?) -> Double {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let string = value as? String { return Double(string.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")) ?? 0 }
        return 0
    }
}
