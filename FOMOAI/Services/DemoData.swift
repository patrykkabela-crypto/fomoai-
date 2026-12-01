import Foundation

/// Bundled fake FOMO traders used by the demo connector.
enum DemoData {
    static let traders: [Trader] = [
        Trader(
            id: "t-maya",
            name: "Maya Chen",
            handle: "@mayatrades",
            bio: "Momentum trader. Buys strength, cuts losers fast, runs concentrated tech books.",
            strategy: "Momentum",
            ytdReturn: 0.384,
            monthReturn: 0.092,
            winRate: 0.64,
            maxDrawdown: 0.128,
            followers: 18_400,
            riskScore: 3,
            sparkline: curve(seed: 11, drift: 0.0128, vol: 0.014),
            symbols: ["NVDA", "TSLA", "AMD", "PLTR", "COIN", "META"],
            source: .demo,
            updatedAt: .now
        ),
        Trader(
            id: "t-dre",
            name: "Dre Willis",
            handle: "@dretrades",
            bio: "Swing trader focused on mega-cap tech. Holds 3–10 days around catalysts.",
            strategy: "Swing",
            ytdReturn: 0.521,
            monthReturn: 0.118,
            winRate: 0.58,
            maxDrawdown: 0.194,
            followers: 32_700,
            riskScore: 4,
            sparkline: curve(seed: 23, drift: 0.0174, vol: 0.022),
            symbols: ["AAPL", "MSFT", "AMZN", "GOOGL", "NFLX"],
            source: .demo,
            updatedAt: .now
        ),
        Trader(
            id: "t-kenji",
            name: "Kenji Sato",
            handle: "@kenjiswing",
            bio: "Mean reversion on index ETFs. Small position sizes, high hit rate.",
            strategy: "Mean Reversion",
            ytdReturn: 0.213,
            monthReturn: 0.041,
            winRate: 0.71,
            maxDrawdown: 0.082,
            followers: 9_800,
            riskScore: 2,
            sparkline: curve(seed: 37, drift: 0.0071, vol: 0.008),
            symbols: ["SPY", "QQQ", "IWM", "JPM", "XOM"],
            source: .demo,
            updatedAt: .now
        ),
        Trader(
            id: "t-priya",
            name: "Priya Nair",
            handle: "@priyapicks",
            bio: "Dividend compounder. Buys quality at fair prices and rarely sells.",
            strategy: "Dividend Growth",
            ytdReturn: 0.146,
            monthReturn: 0.022,
            winRate: 0.76,
            maxDrawdown: 0.061,
            followers: 7_400,
            riskScore: 1,
            sparkline: curve(seed: 41, drift: 0.0049, vol: 0.005),
            symbols: ["KO", "JNJ", "PG", "VZ", "O", "MCD"],
            source: .demo,
            updatedAt: .now
        ),
        Trader(
            id: "t-luca",
            name: "Luca Moretti",
            handle: "@lucaleverage",
            bio: "High-beta degenerate. Big swings, big drawdowns. Size accordingly.",
            strategy: "High Volatility",
            ytdReturn: 0.872,
            monthReturn: 0.204,
            winRate: 0.49,
            maxDrawdown: 0.412,
            followers: 45_100,
            riskScore: 5,
            sparkline: curve(seed: 59, drift: 0.0291, vol: 0.048),
            symbols: ["SOFI", "RIVN", "HOOD", "MARA", "GME", "AI"],
            source: .demo,
            updatedAt: .now
        ),
        Trader(
            id: "t-sam",
            name: "Sam Okafor",
            handle: "@samsells",
            bio: "Intraday scalper. High turnover, tight stops, posts every fill.",
            strategy: "Short-Term",
            ytdReturn: 0.298,
            monthReturn: 0.067,
            winRate: 0.61,
            maxDrawdown: 0.155,
            followers: 21_300,
            riskScore: 3,
            sparkline: curve(seed: 71, drift: 0.0099, vol: 0.017),
            symbols: ["SPY", "TSLA", "NVDA", "AMD", "MSTR"],
            source: .demo,
            updatedAt: .now
        )
    ]

    static let basePrices: [String: Double] = [
        "NVDA": 182.40, "TSLA": 421.10, "AMD": 168.30, "PLTR": 74.20,
        "COIN": 312.50, "META": 612.80, "AAPL": 242.30, "MSFT": 468.90,
        "AMZN": 231.40, "GOOGL": 198.60, "NFLX": 918.20, "SPY": 604.30,
        "QQQ": 528.70, "IWM": 232.10, "JPM": 248.90, "XOM": 121.40,
        "KO": 62.80, "JNJ": 156.20, "PG": 171.50, "VZ": 42.30,
        "O": 57.10, "MCD": 298.40, "SOFI": 16.80, "RIVN": 14.20,
        "HOOD": 38.90, "MARA": 22.60, "GME": 28.40, "AI": 34.70,
        "MSTR": 412.60
    ]

    static func price(for symbol: String) -> Double {
        basePrices[symbol] ?? 100
    }

    static func seedTrades() -> [TraderTrade] {
        var rng = SeededGenerator(seed: 2_026_1129)
        var trades: [TraderTrade] = []

        for trader in traders {
            for index in 0..<3 {
                let symbol = trader.symbols.randomElement(using: &rng) ?? "SPY"
                let base = price(for: symbol)
                let price = base * rng.double(in: 0.97...1.03)
                let qty = (rng.double(in: 2...30) * 4).rounded() / 4
                let side: TradeSide = rng.double(in: 0...1) < 0.7 ? .buy : .sell
                let daysAgo = Double(index * 2 + Int(rng.double(in: 0...1.8)))
                let date = Date().addingTimeInterval(-daysAgo * 86_400 - rng.double(in: 0...7_200))
                trades.append(
                    TraderTrade(
                        id: "seed-\(trader.id)-\(index)",
                        traderID: trader.id,
                        symbol: symbol,
                        side: side,
                        quantity: qty,
                        price: (price * 100).rounded() / 100,
                        executedAt: date,
                        note: nil
                    )
                )
            }
        }
        return trades.sorted { $0.executedAt > $1.executedAt }
    }

    static func randomTrade(rng: inout SeededGenerator) -> TraderTrade {
        let trader = traders.randomElement(using: &rng) ?? traders[0]
        let symbol = trader.symbols.randomElement(using: &rng) ?? "SPY"
        let base = price(for: symbol)
        let price = base * rng.double(in: 0.98...1.02)
        let qty = (rng.double(in: 1...40) * 4).rounded() / 4
        let side: TradeSide = rng.double(in: 0...1) < 0.68 ? .buy : .sell

        return TraderTrade(
            id: UUID().uuidString,
            traderID: trader.id,
            symbol: symbol,
            side: side,
            quantity: qty,
            price: (price * 100).rounded() / 100,
            executedAt: .now,
            note: "Live demo fill"
        )
    }

    private static func curve(seed: UInt64, drift: Double, vol: Double, points: Int = 32) -> [Double] {
        var rng = SeededGenerator(seed: seed)
        var value = 0.0
        var result: [Double] = [0]
        for _ in 1..<points {
            value += drift + rng.double(in: -vol...vol)
            result.append(value)
        }
        return result
    }
}
