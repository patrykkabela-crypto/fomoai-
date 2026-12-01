import Foundation

// MARK: - Market read

/// A compact view of one pair, computed from real Alpaca candles.
struct AIMarket: Hashable {
    var symbol: String
    var price: Double
    var dayChange: Double
    var fast: Double
    var slow: Double
    var volatility: Double

    /// Fast vs slow moving average, in percent.
    var trend: Double { slow > 0 ? (fast / slow - 1) * 100 : 0 }

    var isUptrend: Bool { trend > 0.05 && dayChange > -0.03 }
    var isDumping: Bool { trend < -0.05 || dayChange < -0.06 }
}

struct AIDecision: Hashable, Identifiable {
    enum Action: String, Codable, Hashable {
        case buy, sell

        var label: String { self == .buy ? "Buy" : "Sell" }
        var side: TradeSide { self == .buy ? .buy : .sell }
    }

    var symbol: String
    var action: Action

    /// Buys: share of equity to deploy (0.05–0.15).
    /// Sells: share of the existing position to close (0.25–1.0).
    var weight: Double
    var reason: String

    var id: String { symbol + action.rawValue }
}

enum AIBot {
    static let traderID = "ai-bot"
    static let traderName = "FOMO AI Bot"

    /// Liquid pairs that exist on Alpaca's crypto venue. Anything the venue
    /// does not list is filtered out before a single order is built.
    static let universe = [
        "BTC/USD", "ETH/USD", "SOL/USD", "LINK/USD",
        "AVAX/USD", "LTC/USD", "DOGE/USD", "XRP/USD"
    ]

    // MARK: - Market read

    static func markets(from closes: [String: [Double]]) -> [AIMarket] {
        closes.compactMap { symbol, values -> AIMarket? in
            guard let price = values.last, price > 0, values.count >= 8 else { return nil }

            let fastSlice = values.suffix(6)
            let slowSlice = values.suffix(24)
            let fast = fastSlice.reduce(0, +) / Double(fastSlice.count)
            let slow = slowSlice.reduce(0, +) / Double(slowSlice.count)

            let referenceIndex = max(values.count - 25, 0)
            let reference = values[referenceIndex]
            let change = reference > 0 ? price / reference - 1 : 0

            return AIMarket(
                symbol: symbol,
                price: price,
                dayChange: change,
                fast: fast,
                slow: slow,
                volatility: volatility(values)
            )
        }
        .sorted { $0.symbol < $1.symbol }
    }

    /// Standard deviation of hourly returns, annualised-ish for ranking.
    private static func volatility(_ values: [Double]) -> Double {
        guard values.count > 2 else { return 0 }
        var returns: [Double] = []
        for index in 1..<values.count {
            let previous = values[index - 1]
            guard previous > 0 else { continue }
            returns.append(values[index] / previous - 1)
        }
        guard returns.count > 1 else { return 0 }
        let mean = returns.reduce(0, +) / Double(returns.count)
        let variance = returns.reduce(0) { $0 + pow($1 - mean, 2) } / Double(returns.count - 1)
        return sqrt(variance) * 100
    }

    // MARK: - Decide

    static func decide(
        markets: [AIMarket],
        positions: [BrokerPosition],
        equity: Double,
        settings: CopySettings,
        config: AIConfig,
        key: String?
    ) async -> (decisions: [AIDecision], summary: String, source: String) {
        guard !markets.isEmpty, equity > 0 else {
            return ([], "Not enough market data to make a call.", "Market data")
        }

        if config.useCloud, let key, !key.isEmpty {
            let roster = markets.map { market in
                String(
                    format: "%@ price=%.4f 24h=%+.2f%% trend=%+.2f%% vol=%.2f%%",
                    market.symbol, market.price, market.dayChange * 100, market.trend, market.volatility
                )
            }.joined(separator: "\n")

            let held = positions.isEmpty
                ? "none"
                : positions.map { "\($0.symbol) \(Fmt.money($0.marketValue))" }.joined(separator: ", ")

            let system = """
            You are the decision engine of a crypto trading bot running on Alpaca spot.
            Long-only, no leverage, no shorting, crypto only. You trade at most 3 symbols.
            Reply with JSON only, no prose, no markdown:
            {"picks":[{"symbol":"BTC/USD","action":"buy","weight":0.10,"reason":"one short sentence"}],"summary":"one sentence"}
            Rules:
            - use only the symbols listed by the user;
            - "buy" weight is the share of equity, between 0.05 and 0.15;
            - "sell" weight is the share of an existing position to close, between 0.25 and 1.0;
            - never sell a symbol the account does not hold;
            - if nothing is worth trading, return an empty picks array;
            - prefer fewer, higher-conviction trades; respect the trend and avoid buying a dump.
            """

            let prompt = """
            Equity: \(Fmt.money(equity))
            Max per position: \(Int(settings.maxPositionPercent * 100))% · max exposure \(Int(settings.maxTotalExposure * 100))%
            Open positions: \(held)

            Markets (hourly candles, 24h change, 6h vs 24h average):
            \(roster)
            """

            if let text = try? await AIService.complete(system: system, user: prompt, config: config, key: key),
               let parsed = parse(text) {
                let clean = sanitize(parsed.picks, markets: markets, positions: positions, settings: settings)
                return (clean, parsed.summary, "AI · \(config.model)")
            }
        }

        return heuristic(markets: markets, positions: positions, settings: settings)
    }

    // MARK: - Fallback strategy

    /// Deterministic momentum strategy: the bot still trades if no AI key is
    /// configured, so the engine is never a dead button.
    static func heuristic(
        markets: [AIMarket],
        positions: [BrokerPosition],
        settings: CopySettings
    ) -> (decisions: [AIDecision], summary: String, source: String) {
        var picks: [AIDecision] = []

        let held = Set(positions.map { SymbolMapper.normalized($0.symbol) })
        for market in markets where held.contains(SymbolMapper.normalized(market.symbol)) && market.isDumping {
            picks.append(AIDecision(
                symbol: market.symbol,
                action: .sell,
                weight: 1.0,
                reason: "Trend turned down (\(String(format: "%+.1f", market.trend))%), closing the position."
            ))
        }

        let buys = markets
            .filter { $0.isUptrend }
            .sorted { ($0.trend - 0.5 * $0.volatility) > ($1.trend - 0.5 * $1.volatility) }
            .prefix(2)

        for market in buys where !held.contains(SymbolMapper.normalized(market.symbol)) {
            picks.append(AIDecision(
                symbol: market.symbol,
                action: .buy,
                weight: 0.10,
                reason: "Uptrend (\(String(format: "%+.1f", market.trend))%) with positive 24h momentum."
            ))
        }

        let summary = picks.isEmpty
            ? "No setup worth taking; the bot is staying in cash."
            : "Momentum plan: \(picks.map { "\($0.action.label) \($0.symbol)" }.joined(separator: ", "))."

        return (Array(picks.prefix(3)), summary, "On-device momentum")
    }

    // MARK: - Parsing

    struct Plan: Decodable {
        struct Pick: Decodable {
            let symbol: String
            let action: String
            let weight: Double?
            let reason: String?
        }

        let picks: [Pick]?
        let summary: String?
    }

    static func parse(_ text: String) -> (picks: [AIDecision], summary: String)? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end else { return nil }
        let json = String(text[start...end])
        guard let data = json.data(using: .utf8),
              let plan = try? JSONDecoder().decode(Plan.self, from: data) else { return nil }

        let picks: [AIDecision] = (plan.picks ?? []).compactMap { pick in
            guard let action = AIDecision.Action(rawValue: pick.action.lowercased()) else { return nil }
            return AIDecision(
                symbol: pick.symbol.uppercased(),
                action: action,
                weight: pick.weight ?? 0.10,
                reason: (pick.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        let summary = (plan.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (picks, summary.isEmpty ? "AI plan ready." : summary)
    }

    /// Keeps only trades the broker and the risk settings can actually honour.
    static func sanitize(
        _ picks: [AIDecision],
        markets: [AIMarket],
        positions: [BrokerPosition],
        settings: CopySettings
    ) -> [AIDecision] {
        let tradable = Set(markets.map { SymbolMapper.normalized($0.symbol) })
        let held = Set(positions.map { SymbolMapper.normalized($0.symbol) })
        var seen = Set<String>()
        var clean: [AIDecision] = []

        for pick in picks {
            let key = SymbolMapper.normalized(pick.symbol)
            guard tradable.contains(key) else { continue }
            guard !seen.contains(key) else { continue }

            switch pick.action {
            case .buy:
                guard !held.contains(key) else { continue }
                let weight = min(max(pick.weight, 0.05), max(settings.maxPositionPercent, 0.05))
                clean.append(AIDecision(symbol: pick.symbol, action: .buy, weight: weight, reason: pick.reason))
            case .sell:
                guard held.contains(key) else { continue }
                let weight = min(max(pick.weight, 0.25), 1.0)
                clean.append(AIDecision(symbol: pick.symbol, action: .sell, weight: weight, reason: pick.reason))
            }

            seen.insert(key)
            if clean.count == 3 { break }
        }

        return clean
    }
}
