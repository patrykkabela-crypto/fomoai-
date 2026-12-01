import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class AppModel {
    // MARK: - Persisted configuration

    var settings: CopySettings {
        didSet { Persist.save(settings, key: StoreKey.settings) }
    }

    var followConfigs: [String: FollowConfig] {
        didSet { Persist.save(followConfigs, key: StoreKey.follows) }
    }

    var connectorMode: ConnectorMode {
        didSet {
            Persist.save(connectorMode, key: StoreKey.mode)
            rebuildConnector(force: true)
            lastPoll = .now
            Task {
                await loadTraders()
                await loadSignals()
            }
        }
    }

    var aiConfig: AIConfig {
        didSet { Persist.save(aiConfig, key: StoreKey.aiConfig) }
    }

    var bridgeConfig: BridgeConfig {
        didSet { Persist.save(bridgeConfig, key: StoreKey.bridgeConfig) }
    }

    var hasOnboarded: Bool {
        didSet { UserDefaults.standard.set(hasOnboarded, forKey: StoreKey.onboarded) }
    }

    var notificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: StoreKey.notifications) }
    }

    var usePaper: Bool {
        didSet { UserDefaults.standard.set(usePaper, forKey: StoreKey.paper) }
    }

    var alpacaKeyID: String {
        didSet { Keychain.set(alpacaKeyID, for: "alpaca.keyID") }
    }

    var alpacaSecret: String {
        didSet { Keychain.set(alpacaSecret, for: "alpaca.secret") }
    }

    var aiKey: String {
        didSet { Keychain.set(aiKey, for: "ai.apiKey") }
    }

    var bridgeToken: String {
        didSet { Keychain.set(bridgeToken, for: "fomo.bridge.token") }
    }

    var importedTraders: [Trader] {
        didSet {
            Persist.save(importedTraders, key: StoreKey.importedTraders)
            rebuildConnector()
        }
    }

    var importedTrades: [TraderTrade] {
        didSet {
            Persist.save(importedTrades, key: StoreKey.importedTrades)
            rebuildConnector()
        }
    }

    var wallets: [WatchedWallet] {
        didSet {
            Persist.save(wallets, key: StoreKey.wallets)
            if connectorMode == .hyperliquid { rebuildConnector(force: true) }
        }
    }

    var discoveredTraders: [HLTraderSummary] {
        didSet { Persist.save(discoveredTraders, key: StoreKey.discovered) }
    }

    /// Copy real wallets or let the AI bot trade by itself.
    var botEngine: BotEngine {
        didSet { UserDefaults.standard.set(botEngine.rawValue, forKey: StoreKey.botEngine) }
    }

    // MARK: - Live state

    var traders: [Trader] = []
    var events: [CopyEvent] = []
    var chat: [ChatMessage] = []
    var signals: [TraderTrade] = []
    var account: AccountSnapshot?
    var positions: [BrokerPosition] = []
    var equityHistory: [EquityPoint] = []
    var marketClock: MarketClock?
    var lastPlan: AllocationPlan?
    var aiDecisions: [AIDecision] = []
    var aiSummary = ""
    var aiSource = ""
    var isRunningAI = false
    var advisorText: String?
    var advisorSource: String?
    var lastError: String?
    var toast: String?
    var connectionMessage: String?
    var isRefreshing = false
    var isRunningCycle = false
    var isThinking = false
    var isTesting = false
    var isDiscovering = false
    var dailyTrades = 0
    var haltedForDay = false

    @ObservationIgnored private var connector: FOMOConnecting
    @ObservationIgnored private var cycleTask: Task<Void, Never>?
    @ObservationIgnored private var handledTradeIDs: [String] = []
    @ObservationIgnored private var lastPoll = Date.now
    @ObservationIgnored private var lastAICycle = Date.distantPast
    @ObservationIgnored private var dayStamp = ""
    @ObservationIgnored private var hasBootstrapped = false
    @ObservationIgnored private var cryptoPairs: Set<String> = []
    @ObservationIgnored private var cryptoPairsFetchedAt = Date.distantPast

    // MARK: - Init

    init() {
        let storedSettings = Persist.load(StoreKey.settings, as: CopySettings.self, default: .standard)
        let storedFollows = Persist.load(StoreKey.follows, as: [String: FollowConfig].self, default: [:])
        // Real data by default. Demo has to be picked on purpose.
        let storedMode = Persist.load(StoreKey.mode, as: ConnectorMode.self, default: .hyperliquid)
        let storedAI = Persist.load(StoreKey.aiConfig, as: AIConfig.self, default: .standard)
        let storedBridge = Persist.load(StoreKey.bridgeConfig, as: BridgeConfig.self, default: .standard)
        let storedImportedTraders = Persist.load(StoreKey.importedTraders, as: [Trader].self, default: [])
        let storedImportedTrades = Persist.load(StoreKey.importedTrades, as: [TraderTrade].self, default: [])
        let storedEvents = Persist.load(StoreKey.events, as: [CopyEvent].self, default: [])
        let storedChat = Persist.load(StoreKey.chat, as: [ChatMessage].self, default: [])
        let storedHistory = Persist.load(StoreKey.equityHistory, as: [EquityPoint].self, default: [])
        let storedHandled = Persist.load(StoreKey.handledTrades, as: [String].self, default: [])
        let storedPlan = Persist.load(StoreKey.lastPlan, as: AllocationPlan?.self, default: nil)
        let storedWallets = Persist.load(StoreKey.wallets, as: [WatchedWallet].self, default: [])
        let storedDiscovered = Persist.load(StoreKey.discovered, as: [HLTraderSummary].self, default: [])

        let keyID = Keychain.get("alpaca.keyID") ?? ""
        let secret = Keychain.get("alpaca.secret") ?? ""
        let aiKeyValue = Keychain.get("ai.apiKey") ?? ""
        let bridgeTokenValue = Keychain.get("fomo.bridge.token") ?? ""

        settings = storedSettings
        followConfigs = storedFollows
        connectorMode = storedMode
        botEngine = UserDefaults.standard.string(forKey: StoreKey.botEngine)
            .flatMap(BotEngine.init(rawValue:)) ?? .copy
        aiConfig = storedAI
        bridgeConfig = storedBridge
        importedTraders = storedImportedTraders
        importedTrades = storedImportedTrades
        wallets = storedWallets
        discoveredTraders = storedDiscovered
        events = Array(storedEvents.prefix(300))
        chat = Array(storedChat.suffix(60))
        equityHistory = Array(storedHistory.suffix(240))
        lastPlan = storedPlan
        handledTradeIDs = storedHandled

        alpacaKeyID = keyID
        alpacaSecret = secret
        aiKey = aiKeyValue
        bridgeToken = bridgeTokenValue

        hasOnboarded = UserDefaults.standard.bool(forKey: StoreKey.onboarded)
        notificationsEnabled = (UserDefaults.standard.object(forKey: StoreKey.notifications) as? Bool) ?? true
        usePaper = (UserDefaults.standard.object(forKey: StoreKey.paper) as? Bool) ?? true

        connector = Self.makeConnector(
            mode: storedMode,
            importedTraders: storedImportedTraders,
            importedTrades: storedImportedTrades,
            bridge: storedBridge,
            token: bridgeTokenValue,
            wallets: storedWallets
        )
    }

    // MARK: - Derived

    var isConfigured: Bool { !alpacaKeyID.isEmpty && !alpacaSecret.isEmpty }

    var followedTraders: [Trader] {
        traders.filter { followConfigs[$0.id]?.enabled == true }
    }

    var totalExposure: Double {
        positions.reduce(0) { $0 + $1.marketValue }
    }

    var exposurePercent: Double {
        guard let equity = account?.equity, equity > 0 else { return 0 }
        return totalExposure / equity
    }

    var copiesToday: Int {
        events.filter {
            Calendar.current.isDateInToday($0.date) && ($0.status == .executed || $0.status == .dryRun)
        }.count
    }

    var statusLine: String {
        if !isConfigured { return "Connect Alpaca to start copying" }
        if botEngine == .ai {
            return settings.dryRun ? "AI bot · simulation" : "AI bot · live"
        }
        if settings.dryRun { return "Simulation · \(followedTraders.count) traders followed" }
        return "Live · \(followedTraders.count) traders followed"
    }

    var modeTitle: String { connector.title }
    var modeSubtitle: String { connector.subtitle }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        ensureDay()

        await loadTraders()
        await loadSignals()

        if isConfigured {
            await refreshAccount()
        }
        startEngine()

        if aiConfig.autopilotEnabled {
            await maybeRunAutopilot()
        }
    }

    func startEngine() {
        guard cycleTask == nil else { return }
        cycleTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    func stopEngine() {
        cycleTask?.cancel()
        cycleTask = nil
    }

    private func tick() async {
        guard isConfigured else { return }
        await refreshAccount()
        guard settings.enabled else { return }
        switch botEngine {
        case .copy:
            await runCopyCycle()
        case .ai:
            await runAIBotCycle()
        }
    }

    func completeOnboarding() {
        hasOnboarded = true
        if notificationsEnabled {
            Task { await Notifier.requestPermission() }
        }
        startEngine()
        Task { await refreshAccount() }
    }

    // MARK: - Traders

    func loadTraders() async {
        do {
            let list = try await connector.loadTraders()
            // Watched-wallet mode replaces the book even when empty, so removing
            // the last wallet clears the Traders tab instead of leaving ghosts.
            if !list.isEmpty || connectorMode == .hyperliquid {
                traders = list
                seedFollowsIfNeeded()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func loadSignals() async {
        if let recent = try? await connector.recentTrades(limit: 30) {
            mergeSignals(recent)
        }
        if connectorMode == .imported {
            mergeSignals(importedTrades)
        }
    }

    private func seedFollowsIfNeeded() {
        let seededKey = "fomo.seeded.follows"
        guard followConfigs.isEmpty, !UserDefaults.standard.bool(forKey: seededKey) else { return }
        let picks = traders.sorted { $0.score > $1.score }.prefix(2)
        guard !picks.isEmpty else { return }
        for (index, trader) in picks.enumerated() {
            followConfigs[trader.id] = FollowConfig(
                traderID: trader.id,
                enabled: true,
                weight: index == 0 ? 0.9 : 0.6
            )
        }
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    private func mergeSignals(_ trades: [TraderTrade]) {
        let existing = Set(signals.map(\.id))
        let fresh = trades.filter { !existing.contains($0.id) }
        guard !fresh.isEmpty else { return }
        signals = (fresh + signals).sorted { $0.executedAt > $1.executedAt }
        if signals.count > 120 { signals = Array(signals.prefix(120)) }
    }

    func isFollowing(_ id: String) -> Bool {
        followConfigs[id]?.enabled == true
    }

    func setFollowing(_ id: String, _ enabled: Bool) {
        var config = followConfigs[id] ?? FollowConfig(traderID: id)
        config.enabled = enabled
        if config.followSince > Date.now { config.followSince = .now }
        followConfigs[id] = config
    }

    func weight(for id: String) -> Double {
        followConfigs[id]?.weight ?? 1
    }

    func setWeight(_ id: String, _ weight: Double) {
        var config = followConfigs[id] ?? FollowConfig(traderID: id)
        config.weight = min(max(weight, 0.1), 1.5)
        followConfigs[id] = config
    }

    func trades(for traderID: String) -> [TraderTrade] {
        signals.filter { $0.traderID == traderID }
    }

    // MARK: - Wallet copy book

    @discardableResult
    func addWallet(_ rawAddress: String, label: String = "") async -> Bool {
        guard let address = HyperliquidClient.normalizeAddress(rawAddress) else {
            showToast("Enter a valid 0x wallet address.")
            return false
        }
        guard !wallets.contains(where: { $0.address == address }) else {
            showToast("That wallet is already in your copy book.")
            return false
        }

        isTesting = true
        defer { isTesting = false }

        do {
            let state = try await HyperliquidClient().clearinghouseState(address: address)
            let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)

            wallets.append(WatchedWallet(address: address, label: cleanLabel, addedAt: .now))
            if followConfigs[address] == nil {
                followConfigs[address] = FollowConfig(traderID: address, enabled: true, weight: 1.0)
            }

            if connectorMode != .hyperliquid {
                connectorMode = .hyperliquid
            } else {
                rebuildConnector(force: true)
            }

            await loadTraders()
            await loadSignals()

            let short = HyperliquidClient.shortAddress(address)
            connectionMessage = "Watching \(short) · \(state.openPositions.count) open position(s) · \(Fmt.compactMoney(state.accountValue)) account"
            showToast("Wallet added. New fills will be mirrored.")
            return true
        } catch {
            connectionMessage = error.localizedDescription
            showToast("Could not reach Hyperliquid for that wallet.")
            return false
        }
    }

    func removeWallet(_ address: String) {
        wallets.removeAll { $0.address == address }
        followConfigs[address] = nil
        showToast("Wallet removed from your copy book.")
        Task {
            await loadTraders()
            await loadSignals()
        }
    }

    func refreshWallets() async {
        guard !wallets.isEmpty else { return }
        await loadTraders()
        await loadSignals()
    }

    /// Loads the public Hyperliquid leaderboard so users can find accounts to
    /// copy even before they know a FOMO trader's address.
    func discoverTraders(force: Bool = false) async {
        guard !isDiscovering else { return }

        let last = (UserDefaults.standard.object(forKey: StoreKey.discoveredAt) as? Date) ?? .distantPast
        if !force, !discoveredTraders.isEmpty, Date.now.timeIntervalSince(last) < 86_400 { return }

        isDiscovering = true
        defer { isDiscovering = false }

        do {
            let rows = try await HyperliquidClient().leaderboard(maxRows: 150)
            discoveredTraders = rows
                .sorted { $0.accountValue > $1.accountValue }
                .prefix(60)
                .map { $0 }
            UserDefaults.standard.set(Date.now, forKey: StoreKey.discoveredAt)
            connectionMessage = "Leaderboard loaded · \(discoveredTraders.count) accounts"
        } catch {
            connectionMessage = error.localizedDescription
        }
    }

    func isWatching(_ address: String) -> Bool {
        wallets.contains { $0.address == address }
    }

    // MARK: - Broker

    func alpacaClient() -> AlpacaClient? {
        let credentials = AlpacaCredentials(keyID: alpacaKeyID, secret: alpacaSecret, paper: usePaper)
        guard credentials.isComplete else { return nil }
        return AlpacaClient(credentials: credentials)
    }

    func refreshAccount() async {
        guard let client = alpacaClient(), !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            async let snapshotTask = client.account()
            async let positionsTask = client.positions()
            let snapshot = try await snapshotTask
            let open = try await positionsTask

            account = snapshot
            positions = open
            appendEquity(snapshot.equity)
            evaluateKillSwitch()

            if let clock = try? await client.clock() {
                marketClock = clock
            }

            // Refresh the tradable crypto list hourly so HL-only coins are
            // skipped with a clear reason instead of failing at order time.
            if Date.now.timeIntervalSince(cryptoPairsFetchedAt) > 3_600 {
                if let pairs = try? await client.cryptoAssets(), !pairs.isEmpty {
                    cryptoPairs = pairs
                    cryptoPairsFetchedAt = .now
                }
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func testConnection() async {
        guard let client = alpacaClient() else {
            connectionMessage = "Add both Alpaca keys first."
            return
        }
        isTesting = true
        defer { isTesting = false }

        do {
            let snapshot = try await client.account()
            connectionMessage = "Connected · \(Fmt.money(snapshot.equity)) equity · \(usePaper ? "paper" : "live")"
            account = snapshot
            await refreshAccount()
        } catch {
            connectionMessage = error.localizedDescription
        }
    }

    func testBridge() async {
        isTesting = true
        defer { isTesting = false }
        let probe = BridgeFOMOConnector(baseURL: bridgeConfig.baseURL, token: bridgeToken)
        do {
            let list = try await probe.loadTraders()
            connectionMessage = "Bridge OK · \(list.count) traders found"
        } catch {
            connectionMessage = error.localizedDescription
        }
    }

    private func appendEquity(_ equity: Double) {
        let now = Date.now
        if let last = equityHistory.last, now.timeIntervalSince(last.date) < 60 {
            equityHistory[equityHistory.count - 1] = EquityPoint(date: now, equity: equity)
        } else {
            equityHistory.append(EquityPoint(date: now, equity: equity))
        }
        if equityHistory.count > 240 {
            equityHistory = Array(equityHistory.suffix(240))
        }
        Persist.save(equityHistory, key: StoreKey.equityHistory)
    }

    private func evaluateKillSwitch() {
        guard let account, settings.maxDailyLossPercent > 0, !haltedForDay else { return }
        if account.dayPnLPercent <= -settings.maxDailyLossPercent {
            haltedForDay = true
            logSystem("Daily loss limit hit. Copying paused until the next session.")
            if notificationsEnabled {
                Task { await Notifier.send(title: "Copy engine paused", body: "Daily loss limit reached. No new copies today.") }
            }
        }
    }

    // MARK: - Copy engine

    func runCopyCycle(manual: Bool = false) async {
        guard !isRunningCycle else { return }
        guard isConfigured, let client = alpacaClient() else {
            if manual { showToast("Connect Alpaca first.") }
            return
        }
        guard settings.enabled || manual else {
            if manual { showToast("Auto-copy is off.") }
            return
        }

        isRunningCycle = true
        defer { isRunningCycle = false }
        ensureDay()

        if account == nil {
            await refreshAccount()
        }
        guard account != nil else {
            if manual { showToast("Could not load your Alpaca account.") }
            return
        }

        var since = lastPoll
        lastPoll = .now
        // Never replay a large backlog after the app has been asleep.
        if Date.now.timeIntervalSince(since) > 900 {
            since = Date.now.addingTimeInterval(-900)
        }

        let newTrades: [TraderTrade]
        do {
            newTrades = try await connector.pollNewTrades(since: since)
        } catch {
            lastError = error.localizedDescription
            return
        }

        mergeSignals(newTrades)

        let relevant = newTrades.filter { followConfigs[$0.traderID]?.enabled == true }
        guard !relevant.isEmpty else {
            if manual { showToast("No new trades from your traders.") }
            return
        }

        var copiedThisCycle = 0
        for trade in relevant {
            guard !handledTradeIDs.contains(trade.id) else { continue }
            if copiedThisCycle >= 8 {
                // Remaining fills stay in the feed; the next cycle picks up newer ones.
                showToast("Copy limit reached for this cycle; newer fills will be picked up next.")
                break
            }
            handledTradeIDs.append(trade.id)
            trimHandled()
            await handle(trade, client: client)
            copiedThisCycle += 1
        }
        Persist.save(handledTradeIDs, key: StoreKey.handledTrades)
    }

    func copySignal(_ trade: TraderTrade) async {
        guard let client = alpacaClient() else {
            showToast("Connect Alpaca first.")
            return
        }
        await handle(trade, client: client, force: true)
    }

    private func handle(_ trade: TraderTrade, client: AlpacaClient, force: Bool = false) async {
        ensureDay()

        let traderName = traders.first(where: { $0.id == trade.traderID })?.name ?? trade.traderID

        func skip(_ reason: String, requested: Double = 0) {
            appendEvent(
                trade,
                traderName: traderName,
                status: .skipped,
                requested: requested,
                executed: 0,
                message: reason
            )
        }

        guard let account else {
            skip("No account data.")
            return
        }
        if haltedForDay {
            skip("Daily loss kill switch is active.")
            return
        }
        if dailyTrades >= settings.maxTradesPerDay {
            skip("Daily trade cap reached (\(settings.maxTradesPerDay)).")
            return
        }
        if !settings.allowedSymbols.isEmpty && !settings.allowedSymbols.contains(trade.symbol) {
            skip("\(trade.symbol) is not on your allow list.")
            return
        }
        if settings.blockedSymbols.contains(trade.symbol) {
            skip("\(trade.symbol) is blocked.")
            return
        }

        if SymbolMapper.isCrypto(trade.symbol),
           !cryptoPairs.isEmpty,
           !cryptoPairs.contains(SymbolMapper.normalized(trade.symbol)) {
            skip("\(trade.symbol) isn't tradable on Alpaca.")
            return
        }

        let config = followConfigs[trade.traderID]
        guard force || config?.enabled == true else { return }

        if let intent = trade.intent, intent.isShort {
            skip("\(trade.symbol) \(intent == .openShort ? "short entry" : "short cover") — Alpaca spot crypto is long-only.")
            return
        }

        let weight = config?.weight ?? 1
        let equity = account.equity
        guard equity > 0 else {
            skip("Account equity is zero.")
            return
        }

        var notional = equity * settings.allocationPerTrader * weight
        if let cap = config?.maxNotionalPerTrade, cap > 0 {
            notional = min(notional, cap)
        }

        let position = positions.first {
            SymbolMapper.normalized($0.symbol) == SymbolMapper.normalized(trade.symbol)
        }

        if trade.side == .buy {
            let positionValue = position?.marketValue ?? 0
            let roomForSymbol = equity * settings.maxPositionPercent - positionValue
            let roomForBook = equity * settings.maxTotalExposure - totalExposure
            notional = min(notional, min(roomForSymbol, roomForBook))
        } else {
            guard settings.followSells else {
                skip("Sell mirroring is off.")
                return
            }
            guard let position, position.qty > 0 else {
                skip("You do not hold \(trade.symbol).")
                return
            }
            if let fraction = trade.positionFraction {
                // Mirror the exit proportionally, so a 10% take-profit trims 10%.
                notional = min(position.marketValue, position.marketValue * min(max(fraction, 0), 1))
            } else {
                notional = min(notional, position.marketValue)
            }
        }

        notional = (notional * 100).rounded() / 100

        guard notional >= settings.minTradeNotional else {
            skip(
                "Copy size \(Fmt.money(notional)) is below the \(Fmt.money(settings.minTradeNotional)) minimum.",
                requested: notional
            )
            return
        }

        if settings.dryRun {
            appendEvent(
                trade,
                traderName: traderName,
                status: .dryRun,
                requested: notional,
                executed: notional,
                message: "Simulated \(trade.side.label.lowercased()) of \(Fmt.money(notional)). Turn off simulation to send orders."
            )
            dailyTrades += 1
            return
        }

        if let clock = marketClock, !clock.isOpen, !SymbolMapper.isCrypto(trade.symbol) {
            skip("Market is closed.", requested: notional)
            return
        }

        do {
            let orderID: String

            if trade.side == .buy {
                if SymbolMapper.isCrypto(trade.symbol) {
                    let qty = SymbolMapper.cryptoQuantity(notional: notional, price: trade.price)
                    guard qty > 0 else {
                        skip("Could not size that crypto order.", requested: notional)
                        return
                    }
                    orderID = try await client.submitQuantityOrder(symbol: trade.symbol, side: .buy, qty: qty)
                } else {
                    orderID = try await client.submitNotionalOrder(symbol: trade.symbol, side: .buy, notional: notional)
                }
            } else if let position {
                let price = position.currentPrice > 0 ? position.currentPrice : trade.price
                let rawQty = notional / max(price, 0.01)
                let steps = SymbolMapper.isCrypto(trade.symbol) ? 100_000_000.0 : 10_000.0
                let qty = min(position.qty, (rawQty * steps).rounded(.down) / steps)
                guard qty > 0 else {
                    skip("Calculated sell quantity was zero.", requested: notional)
                    return
                }
                orderID = try await client.submitQuantityOrder(symbol: trade.symbol, side: .sell, qty: qty)
            } else {
                skip("No position to sell.", requested: notional)
                return
            }

            appendEvent(
                trade,
                traderName: traderName,
                status: .executed,
                requested: notional,
                executed: notional,
                message: "Mirrored \(traderName)'s \(trade.side.label.lowercased()) on \(trade.symbol).",
                orderID: orderID
            )
            dailyTrades += 1

            if notificationsEnabled {
                Task {
                    await Notifier.send(
                        title: "Copied \(traderName)",
                        body: "\(trade.side.label) \(trade.symbol) · \(Fmt.money(notional))"
                    )
                }
            }
            await refreshAccount()
        } catch {
            appendEvent(
                trade,
                traderName: traderName,
                status: .failed,
                requested: notional,
                executed: 0,
                message: error.localizedDescription
            )
        }
    }

    // MARK: - AI bot engine

    /// Reads real Alpaca candles, asks the AI (or the momentum fallback) for a
    /// plan, then sends at most three risk-checked crypto orders.
    func runAIBotCycle(manual: Bool = false) async {
        guard manual || botEngine == .ai else { return }
        guard !isRunningAI else { return }
        guard isConfigured, let client = alpacaClient() else {
            if manual { showToast("Connect Alpaca first.") }
            return
        }
        if !manual, Date.now.timeIntervalSince(lastAICycle) < 300 { return }

        isRunningAI = true
        defer { isRunningAI = false }
        ensureDay()

        if account == nil { await refreshAccount() }
        guard let account, account.equity > 0 else {
            if manual { showToast("Could not load your Alpaca account.") }
            return
        }
        if haltedForDay {
            if manual { showToast("Daily loss limit reached; the bot is paused.") }
            return
        }

        lastAICycle = .now

        if Date.now.timeIntervalSince(cryptoPairsFetchedAt) > 3_600,
           let pairs = try? await client.cryptoAssets(), !pairs.isEmpty {
            cryptoPairs = pairs
            cryptoPairsFetchedAt = .now
        }

        let symbols = AIBot.universe.filter { pair in
            cryptoPairs.isEmpty || cryptoPairs.contains(SymbolMapper.normalized(pair))
        }
        guard !symbols.isEmpty else {
            aiSummary = "None of the AI pairs are tradable on this Alpaca account."
            aiSource = "Market data"
            if manual { showToast(aiSummary) }
            return
        }

        let closes: [String: [Double]]
        do {
            closes = try await client.cryptoBars(symbols: symbols)
        } catch {
            aiSummary = "Could not load candles: \(error.localizedDescription)"
            aiSource = "Market data"
            if manual { showToast("Could not load market data.") }
            return
        }

        let markets = AIBot.markets(from: closes)
        guard !markets.isEmpty else {
            aiSummary = "Not enough candles to make a call yet."
            aiSource = "Market data"
            if manual { showToast(aiSummary) }
            return
        }

        let plan = await AIBot.decide(
            markets: markets,
            positions: positions,
            equity: account.equity,
            settings: settings,
            config: aiConfig,
            key: aiKey
        )

        aiDecisions = plan.decisions
        aiSummary = plan.summary
        aiSource = plan.source

        guard !plan.decisions.isEmpty else {
            if manual { showToast(plan.summary) }
            return
        }

        let quotes = Dictionary(uniqueKeysWithValues: markets.map { ($0.symbol, $0.price) })

        for decision in plan.decisions {
            if dailyTrades >= settings.maxTradesPerDay {
                logSystem("AI bot hit the daily trade cap (\(settings.maxTradesPerDay)).")
                break
            }
            await executeAI(decision, price: quotes[decision.symbol] ?? 0, client: client, account: account)
        }

        await refreshAccount()
        if manual { showToast("AI cycle finished.") }
    }

    private func executeAI(_ decision: AIDecision, price: Double, client: AlpacaClient, account: AccountSnapshot) async {
        let trade = TraderTrade(
            id: UUID().uuidString,
            traderID: AIBot.traderID,
            symbol: decision.symbol,
            side: decision.action.side,
            quantity: 0,
            price: price,
            executedAt: .now,
            note: decision.reason
        )

        func skip(_ message: String) {
            appendEvent(
                trade,
                traderName: AIBot.traderName,
                status: .skipped,
                requested: 0,
                executed: 0,
                message: message
            )
        }

        guard price > 0 else { skip("No price for \(decision.symbol)."); return }
        if !settings.allowedSymbols.isEmpty && !settings.allowedSymbols.contains(decision.symbol) {
            skip("\(decision.symbol) is not on your allow list.")
            return
        }
        if settings.blockedSymbols.contains(decision.symbol) {
            skip("\(decision.symbol) is blocked.")
            return
        }

        let position = positions.first {
            SymbolMapper.normalized($0.symbol) == SymbolMapper.normalized(decision.symbol)
        }

        var notional: Double
        if decision.action == .buy {
            notional = account.equity * decision.weight
            if let position {
                notional = min(notional, account.equity * settings.maxPositionPercent - position.marketValue)
            }
            notional = min(notional, account.equity * settings.maxTotalExposure - totalExposure)
            notional = min(notional, account.buyingPower)
        } else {
            guard let position, position.qty > 0 else {
                skip("No \(decision.symbol) position to close.")
                return
            }
            notional = position.marketValue * min(max(decision.weight, 0.05), 1)
        }

        notional = (max(notional, 0) * 100).rounded() / 100
        guard notional >= settings.minTradeNotional else {
            skip("AI size \(Fmt.money(notional)) is below the \(Fmt.money(settings.minTradeNotional)) minimum.")
            return
        }

        if settings.dryRun {
            appendEvent(
                trade,
                traderName: AIBot.traderName,
                status: .dryRun,
                requested: notional,
                executed: notional,
                message: "AI would \(decision.action.label.lowercased()) \(decision.symbol) for \(Fmt.money(notional)). \(decision.reason)"
            )
            dailyTrades += 1
            mergeSignals([trade])
            return
        }

        do {
            let orderID: String
            if decision.action == .buy {
                let qty = SymbolMapper.cryptoQuantity(notional: notional, price: price)
                guard qty > 0 else {
                    skip("Could not size that order.")
                    return
                }
                orderID = try await client.submitQuantityOrder(symbol: decision.symbol, side: .buy, qty: qty)
            } else {
                guard let position else {
                    skip("No position to sell.")
                    return
                }
                let fraction = min(max(decision.weight, 0.05), 1)
                let rawQty = position.qty * fraction
                let qty = min(position.qty, (rawQty * 100_000_000).rounded(.down) / 100_000_000)
                guard qty > 0 else {
                    skip("Calculated sell quantity was zero.")
                    return
                }
                orderID = try await client.submitQuantityOrder(symbol: decision.symbol, side: .sell, qty: qty)
            }

            appendEvent(
                trade,
                traderName: AIBot.traderName,
                status: .executed,
                requested: notional,
                executed: notional,
                message: "AI \(decision.action.label.lowercased()) \(decision.symbol) · \(decision.reason)",
                orderID: orderID
            )
            dailyTrades += 1
            mergeSignals([trade])

            if notificationsEnabled {
                Task {
                    await Notifier.send(
                        title: "AI bot \(decision.action.label.lowercased()) \(decision.symbol)",
                        body: "\(Fmt.money(notional)) · \(decision.reason)"
                    )
                }
            }
        } catch {
            appendEvent(
                trade,
                traderName: AIBot.traderName,
                status: .failed,
                requested: notional,
                executed: 0,
                message: error.localizedDescription
            )
        }
    }

    // MARK: - Import / manual

    @discardableResult
    func importText(_ text: String) -> ImportResult {
        let result = ImportParser.parse(text: text)
        applyImport(result)
        return result
    }

    func applyImport(_ result: ImportResult) {
        guard !result.isEmpty else {
            showToast(result.summary)
            return
        }

        for trader in result.traders {
            if let index = importedTraders.firstIndex(where: { $0.id == trader.id }) {
                importedTraders[index] = trader
            } else {
                importedTraders.append(trader)
            }
            if followConfigs[trader.id] == nil {
                followConfigs[trader.id] = FollowConfig(traderID: trader.id)
            }
        }

        let existing = Set(importedTrades.map(\.id))
        let fresh = result.trades.filter { !existing.contains($0.id) }
        importedTrades = (fresh + importedTrades).sorted { $0.executedAt > $1.executedAt }
        if importedTrades.count > 300 {
            importedTrades = Array(importedTrades.prefix(300))
        }

        mergeSignals(fresh)

        if connectorMode != .imported {
            connectorMode = .imported
        } else {
            Task { await loadTraders() }
        }

        showToast(result.summary)
    }

    func addManualTrade(symbol: String, side: TradeSide, qty: Double, price: Double, traderName: String) async {
        let cleanSymbol = symbol.uppercased().trimmingCharacters(in: .whitespaces)
        guard !cleanSymbol.isEmpty, qty > 0, price > 0 else {
            showToast("Fill in symbol, quantity, and price.")
            return
        }

        let name = traderName.trimmingCharacters(in: .whitespaces).isEmpty ? "FOMO Import" : traderName
        let handle = ImportParser.normalizeHandle(name)
        let id = "imp-" + ImportParser.slug(handle)

        let trade = TraderTrade(
            id: UUID().uuidString,
            traderID: id,
            symbol: cleanSymbol,
            side: side,
            quantity: qty,
            price: price,
            executedAt: .now,
            note: "Manual entry"
        )

        if let index = importedTraders.firstIndex(where: { $0.id == id }) {
            var trader = importedTraders[index]
            trader.symbols = Array(Set(trader.symbols + [cleanSymbol])).sorted()
            importedTraders[index] = trader
        } else {
            importedTraders.append(ImportParser.makeTrader(id: id, name: name, handle: handle, trades: [trade]))
        }

        importedTrades.insert(trade, at: 0)
        if followConfigs[id] == nil {
            followConfigs[id] = FollowConfig(traderID: id)
        }
        mergeSignals([trade])

        if connectorMode != .imported {
            connectorMode = .imported
        }

        await copySignal(trade)
    }

    func parseScreenshot(_ data: Data) async -> [ParsedTrade] {
        guard let image = UIImage(data: data) else {
            lastError = "Could not read that image."
            return []
        }
        do {
            return try await ScreenshotImporter.parse(image: image)
        } catch {
            lastError = error.localizedDescription
            return []
        }
    }

    func importParsedTrades(_ parsed: [ParsedTrade]) async {
        guard !parsed.isEmpty else { return }
        for trade in parsed {
            await addManualTrade(
                symbol: trade.symbol,
                side: trade.side,
                qty: trade.quantity,
                price: trade.price,
                traderName: "FOMO Scan"
            )
        }
        showToast("Imported \(parsed.count) scanned trade(s).")
    }

    // MARK: - AI

    func analyzePortfolio() async {
        isThinking = true
        defer { isThinking = false }
        let result = await AIService.analyze(
            traders: traders,
            follows: followConfigs,
            positions: positions,
            account: account,
            settings: settings,
            config: aiConfig,
            key: aiKey
        )
        advisorText = result.text
        advisorSource = result.source
    }

    func ask(_ text: String) async {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }

        chat.append(ChatMessage(role: .user, text: message))
        isThinking = true
        defer { isThinking = false }

        let result = await AIService.reply(
            to: message,
            history: chat,
            traders: traders,
            follows: followConfigs,
            positions: positions,
            account: account,
            settings: settings,
            config: aiConfig,
            key: aiKey
        )
        chat.append(ChatMessage(role: .assistant, text: result.text))
        advisorSource = result.source
        if chat.count > 60 { chat = Array(chat.suffix(60)) }
        Persist.save(chat, key: StoreKey.chat)
    }

    func runAutopilot() async {
        guard !traders.isEmpty else {
            showToast("No traders loaded.")
            return
        }
        isThinking = true
        defer { isThinking = false }

        let plan = await AIService.plan(traders: traders, config: aiConfig, key: aiKey)
        apply(plan)
        lastPlan = plan
        Persist.save(plan, key: StoreKey.lastPlan)
        UserDefaults.standard.set(Date.now, forKey: StoreKey.lastAutopilot)
        showToast("Autopilot updated your copy book.")
    }

    func applyLastPlan() {
        guard let lastPlan else { return }
        apply(lastPlan)
        showToast("Applied the last AI plan.")
    }

    private func apply(_ plan: AllocationPlan) {
        for trader in traders {
            var config = followConfigs[trader.id] ?? FollowConfig(traderID: trader.id)
            if let weight = plan.weights[trader.id] {
                config.enabled = true
                config.weight = min(max(weight, 0.2), 1.5)
            } else {
                config.enabled = false
            }
            followConfigs[trader.id] = config
        }
    }

    private func maybeRunAutopilot() async {
        let last = (UserDefaults.standard.object(forKey: StoreKey.lastAutopilot) as? Date) ?? .distantPast
        if Date.now.timeIntervalSince(last) > 43_200 {
            await runAutopilot()
        }
    }

    // MARK: - Settings actions

    func clearHistory() {
        events = []
        Persist.save(events, key: StoreKey.events)
        handledTradeIDs = []
        Persist.save(handledTradeIDs, key: StoreKey.handledTrades)
        showToast("History cleared.")
    }

    func resetDemoFeed() {
        connectorMode = .demo
        followConfigs = [:]
        UserDefaults.standard.set(false, forKey: "fomo.seeded.follows")
        events = []
        Persist.save(events, key: StoreKey.events)
        showToast("Demo feed reset.")
        Task {
            await loadTraders()
            await loadSignals()
        }
    }

    func signOutBroker() {
        alpacaKeyID = ""
        alpacaSecret = ""
        account = nil
        positions = []
        equityHistory = []
        connectionMessage = nil
        Persist.remove(StoreKey.equityHistory)
        showToast("Broker disconnected.")
    }

    func disconnectFOMO() {
        // Fall back to the real-data connector, never to the demo book.
        connectorMode = .hyperliquid
        importedTraders = []
        importedTrades = []
        wallets = []
        followConfigs = [:]
        traders = []
        signals = []
        showToast("FOMO data cleared.")
    }

    func replayOnboarding() {
        hasOnboarded = false
    }

    // MARK: - Helpers

    private func ensureDay() {
        let stamp = Date.now.formatted(.dateTime.year().month().day())
        if stamp != dayStamp {
            dayStamp = stamp
            dailyTrades = 0
            haltedForDay = false
        }
    }

    private func trimHandled() {
        if handledTradeIDs.count > 1_500 {
            handledTradeIDs = Array(handledTradeIDs.suffix(1_000))
        }
    }

    private func appendEvent(
        _ trade: TraderTrade,
        traderName: String,
        status: CopyStatus,
        requested: Double,
        executed: Double,
        message: String,
        orderID: String? = nil
    ) {
        let event = CopyEvent(
            tradeID: trade.id,
            traderID: trade.traderID,
            traderName: traderName,
            symbol: trade.symbol,
            side: trade.side,
            requestedNotional: requested,
            executedNotional: executed,
            status: status,
            message: message,
            orderID: orderID
        )
        events.insert(event, at: 0)
        if events.count > 300 { events = Array(events.prefix(300)) }
        Persist.save(events, key: StoreKey.events)
    }

    private func logSystem(_ message: String) {
        let event = CopyEvent(
            tradeID: "system",
            traderID: "system",
            traderName: "Risk engine",
            symbol: "—",
            side: .buy,
            requestedNotional: 0,
            executedNotional: 0,
            status: .skipped,
            message: message
        )
        events.insert(event, at: 0)
        if events.count > 300 { events = Array(events.prefix(300)) }
        Persist.save(events, key: StoreKey.events)
    }

    func showToast(_ text: String) {
        toast = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.toast == text {
                self?.toast = nil
            }
        }
    }

    private func rebuildConnector(force: Bool = false) {
        guard force || connectorMode == .imported || connectorMode == .hyperliquid else { return }
        connector = Self.makeConnector(
            mode: connectorMode,
            importedTraders: importedTraders,
            importedTrades: importedTrades,
            bridge: bridgeConfig,
            token: bridgeToken,
            wallets: wallets
        )
    }

    private static func makeConnector(
        mode: ConnectorMode,
        importedTraders: [Trader],
        importedTrades: [TraderTrade],
        bridge: BridgeConfig,
        token: String,
        wallets: [WatchedWallet]
    ) -> FOMOConnecting {
        switch mode {
        case .demo:
            return DemoFOMOConnector()
        case .hyperliquid:
            return HyperliquidFOMOConnector(wallets: wallets)
        case .imported:
            return ImportedFOMOConnector(traders: importedTraders, trades: importedTrades)
        case .bridge:
            return BridgeFOMOConnector(baseURL: bridge.baseURL, token: token)
        }
    }
}
