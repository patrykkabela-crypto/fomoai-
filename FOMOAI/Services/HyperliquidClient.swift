import Foundation

// MARK: - Wallet

/// A Hyperliquid account the engine watches. FOMO traders are ordinary
/// Hyperliquid accounts, so any FOMO profile wallet can be copied this way.
struct WatchedWallet: Identifiable, Codable, Hashable {
    var address: String
    var label: String
    var addedAt: Date

    var id: String { address }

    var shortAddress: String { HyperliquidClient.shortAddress(address) }

    var displayName: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? shortAddress : trimmed
    }
}

// MARK: - Errors

enum HyperliquidError: LocalizedError {
    case invalidAddress
    case http(Int, String)
    case badPayload(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            return "That doesn't look like a wallet address. Use 0x followed by 40 hex characters."
        case .http(let code, let body):
            return "Hyperliquid returned HTTP \(code). \(body)"
        case .badPayload(let detail):
            return "Could not read the Hyperliquid response. \(detail)"
        }
    }
}

// MARK: - Fills

/// One fill from Hyperliquid's `userFills` / `userFillsByTime` endpoints.
struct HLFill: Decodable, Hashable {
    let coin: String
    let px: String
    let sz: String
    let side: String
    let time: Int64
    let dir: String
    let closedPnl: String?
    let startPosition: String?
    let hash: String?
    let oid: Int64?
    let tid: Int64?
    let fee: String?

    var priceValue: Double { Double(px) ?? 0 }
    var sizeValue: Double { Double(sz) ?? 0 }
    var pnlValue: Double { Double(closedPnl ?? "") ?? 0 }
    var date: Date { Date(timeIntervalSince1970: TimeInterval(time) / 1000) }
    var isBuy: Bool { side.uppercased() == "B" }

    var identifier: String {
        if let tid, tid != 0 { return "hl-\(tid)" }
        if let hash, !hash.isEmpty, hash != "0x" + String(repeating: "0", count: 64) { return "hl-\(hash)" }
        return "hl-\(coin)-\(time)-\(oid ?? 0)"
    }
}

// MARK: - Account state

struct HLClearinghouseState: Decodable {
    struct MarginSummary: Decodable {
        let accountValue: String
        let totalNtlPos: String?
    }

    struct Leverage: Decodable {
        let type: String?
        let value: Int?
    }

    struct Position: Decodable {
        let coin: String
        let szi: String
        let entryPx: String?
        let positionValue: String?
        let unrealizedPnl: String?
        let leverage: Leverage?

        var size: Double { Double(szi) ?? 0 }
        var notional: Double { abs(Double(positionValue ?? "") ?? 0) }
        var entry: Double { Double(entryPx ?? "") ?? 0 }
        var leverageValue: Int { leverage?.value ?? 0 }
        var isLong: Bool { size > 0 }
    }

    struct AssetPosition: Decodable {
        let position: Position
        let type: String?
    }

    let marginSummary: MarginSummary
    let withdrawable: String?
    let assetPositions: [AssetPosition]

    var accountValue: Double { Double(marginSummary.accountValue) ?? 0 }
    var openPositions: [Position] { assetPositions.map(\.position).filter { $0.size != 0 } }
}

// MARK: - Leaderboard

/// One row from Hyperliquid's public stats leaderboard.
struct HLTraderSummary: Identifiable, Codable, Hashable {
    var address: String
    var displayName: String?
    var accountValue: Double
    var monthReturn: Double
    var monthPnL: Double
    var weekPnL: Double

    var id: String { address }

    var title: String {
        let trimmed = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? HyperliquidClient.shortAddress(address) : trimmed
    }
}

// MARK: - Client

/// Read-only client for Hyperliquid's public info API.
///
/// No key, login, or FOMO account is involved: positions and fills for any
/// address are published by Hyperliquid itself, which is exactly what the FOMO
/// app reads to draw a trader's perp activity.
struct HyperliquidClient {
    static let infoURL = URL(string: "https://api.hyperliquid.xyz/info")!
    static let leaderboardURL = URL(string: "https://stats-data.hyperliquid.xyz/Mainnet/leaderboard")!

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    // MARK: Address helpers

    /// Accepts `0x…`, a bare 40-char hex string, or text/URL that contains one.
    static func normalizeAddress(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }

        if let range = text.range(of: "0x") {
            text = String(text[range.lowerBound...].prefix(42))
        } else {
            text = "0x" + text
        }

        let hex = text.dropFirst(2)
        guard hex.count == 40, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return text
    }

    static func shortAddress(_ address: String) -> String {
        guard address.count > 12 else { return address }
        return String(address.prefix(6)) + "…" + String(address.suffix(4))
    }

    // MARK: Endpoints

    func clearinghouseState(address: String) async throws -> HLClearinghouseState {
        let data = try await info(["type": "clearinghouseState", "user": address])
        do {
            return try JSONDecoder().decode(HLClearinghouseState.self, from: data)
        } catch {
            throw HyperliquidError.badPayload(error.localizedDescription)
        }
    }

    func userFills(address: String, since: Date? = nil, aggregate: Bool = true) async throws -> [HLFill] {
        var body: [String: Any] = [
            "type": since == nil ? "userFills" : "userFillsByTime",
            "user": address,
            "aggregateByTime": aggregate
        ]
        if let since {
            body["startTime"] = Int64(since.timeIntervalSince1970 * 1000)
        }
        let data = try await info(body)
        do {
            return try JSONDecoder().decode([HLFill].self, from: data)
        } catch {
            throw HyperliquidError.badPayload(error.localizedDescription)
        }
    }

    /// Top accounts from Hyperliquid's public leaderboard.
    ///
    /// The raw file is large (±40 MB), so only the first `maxRows` entries are
    /// kept before JSON decoding.
    func leaderboard(maxRows: Int = 150) async throws -> [HLTraderSummary] {
        var request = URLRequest(url: Self.leaderboardURL)
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HyperliquidError.badPayload("No HTTP response from the leaderboard.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HyperliquidError.http(http.statusCode, "Leaderboard unavailable.")
        }

        let trimmed = Self.trimLeaderboard(data, maxRows: maxRows)
        let payload: LeaderboardPayload
        do {
            payload = try JSONDecoder().decode(LeaderboardPayload.self, from: trimmed)
        } catch {
            throw HyperliquidError.badPayload(error.localizedDescription)
        }
        return payload.leaderboardRows.compactMap(\.summary)
    }

    // MARK: Networking

    private func info(_ body: [String: Any]) async throws -> Data {
        var request = URLRequest(url: Self.infoURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HyperliquidError.badPayload("No HTTP response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw HyperliquidError.http(http.statusCode, String(text.prefix(160)))
        }
        return data
    }

    // MARK: Parsing helpers

    private struct LeaderboardPayload: Decodable {
        struct Row: Decodable {
            struct Window: Decodable {
                let name: String
                let pnl: Double
                let roi: Double

                init(from decoder: Decoder) throws {
                    var container = try decoder.unkeyedContainer()
                    name = try container.decode(String.self)
                    let stats = try container.decode(Stats.self)
                    pnl = Double(stats.pnl) ?? 0
                    roi = Double(stats.roi) ?? 0
                }

                private struct Stats: Decodable {
                    let pnl: String
                    let roi: String
                }
            }

            let ethAddress: String
            let accountValue: String
            let displayName: String?
            let windowPerformances: [Window]?

            var summary: HLTraderSummary? {
                let address = ethAddress.lowercased()
                guard address.hasPrefix("0x"), address.count == 42 else { return nil }
                let month = windowPerformances?.first { $0.name == "month" }
                let week = windowPerformances?.first { $0.name == "week" }
                return HLTraderSummary(
                    address: address,
                    displayName: displayName,
                    accountValue: Double(accountValue) ?? 0,
                    monthReturn: month?.roi ?? 0,
                    monthPnL: month?.pnl ?? 0,
                    weekPnL: week?.pnl ?? 0
                )
            }
        }

        let leaderboardRows: [Row]
    }

    /// Keeps the first `maxRows` leaderboard entries and closes the JSON cleanly.
    private static func trimLeaderboard(_ data: Data, maxRows: Int) -> Data {
        let keyMarker = Data("\"leaderboardRows\"".utf8)
        let braceMarker = Data("{".utf8)
        guard let keyRange = data.range(of: keyMarker),
              let braceRange = data.range(of: braceMarker, options: [], in: keyRange.upperBound..<data.endIndex) else {
            return data
        }
        let firstBrace = braceRange.lowerBound

        let rowMarker = Data("\"ethAddress\"".utf8)
        var searchStart = firstBrace
        var count = 0
        var cut: Data.Index?

        while count <= maxRows {
            guard let range = data.range(of: rowMarker, in: searchStart..<data.endIndex) else { break }
            count += 1
            if count == maxRows + 1 {
                cut = range.lowerBound
                break
            }
            searchStart = data.upperBound(of: range)
        }

        // Fewer rows than asked for: the original payload is already valid.
        guard let cut, cut > firstBrace else { return data }

        // Step back to the start of the object that owns the cut row.
        var rowStart = cut
        while rowStart > firstBrace {
            let previous = data.index(before: rowStart)
            if data[previous] == UInt8(ascii: "{") {
                rowStart = previous
                break
            }
            rowStart = previous
        }

        // Drop the trailing comma/whitespace left by the previous row.
        var end = rowStart
        while end > firstBrace {
            let previous = data.index(before: end)
            let byte = data[previous]
            if byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 || byte == 0x2C {
                end = previous
            } else {
                break
            }
        }

        var out = Data("{\"leaderboardRows\":[".utf8)
        out.append(contentsOf: data[firstBrace..<end])
        out.append(contentsOf: Data("]}".utf8))
        return out
    }
}

private extension Data {
    /// Returns the index just past `range`, clamped to `endIndex`.
    func upperBound(of range: Range<Data.Index>) -> Data.Index {
        range.upperBound < endIndex ? range.upperBound : endIndex
    }
}

// MARK: - Symbol mapping

/// Bridges Hyperliquid perp coins to Alpaca's tradable symbols.
enum SymbolMapper {
    /// 1000x contracts quote a different unit than the spot asset.
    private static let thousandX: Set<String> = ["KPEPE", "KSHIB", "KBONK", "KFLOKI", "KLUNC", "KDOGS"]

    /// Coins whose Alpaca ticker differs from the perp's display name.
    private static let overrides: [String: String] = [
        // MATIC migrated to POL 1:1; Alpaca lists the new ticker.
        "MATIC": "POL/USD"
    ]

    /// `BTC` → `BTC/USD`. Returns nil when Alpaca cannot express the contract.
    static func alpacaSymbol(for coin: String) -> String? {
        let base = coin.trimmingCharacters(in: .whitespaces).uppercased()
        guard (2...12).contains(base.count) else { return nil }
        // Reject spot index names like "@272" and anything non-ticker-like.
        guard base.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        if thousandX.contains(base) { return nil }
        return overrides[base] ?? "\(base)/USD"
    }

    /// `BTC/USD`, `btcusd`, and `BTC-USD` all compare equal.
    static func normalized(_ symbol: String) -> String {
        symbol
            .uppercased()
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "-", with: "")
    }

    static func isCrypto(_ symbol: String) -> Bool {
        symbol.contains("/")
    }

    /// Alpaca crypto orders size in whole units, so floors to 8 decimals.
    static func cryptoQuantity(notional: Double, price: Double) -> Double {
        guard price > 0, notional > 0 else { return 0 }
        let raw = notional / price
        return (raw * 100_000_000).rounded(.down) / 100_000_000
    }
}
