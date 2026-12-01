import Foundation

struct AIResult {
    var text: String
    var source: String
}

enum AIError: LocalizedError {
    case notConfigured
    case badURL
    case server(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "No AI key configured."
        case .badURL: return "Invalid AI base URL."
        case .server(let message): return "AI provider error: \(message)"
        case .empty: return "The AI returned an empty response."
        }
    }
}

/// Cloud AI when a key is present, otherwise a deterministic on-device advisor.
enum AIService {
    // MARK: - Public

    static func analyze(
        traders: [Trader],
        follows: [String: FollowConfig],
        positions: [BrokerPosition],
        account: AccountSnapshot?,
        settings: CopySettings,
        config: AIConfig,
        key: String?
    ) async -> AIResult {
        let context = buildContext(traders: traders, follows: follows, positions: positions, account: account, settings: settings)

        if config.useCloud, let key, !key.isEmpty {
            let system = """
            You are FOMO AI, a copy-trading copilot inside an iOS app. Analyse the user's portfolio and followed traders.
            Be concise and practical. Use short lines and bullet points. Never promise returns. \
            Point out concentration, drawdown, and risk-limit issues. Mention that trading is paper-only when relevant.
            """
            let prompt = "Analyse this portfolio and copy book. Give 4-6 short bullet points and one concrete next step.\n\n\(context)"
            if let text = try? await complete(system: system, user: prompt, config: config, key: key) {
                return AIResult(text: text, source: "Cloud · \(config.model)")
            }
        }

        return AIResult(
            text: localAnalysis(traders: traders, follows: follows, positions: positions, account: account, settings: settings),
            source: "On-device advisor"
        )
    }

    static func reply(
        to message: String,
        history: [ChatMessage],
        traders: [Trader],
        follows: [String: FollowConfig],
        positions: [BrokerPosition],
        account: AccountSnapshot?,
        settings: CopySettings,
        config: AIConfig,
        key: String?
    ) async -> AIResult {
        let context = buildContext(traders: traders, follows: follows, positions: positions, account: account, settings: settings)

        if config.useCloud, let key, !key.isEmpty {
            let system = """
            You are FOMO AI, a copy-trading copilot inside an iOS app. Answer in under 140 words.
            Use the portfolio context. Be direct, never promise returns, and flag risk. \
            If asked to trade, explain that the user must enable live mode and that risk limits apply.
            """
            let recent = history.suffix(8).map { "\($0.role.rawValue): \($0.text)" }.joined(separator: "\n")
            let prompt = "Context:\n\(context)\n\nConversation:\n\(recent)\n\nUser: \(message)"
            if let text = try? await complete(system: system, user: prompt, config: config, key: key) {
                return AIResult(text: text, source: "Cloud · \(config.model)")
            }
        }

        return AIResult(
            text: localReply(to: message, traders: traders, follows: follows, positions: positions, account: account, settings: settings),
            source: "On-device advisor"
        )
    }

    static func plan(traders: [Trader], config: AIConfig, key: String?) async -> AllocationPlan {
        if config.useCloud, let key, !key.isEmpty {
            let roster = traders.prefix(8).map { trader in
                "id=\(trader.id) name=\(trader.name) strategy=\(trader.strategy) ytd=\(Fmt.percent(trader.ytdReturn)) month=\(Fmt.percent(trader.monthReturn)) win=\(Fmt.percent(trader.winRate, signed: false)) maxDD=\(Fmt.percent(trader.maxDrawdown, signed: false)) risk=\(trader.riskScore)/5"
            }.joined(separator: "\n")

            let system = """
            You allocate a copy-trading book. Reply with JSON only, no prose:
            {"weights":{"trader_id":0.8},"summary":"one sentence"}
            Pick 2-3 traders, weights between 0.4 and 1.0. Prefer risk-adjusted performance.
            """
            let prompt = "Traders:\n\(roster)\n\nReturn the JSON allocation."

            if let text = try? await complete(system: system, user: prompt, config: config, key: key),
               let plan = parsePlan(text, source: "AI · \(config.model)") {
                return plan
            }
        }

        return heuristicPlan(traders: traders)
    }

    // MARK: - Local analysis

    static func localAnalysis(
        traders: [Trader],
        follows: [String: FollowConfig],
        positions: [BrokerPosition],
        account: AccountSnapshot?,
        settings: CopySettings
    ) -> String {
        var lines: [String] = []

        let equity = account?.equity ?? 0
        let cash = account?.cash ?? 0
        let exposure = positions.reduce(0) { $0 + $1.marketValue }
        let exposurePercent = equity > 0 ? exposure / equity : 0
        let followed = traders.filter { follows[$0.id]?.enabled == true }

        lines.append("PORTFOLIO")
        if let account {
            lines.append("• Equity \(Fmt.money(account.equity)) · today \(Fmt.percent(account.dayPnLPercent))")
            lines.append("• Cash \(Fmt.money(account.cash)) · exposure \(Fmt.percent(exposurePercent, signed: false)) · \(positions.count) position(s)")
        } else {
            lines.append("• No broker connected yet. Add Alpaca keys in Settings.")
        }

        lines.append("")
        lines.append("COPY BOOK")
        if followed.isEmpty {
            lines.append("• You are not copying anyone. Follow 2-3 traders from the Traders tab.")
        } else {
            for trader in followed.sorted(by: { $0.score > $1.score }).prefix(4) {
                let weight = follows[trader.id]?.weight ?? 1
                lines.append("• \(trader.name) \(trader.handle) · \(trader.strategy) · weight \(Int(weight * 100))% · score \(Fmt.number(trader.score, decimals: 0))")
            }
        }

        lines.append("")
        lines.append("RISK CHECK")
        var warnings = 0
        if exposurePercent > 0.75 {
            lines.append("• Exposure is above 75%. The copy engine will stop adding risk.")
            warnings += 1
        }
        if let biggest = positions.max(by: { $0.marketValue < $1.marketValue }), equity > 0,
           biggest.marketValue / equity > 0.25 {
            lines.append("• \(biggest.symbol) is \(Fmt.percent(biggest.marketValue / equity, signed: false)) of equity. That is concentrated.")
            warnings += 1
        }
        if followed.contains(where: { $0.riskScore >= 4 }) {
            lines.append("• You follow at least one high-volatility trader. Consider a 50% weight cap on them.")
            warnings += 1
        }
        if settings.maxDailyLossPercent <= 0 {
            lines.append("• Daily loss kill switch is off. Turn it on before going live.")
            warnings += 1
        }
        if warnings == 0 {
            lines.append("• No red flags against your current limits.")
        }

        lines.append("")
        lines.append("NEXT STEP")
        if followed.isEmpty {
            lines.append("• Start with 2 traders: one lower-risk (risk ≤ 3) and one momentum name.")
        } else if settings.dryRun {
            lines.append("• You are in simulation mode. Watch a few copy events, then switch to live with a small allocation.")
        } else {
            lines.append("• Live mode is on. Keep allocation per trader at or below 10% of equity.")
        }

        return lines.joined(separator: "\n")
    }

    static func localReply(
        to message: String,
        traders: [Trader],
        follows: [String: FollowConfig],
        positions: [BrokerPosition],
        account: AccountSnapshot?,
        settings: CopySettings
    ) -> String {
        let text = message.lowercased()
        let followed = traders.filter { follows[$0.id]?.enabled == true }
        let ranked = traders.sorted { $0.score > $1.score }

        if text.contains("who") || text.contains("copy") || text.contains("best") || text.contains("pick") {
            guard let top = ranked.first else { return "No traders loaded yet. Open FOMO Connect and load a feed." }
            let second = ranked.dropFirst().first
            var reply = "Best risk-adjusted right now is \(top.name) \(top.handle) — \(top.strategy), \(Fmt.percent(top.ytdReturn)) YTD, max drawdown \(Fmt.percent(top.maxDrawdown, signed: false))."
            if let second {
                reply += "\n\nPair them with \(second.name) \(second.handle) for a different strategy. Keep total copy allocation near 20-30% of equity."
            }
            reply += "\n\nThis is paper-trading analysis, not investment advice."
            return reply
        }

        if text.contains("risk") || text.contains("drawdown") || text.contains("safe") {
            let exposure = positions.reduce(0) { $0 + $1.marketValue }
            let equity = account?.equity ?? 0
            let pct = equity > 0 ? exposure / equity : 0
            return """
            Current exposure is \(Fmt.percent(pct, signed: false)) of equity across \(positions.count) position(s).

            Your guardrails:
            • \(Int(settings.allocationPerTrader * 100))% of equity per trader
            • \(Int(settings.maxPositionPercent * 100))% max per symbol
            • \(Int(settings.maxTotalExposure * 100))% max total exposure
            • kill switch at -\(Fmt.percent(settings.maxDailyLossPercent, signed: false)) per day

            High risk scores (4-5) should get a lower copy weight. That is the single biggest lever.
            """
        }

        if text.contains("position") || text.contains("holding") || text.contains("portfolio") {
            guard !positions.isEmpty else { return "You have no open positions. Once the copy engine fires, they will show up here." }
            let rows = positions.prefix(6).map { "• \($0.symbol) · \(Fmt.qty($0.qty)) sh · \(Fmt.money($0.marketValue)) · \(Fmt.percent($0.unrealizedPLPercent))" }
            return "Open positions:\n" + rows.joined(separator: "\n")
        }

        if text.contains("sell") || text.contains("exit") {
            return "When a copied trader sells, the bot trims your matching position by the same notional, capped by what you own. Sell mirroring is \(settings.followSells ? "on" : "off"). It never shorts a symbol you do not hold."
        }

        if text.contains("fomo") || text.contains("connect") {
            return "FOMO has no public API of its own, but FOMO traders trade perps on Hyperliquid, which publishes every wallet's positions and fills. The app supports four connectors: watched Hyperliquid wallets, a simulated feed, manual import (paste, CSV/JSON, or screenshot scan), and a bridge URL you host. Open Settings → FOMO Connect to switch."
        }

        if followed.isEmpty {
            return "You are not copying anyone yet. Open the Traders tab and follow 2-3 names, or turn on AI Autopilot and I will allocate a starter book."
        }

        return """
        You are copying \(followed.count) trader(s): \(followed.prefix(3).map(\.name).joined(separator: ", ")).

        I can rank traders, review exposure, explain a copy event, or propose a new allocation. Try “who should I copy?”, “how much risk am I running?”, or “what am I holding?”.

        Add an OpenAI-compatible key in Settings → AI for full conversational answers.
        """
    }

    // MARK: - Plans

    static func heuristicPlan(traders: [Trader]) -> AllocationPlan {
        let ranked = traders.sorted { $0.score > $1.score }
        let picks = Array(ranked.prefix(3))
        guard !picks.isEmpty else {
            return AllocationPlan(weights: [:], summary: "No traders available to allocate.", createdAt: .now, source: "Quant")
        }

        let scores = picks.map { max($0.score, 1) }
        let high = scores.max() ?? 1
        let low = scores.min() ?? 1
        let spread = max(high - low, 0.001)

        var weights: [String: Double] = [:]
        for (trader, score) in zip(picks, scores) {
            let normalized = (score - low) / spread
            let weight = ((0.55 + normalized * 0.45) * 100).rounded() / 100
            weights[trader.id] = weight
        }

        let names = picks.map { "\($0.name) \(Int((weights[$0.id] ?? 0) * 100))%" }.joined(separator: ", ")
        return AllocationPlan(
            weights: weights,
            summary: "Quant autopilot selected \(names) based on risk-adjusted momentum.",
            createdAt: .now,
            source: "Quant"
        )
    }

    private static func parsePlan(_ text: String, source: String) -> AllocationPlan? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") else { return nil }
        let json = String(text[start...end])
        guard let data = json.data(using: .utf8),
              let payload = try? JSONDecoder().decode(PlanPayload.self, from: data),
              !payload.weights.isEmpty else { return nil }
        return AllocationPlan(weights: payload.weights, summary: payload.summary, createdAt: .now, source: source)
    }

    // MARK: - Context

    static func buildContext(
        traders: [Trader],
        follows: [String: FollowConfig],
        positions: [BrokerPosition],
        account: AccountSnapshot?,
        settings: CopySettings
    ) -> String {
        var lines: [String] = []
        if let account {
            lines.append("equity=\(Fmt.money(account.equity)) cash=\(Fmt.money(account.cash)) day_pnl=\(Fmt.percent(account.dayPnLPercent))")
        } else {
            lines.append("broker=not_connected")
        }
        lines.append("dry_run=\(settings.dryRun) auto_copy=\(settings.enabled) max_per_trader=\(Int(settings.allocationPerTrader * 100))%")
        lines.append("positions=" + positions.map { "\($0.symbol):\(Fmt.money($0.marketValue))" }.joined(separator: ","))
        lines.append("followed=" + traders.filter { follows[$0.id]?.enabled == true }
            .map { "\($0.id):\($0.name):weight\(follows[$0.id]?.weight ?? 1):risk\($0.riskScore)" }
            .joined(separator: ","))
        lines.append("available_traders=" + traders.prefix(8).map { "\($0.id):\($0.name):\($0.strategy):ytd\(Fmt.percent($0.ytdReturn)):dd\(Fmt.percent($0.maxDrawdown, signed: false))" }.joined(separator: ","))
        return lines.joined(separator: "\n")
    }

    // MARK: - Cloud

    private static func complete(system: String, user: String, config: AIConfig, key: String) async throws -> String {
        let base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/chat/completions") else { throw AIError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": config.model,
            "temperature": 0.4,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown"
            throw AIError.server(message.prefix(240).description)
        }

        let decoded = try JSONDecoder().decode(ChatCompletion.self, from: data)
        guard let text = decoded.choices.first?.message.content,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.empty
        }
        return text
    }
}

private struct PlanPayload: Decodable {
    var weights: [String: Double]
    var summary: String
}

private struct ChatCompletion: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }
    let choices: [Choice]
}
