import Foundation

struct ImportResult {
    var traders: [Trader]
    var trades: [TraderTrade]
    var summary: String

    var isEmpty: Bool { trades.isEmpty }
}

/// Best-effort parser for JSON, CSV, and copied text coming out of FOMO.
enum ImportParser {
    // MARK: - Entry point

    static func parse(text: String) -> ImportResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ImportResult(traders: [], trades: [], summary: "Nothing to import.")
        }

        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            let result = parseJSON(object)
            if !result.trades.isEmpty { return result }
        }

        return parseCSV(trimmed)
    }

    // MARK: - JSON

    private struct Group {
        var id: String
        var name: String
        var handle: String
        var trades: [TraderTrade] = []
    }

    private static func parseJSON(_ object: Any) -> ImportResult {
        var groups: [String: Group] = [:]

        func group(named name: String, handle rawHandle: String) -> Group {
            let handle = normalizeHandle(rawHandle.isEmpty ? name : rawHandle)
            let id = "imp-" + slug(handle)
            return groups[id] ?? Group(id: id, name: name.isEmpty ? handle : name, handle: handle)
        }

        func addTrade(_ dict: [String: Any], fallbackName: String, fallbackHandle: String) {
            let name = (dict["trader"] as? String)
                ?? (dict["trader_name"] as? String)
                ?? fallbackName
            let handle = (dict["handle"] as? String) ?? fallbackHandle
            var bucket = group(named: name, handle: handle)
            if let trade = trade(from: dict, traderID: bucket.id) {
                bucket.trades.append(trade)
            }
            groups[bucket.id] = bucket
        }

        func addTrader(_ dict: [String: Any]) {
            let name = (dict["name"] as? String) ?? (dict["trader"] as? String) ?? "FOMO Trader"
            let handle = (dict["handle"] as? String) ?? name
            var bucket = group(named: name, handle: handle)
            if let tradeArray = dict["trades"] as? [[String: Any]] {
                for raw in tradeArray {
                    if let trade = trade(from: raw, traderID: bucket.id) {
                        bucket.trades.append(trade)
                    }
                }
            }
            groups[bucket.id] = bucket
        }

        if let dict = object as? [String: Any] {
            if let traders = dict["traders"] as? [[String: Any]] {
                traders.forEach(addTrader)
            }
            if let trades = dict["trades"] as? [[String: Any]] {
                trades.forEach { addTrade($0, fallbackName: "FOMO Import", fallbackHandle: "@import") }
            }
        } else if let array = object as? [[String: Any]] {
            for item in array {
                if item["trades"] != nil || (item["name"] != nil && item["symbol"] == nil) {
                    addTrader(item)
                } else {
                    addTrade(item, fallbackName: "FOMO Import", fallbackHandle: "@import")
                }
            }
        }

        let populated = groups.values.filter { !$0.trades.isEmpty }
        let traders = populated.map { makeTrader(id: $0.id, name: $0.name, handle: $0.handle, trades: $0.trades) }
        let trades = populated.flatMap(\.trades).sorted { $0.executedAt > $1.executedAt }

        return ImportResult(
            traders: traders,
            trades: trades,
            summary: "Imported \(trades.count) trades from \(traders.count) trader(s)."
        )
    }

    // MARK: - CSV

    private static func parseCSV(_ text: String) -> ImportResult {
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        guard !lines.isEmpty else {
            return ImportResult(traders: [], trades: [], summary: "Nothing to import.")
        }

        var rows = lines.map(splitLine)
        var columns: [String: Int] = [:]

        if let first = rows.first, first.contains(where: { $0.lowercased().contains("symbol") || $0.lowercased().contains("ticker") }) {
            for (index, name) in first.enumerated() {
                columns[name.lowercased().trimmingCharacters(in: .whitespaces)] = index
            }
            rows.removeFirst()
        }

        var groups: [String: Group] = [:]

        for row in rows {
            func column(_ names: String...) -> String? {
                for name in names {
                    if let index = columns[name], index < row.count {
                        let value = row[index].trimmingCharacters(in: .whitespaces)
                        if !value.isEmpty { return value }
                    }
                }
                return nil
            }

            func positional(_ index: Int) -> String? {
                guard index < row.count else { return nil }
                let value = row[index].trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }

            let symbolRaw = column("symbol", "ticker")
                ?? (row.count >= 5 ? positional(1) : positional(0))
            guard let symbolRaw, !symbolRaw.isEmpty else { continue }

            let sideRaw = (column("side", "action")
                ?? (row.count >= 5 ? positional(2) : positional(1))
                ?? "buy").lowercased()

            let qtyRaw = column("qty", "quantity", "shares")
                ?? (row.count >= 5 ? positional(3) : positional(2))
            let priceRaw = column("price", "fill_price", "avg_price")
                ?? (row.count >= 5 ? positional(4) : positional(3))

            let qty = number(qtyRaw)
            let price = number(priceRaw)
            guard qty > 0, price > 0 else { continue }

            let dateRaw = column("date", "executed_at", "time")
                ?? (row.count >= 5 ? positional(0) : nil)
            let date = dateRaw.flatMap(DateParser.parse) ?? .now

            let traderName = column("trader", "trader_name", "name") ?? "FOMO Import"
            let handle = column("handle") ?? "@import"
            let bucket = groups["imp-" + slug(normalizeHandle(handle))] ??
                Group(id: "imp-" + slug(normalizeHandle(handle)), name: traderName, handle: normalizeHandle(handle))

            let side: TradeSide = sideRaw.contains("sell") || sideRaw == "s" || sideRaw == "sold" ? .sell : .buy
            let trade = TraderTrade(
                id: UUID().uuidString,
                traderID: bucket.id,
                symbol: symbolRaw.uppercased().replacingOccurrences(of: "$", with: ""),
                side: side,
                quantity: qty,
                price: price,
                executedAt: date,
                note: "Imported from CSV"
            )

            var updated = bucket
            updated.trades.append(trade)
            groups[bucket.id] = updated
        }

        let populated = groups.values.filter { !$0.trades.isEmpty }
        let traders = populated.map { makeTrader(id: $0.id, name: $0.name, handle: $0.handle, trades: $0.trades) }
        let trades = populated.flatMap(\.trades).sorted { $0.executedAt > $1.executedAt }

        return ImportResult(
            traders: traders,
            trades: trades,
            summary: trades.isEmpty ? "No valid rows found. Check date, symbol, side, qty, price." : "Imported \(trades.count) trades."
        )
    }

    private static func splitLine(_ line: String) -> [String] {
        line.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    }

    // MARK: - Shared helpers

    static func makeTrader(id: String, name: String, handle: String, trades: [TraderTrade]) -> Trader {
        let symbols = Array(Set(trades.map(\.symbol))).sorted()
        let seed = UInt64(abs(handle.unicodeScalars.reduce(0) { $0 + Int($1.value) })) + 7
        var rng = SeededGenerator(seed: seed)
        var curve: [Double] = [0]
        var value = 0.0
        for _ in 1..<24 {
            value += rng.double(in: -0.008...0.015)
            curve.append(value)
        }

        return Trader(
            id: id,
            name: name,
            handle: handle,
            bio: "Imported from FOMO. Trades are mirrored manually or through import.",
            strategy: "Imported",
            ytdReturn: 0,
            monthReturn: 0,
            winRate: 0,
            maxDrawdown: 0,
            followers: 0,
            riskScore: 3,
            sparkline: curve,
            symbols: symbols,
            source: .imported,
            updatedAt: .now
        )
    }

    static func normalizeHandle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "@import" }
        return trimmed.hasPrefix("@") ? trimmed : "@" + trimmed
    }

    static func slug(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let mapped = raw.lowercased().unicodeScalars.map { scalar in
            allowed.contains(scalar) ? Character(scalar) : "-"
        }
        let collapsed = String(mapped).split(separator: "-").joined(separator: "-")
        return collapsed.isEmpty ? "trader" : collapsed
    }

    static func number(_ raw: String?) -> Double {
        guard let raw else { return 0 }
        let cleaned = raw
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "+", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Double(cleaned) ?? 0
    }

    private static func numberValue(_ value: Any?) -> Double {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let string = value as? String { return number(string) }
        return 0
    }

    private static func trade(from dict: [String: Any], traderID: String) -> TraderTrade? {
        guard let symbolRaw = (dict["symbol"] as? String) ?? (dict["ticker"] as? String) else { return nil }
        let symbol = symbolRaw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !symbol.isEmpty else { return nil }

        let sideRaw = ((dict["side"] as? String) ?? (dict["action"] as? String) ?? "buy").lowercased()
        let side: TradeSide = sideRaw.contains("sell") || sideRaw == "s" || sideRaw == "sold" ? .sell : .buy

        let qty = numberValue(dict["qty"] ?? dict["quantity"] ?? dict["shares"])
        let price = numberValue(dict["price"] ?? dict["fill_price"] ?? dict["avg_price"])
        guard qty > 0, price > 0 else { return nil }

        let dateString = (dict["date"] as? String)
            ?? (dict["executed_at"] as? String)
            ?? (dict["time"] as? String)
            ?? ""
        let date = DateParser.parse(dateString) ?? .now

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
}
