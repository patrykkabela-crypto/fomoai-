import Foundation

/// Directions Hyperliquid uses for perp activity (spot fills excluded).
private let perpDirections: Set<String> = [
    "Open Long", "Close Long", "Open Short", "Close Short", "Long > Short", "Short > Long"
]

/// Copies traders by watching their Hyperliquid accounts.
///
/// FOMO routes perp trading through Hyperliquid, and Hyperliquid publishes
/// every account's positions and fills through its public info API. That means
/// a FOMO trader can be followed by wallet address alone - no FOMO login,
/// password, or private endpoint is ever used.
@MainActor
final class HyperliquidFOMOConnector: FOMOConnecting {
    let title = "FOMO Wallets · Hyperliquid"
    let subtitle = "Live perp fills from wallets you watch"

    private let client: HyperliquidClient
    private let wallets: [WatchedWallet]

    init(wallets: [WatchedWallet]) {
        self.wallets = wallets
        self.client = HyperliquidClient()
    }

    // MARK: - Traders

    func loadTraders() async throws -> [Trader] {
        guard !wallets.isEmpty else { return [] }
        var traders: [Trader] = []

        for batch in wallets.chunked(into: 4) {
            // Each batch runs off the main actor; failures on one wallet never
            // hide the rest of the copy book.
            let partial = await withTaskGroup(of: Trader?.self) { group in
                for wallet in batch {
                    group.addTask {
                        await Self.profile(for: wallet)
                    }
                }
                var collected: [Trader] = []
                for await trader in group {
                    if let trader { collected.append(trader) }
                }
                return collected
            }
            traders.append(contentsOf: partial)
        }

        return traders.sorted { $0.score > $1.score }
    }

    private nonisolated static func profile(for wallet: WatchedWallet) async -> Trader? {
        let client = HyperliquidClient()
        let state = try? await client.clearinghouseState(address: wallet.address)
        let fills = (try? await client.userFills(address: wallet.address)) ?? []

        let perpFills = fills.filter { perpDirections.contains($0.dir) }
        let accountValue = state?.accountValue ?? 0

        let positions = state?.openPositions ?? []
        let now = Date.now
        let monthStart = now.addingTimeInterval(-30 * 86_400)
        let monthFills = perpFills.filter { $0.date > monthStart }
        let closedMonth = monthFills.filter { $0.dir.contains("Close") }
        let closedAll = perpFills.filter { $0.dir.contains("Close") }

        let wins = closedMonth.filter { $0.pnlValue > 0 }.count
        let winRate = closedMonth.isEmpty ? 0 : Double(wins) / Double(closedMonth.count)

        let monthPnL = closedMonth.reduce(0) { $0 + $1.pnlValue }
        let realizedPnL = closedAll.reduce(0) { $0 + $1.pnlValue }

        let capital = accountValue > 1_000 ? accountValue : max(abs(realizedPnL), 10_000)
        let monthReturn = min(max(monthPnL / capital, -3), 3)
        let allTimeReturn = min(max(realizedPnL / capital, -3), 3)

        let drawdown = maxDrawdown(of: closedAll, capital: capital)

        let coins = Set(positions.map(\.coin) + monthFills.prefix(120).map(\.coin))
        let symbols = coins.compactMap { SymbolMapper.alpacaSymbol(for: $0) }.sorted()

        let leverage = positions.isEmpty
            ? 0
            : positions.map(\.leverageValue).reduce(0, +) / positions.count

        let risk: Int
        switch leverage {
        case 0: risk = 3
        case 1...3: risk = 2
        case 4...9: risk = 3
        case 10...19: risk = 4
        default: risk = 5
        }

        let longs = positions.filter { $0.isLong }.count
        let shorts = positions.count - longs
        let bias: String
        if positions.isEmpty {
            bias = "Flat"
        } else if shorts == 0 {
            bias = "Long"
        } else if longs == 0 {
            bias = "Short"
        } else {
            bias = "Mixed"
        }

        let name = wallet.displayName
        let winText = closedMonth.isEmpty
            ? "no closed fills yet."
            : "\(Fmt.percent(winRate, signed: false, decimals: 0)) win rate."
        let bio = [
            "\(positions.count) open perp position\(positions.count == 1 ? "" : "s") · \(Fmt.compactMoney(accountValue)) account.",
            "\(closedMonth.count) closed fills in the last 30 days, \(winText)",
            "Read from Hyperliquid's public API. Past performance does not predict future results."
        ].joined(separator: " ")

        return Trader(
            id: wallet.address,
            name: name,
            handle: wallet.shortAddress,
            bio: bio,
            strategy: "Perps · \(bias)",
            ytdReturn: allTimeReturn,
            monthReturn: monthReturn,
            winRate: winRate,
            maxDrawdown: drawdown,
            followers: 0,
            riskScore: risk,
            sparkline: sparkline(of: closedMonth, capital: capital, now: now),
            symbols: symbols,
            source: .hyperliquid,
            updatedAt: now,
            accountValue: accountValue
        )
    }

    private nonisolated static func maxDrawdown(of fills: [HLFill], capital: Double) -> Double {
        guard !fills.isEmpty, capital > 0 else { return 0 }
        var peak = 0.0
        var cumulative = 0.0
        var worst = 0.0
        for fill in fills.sorted(by: { $0.time < $1.time }) {
            cumulative += fill.pnlValue
            peak = max(peak, cumulative)
            worst = max(worst, peak - cumulative)
        }
        return min(worst / capital, 0.9)
    }

    private nonisolated static func sparkline(of fills: [HLFill], capital: Double, now: Date) -> [Double] {
        let buckets = 24
        let window: TimeInterval = 30 * 86_400
        var sums = Array(repeating: 0.0, count: buckets)
        let start = now.addingTimeInterval(-window)

        for fill in fills where fill.time > 0 {
            let offset = fill.date.timeIntervalSince(start) / window
            guard offset >= 0, offset < 1 else { continue }
            let index = min(buckets - 1, Int(offset * Double(buckets)))
            sums[index] += fill.pnlValue
        }

        var cumulative = 0.0
        let denominator = capital > 0 ? capital : 10_000
        return sums.map { value in
            cumulative += value
            return cumulative / denominator
        }
    }

    // MARK: - Trades

    func recentTrades(limit: Int) async throws -> [TraderTrade] {
        var trades: [TraderTrade] = []
        for wallet in wallets {
            let fills = (try? await client.userFills(address: wallet.address)) ?? []
            trades.append(contentsOf: Self.trades(from: fills, traderID: wallet.address))
        }
        return Array(trades.sorted { $0.executedAt > $1.executedAt }.prefix(limit))
    }

    func pollNewTrades(since: Date) async throws -> [TraderTrade] {
        var trades: [TraderTrade] = []
        var firstError: Error?
        var successes = 0

        for wallet in wallets {
            do {
                // Two seconds of overlap protects against clock skew; copy events
                // are de-duplicated by fill id.
                let fills = try await client.userFills(
                    address: wallet.address,
                    since: since.addingTimeInterval(-2)
                )
                successes += 1
                trades.append(contentsOf: Self.trades(from: fills, traderID: wallet.address))
            } catch {
                if firstError == nil { firstError = error }
            }
        }

        if successes == 0, let firstError { throw firstError }
        return Array(trades.sorted { $0.executedAt < $1.executedAt }.prefix(200))
    }

    /// Maps Hyperliquid fills onto broker-shaped trades.
    ///
    /// Short entries and covers are still surfaced (so the feed is honest about
    /// what the trader did) but carry an intent the copy engine refuses, since
    /// Alpaca paper crypto is spot-only.
    nonisolated static func trades(from fills: [HLFill], traderID: String) -> [TraderTrade] {
        fills.compactMap { fill in
            guard let shape = shape(for: fill) else { return nil }
            guard let symbol = SymbolMapper.alpacaSymbol(for: fill.coin) else { return nil }
            guard fill.sizeValue > 0, fill.priceValue > 0 else { return nil }

            // Share of the trader's position this exit closed, when known.
            var fraction: Double?
            if fill.dir.hasPrefix("Close"),
               let start = Double(fill.startPosition ?? ""),
               abs(start) > 0 {
                fraction = min(1, abs(fill.sizeValue) / abs(start))
            }

            return TraderTrade(
                id: fill.identifier,
                traderID: traderID,
                symbol: symbol,
                side: shape.side,
                quantity: fill.sizeValue,
                price: fill.priceValue,
                executedAt: fill.date,
                note: fill.dir,
                intent: shape.intent,
                positionFraction: fraction
            )
        }
    }

    private nonisolated static func shape(for fill: HLFill) -> (side: TradeSide, intent: TradeIntent)? {
        switch fill.dir {
        case "Open Long": return (.buy, .openLong)
        case "Close Long": return (.sell, .closeLong)
        case "Open Short": return (.sell, .openShort)
        case "Close Short": return (.buy, .closeShort)
        case "Long > Short": return (.sell, .openShort)
        case "Short > Long": return (.buy, .openLong)
        case "Buy": return (.buy, .spot)
        case "Sell": return (.sell, .spot)
        default: return nil
        }
    }
}

// MARK: - Helpers

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, !isEmpty else { return [] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
