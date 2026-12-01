import Foundation
import SwiftUI

// MARK: - Enums

enum TradeSide: String, Codable, CaseIterable, Hashable, Identifiable {
    case buy, sell

    var id: String { rawValue }
    var label: String { self == .buy ? "Buy" : "Sell" }
    var icon: String { self == .buy ? "arrow.up.right" : "arrow.down.right" }
    var tint: Color { self == .buy ? .positive : .negative }
}

enum TraderSource: String, Codable, Hashable {
    case demo, hyperliquid, imported, bridge
}

enum ConnectorMode: String, Codable, CaseIterable, Hashable, Identifiable {
    // Real data first: `.hyperliquid` is the default and the first choice users
    // see, `.demo` is a sandbox for testing the UI and is never preselected.
    case hyperliquid, imported, bridge, demo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hyperliquid: return "FOMO Wallets · Hyperliquid"
        case .imported: return "Import from FOMO"
        case .bridge: return "FOMO API Bridge"
        case .demo: return "Demo · simulated data"
        }
    }

    var subtitle: String {
        switch self {
        case .hyperliquid: return "Watch real FOMO trader wallets and copy their live perp fills."
        case .imported: return "Paste trades, import a CSV/JSON, or scan a screenshot."
        case .bridge: return "Connect your own endpoint that mirrors your FOMO data."
        case .demo: return "Fake traders and fake fills, for testing the UI. No real data is used."
        }
    }

    /// Demo is an explicit opt-in sandbox, never a default.
    var isDemo: Bool { self == .demo }

    var icon: String {
        switch self {
        case .hyperliquid: return "bolt.horizontal.circle.fill"
        case .imported: return "square.and.arrow.down"
        case .bridge: return "link"
        case .demo: return "sparkles"
        }
    }
}

/// What the engine does every cycle. Copy mirrors real wallets; AI reads the
/// market itself and decides what to trade.
enum BotEngine: String, Codable, CaseIterable, Hashable, Identifiable {
    case copy, ai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: return "Copy traders"
        case .ai: return "AI bot"
        }
    }

    var subtitle: String {
        switch self {
        case .copy: return "Mirror the fills of the wallets you follow."
        case .ai: return "The bot reads real candles and picks its own longs."
        }
    }

    var icon: String {
        switch self {
        case .copy: return "person.2.fill"
        case .ai: return "brain.head.profile"
        }
    }
}

enum CopyStatus: String, Codable, Hashable {
    case executed, dryRun, skipped, failed

    var label: String {
        switch self {
        case .executed: return "Executed"
        case .dryRun: return "Simulated"
        case .skipped: return "Skipped"
        case .failed: return "Failed"
        }
    }

    var icon: String {
        switch self {
        case .executed: return "checkmark.circle.fill"
        case .dryRun: return "eye.circle.fill"
        case .skipped: return "minus.circle.fill"
        case .failed: return "xmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .executed: return .positive
        case .dryRun: return .lime
        case .skipped: return .textSecondary
        case .failed: return .negative
        }
    }
}

// MARK: - Trader

struct Trader: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var handle: String
    var bio: String
    var strategy: String
    var ytdReturn: Double
    var monthReturn: Double
    var winRate: Double
    var maxDrawdown: Double
    var followers: Int
    var riskScore: Int
    var sparkline: [Double]
    var symbols: [String]
    var source: TraderSource
    var updatedAt: Date

    /// Hyperliquid account equity, when the trader comes from a watched wallet.
    var accountValue: Double? = nil

    var initials: String {
        let parts = name.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }

    var riskLabel: String {
        let labels = ["", "Low", "Moderate", "Elevated", "High", "Extreme"]
        return labels[min(max(riskScore, 1), 5)]
    }

    var riskTint: Color {
        switch riskScore {
        case 1, 2: return .positive
        case 3: return .lime
        case 4: return .orange
        default: return .negative
        }
    }

    /// Simple risk-adjusted score used by the quant fallback planner.
    var score: Double {
        let raw = monthReturn * 45 + ytdReturn * 25 + winRate * 18 - maxDrawdown * 30
        return raw / Double(max(riskScore, 1))
    }
}

struct TraderTrade: Identifiable, Codable, Hashable {
    var id: String
    var traderID: String
    var symbol: String
    var side: TradeSide
    var quantity: Double
    var price: Double
    var executedAt: Date
    var note: String? = nil

    /// What the trader actually did. Hyperliquid exposes entries, exits, and
    /// shorts separately; the broker copy step uses this to stay honest.
    var intent: TradeIntent? = nil

    /// For exits, the share of the trader's position that was closed (0…1).
    /// Lets the copy engine trim proportionally instead of dumping the whole
    /// local position on a partial take-profit.
    var positionFraction: Double? = nil

    var notional: Double { quantity * price }
}

enum TradeIntent: String, Codable, Hashable {
    case openLong, closeLong, openShort, closeShort, spot

    var isShort: Bool { self == .openShort || self == .closeShort }

    var label: String {
        switch self {
        case .openLong: return "Open long"
        case .closeLong: return "Close long"
        case .openShort: return "Open short"
        case .closeShort: return "Close short"
        case .spot: return "Spot"
        }
    }
}

// MARK: - Copy configuration

struct FollowConfig: Codable, Hashable, Identifiable {
    var traderID: String
    var enabled: Bool = true
    var weight: Double = 1.0
    var maxNotionalPerTrade: Double = 0
    var followSince: Date = .now

    var id: String { traderID }
}

struct CopySettings: Codable, Equatable {
    var enabled: Bool = true
    var dryRun: Bool = true
    var allocationPerTrader: Double = 0.10
    var maxPositionPercent: Double = 0.15
    var maxTotalExposure: Double = 0.80
    var maxTradesPerDay: Int = 20
    var maxDailyLossPercent: Double = 0.05
    var minTradeNotional: Double = 25
    var followSells: Bool = true
    var copyDelaySeconds: Int = 0
    var blockedSymbols: [String] = []
    var allowedSymbols: [String] = []

    static let standard = CopySettings()
}

struct CopyEvent: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var date: Date = .now
    var tradeID: String
    var traderID: String
    var traderName: String
    var symbol: String
    var side: TradeSide
    var requestedNotional: Double
    var executedNotional: Double
    var status: CopyStatus
    var message: String
    var orderID: String? = nil
}

// MARK: - Broker

struct AccountSnapshot: Codable, Equatable {
    var equity: Double
    var lastEquity: Double
    var cash: Double
    var buyingPower: Double
    var currency: String
    var updatedAt: Date

    var dayPnL: Double { equity - lastEquity }
    var dayPnLPercent: Double { lastEquity > 0 ? dayPnL / lastEquity : 0 }
}

struct BrokerPosition: Identifiable, Codable, Hashable {
    var symbol: String
    var qty: Double
    var avgEntryPrice: Double
    var currentPrice: Double
    var marketValue: Double
    var unrealizedPL: Double
    var unrealizedPLPercent: Double

    var id: String { symbol }
}

struct MarketClock: Codable, Equatable {
    var isOpen: Bool
    var nextOpen: Date?
    var nextClose: Date?
}

struct EquityPoint: Identifiable, Codable, Hashable {
    var date: Date
    var equity: Double
    var id: Date { date }
}

// MARK: - AI

struct ChatMessage: Identifiable, Codable, Hashable {
    enum Role: String, Codable { case user, assistant }

    var id: UUID = UUID()
    var role: Role
    var text: String
    var date: Date = .now
}

struct AIConfig: Codable, Equatable {
    var useCloud: Bool = false
    var baseURL: String = "https://api.openai.com/v1"
    var model: String = "gpt-4o-mini"
    var autopilotEnabled: Bool = false

    static let standard = AIConfig()
}

struct BridgeConfig: Codable, Equatable {
    var baseURL: String = ""
    static let standard = BridgeConfig()
}

struct AllocationPlan: Codable, Hashable {
    var weights: [String: Double]
    var summary: String
    var createdAt: Date
    var source: String
}

struct ParsedTrade: Identifiable, Hashable {
    var id = UUID()
    var symbol: String
    var side: TradeSide
    var quantity: Double
    var price: Double
    var confidence: Double
}
