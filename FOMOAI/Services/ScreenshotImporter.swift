import UIKit
import Vision

enum ScreenshotError: LocalizedError {
    case badImage
    case noText

    var errorDescription: String? {
        switch self {
        case .badImage: return "Could not read that image."
        case .noText: return "No trades found in the screenshot."
        }
    }
}

/// Pulls tickers, sides, quantities, and prices out of a FOMO screenshot using Vision OCR.
enum ScreenshotImporter {
    static func parse(image: UIImage) async throws -> [ParsedTrade] {
        let lines = try await recognizeText(in: image)
        let trades = parse(lines: lines)
        guard !trades.isEmpty else { throw ScreenshotError.noText }
        return trades
    }

    // MARK: - OCR

    private static func recognizeText(in image: UIImage) async throws -> [String] {
        guard let cgImage = image.cgImage else { throw ScreenshotError.badImage }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String], Error>) in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Parsing

    private static let tickerRegex = try! NSRegularExpression(pattern: "\\b[A-Z]{2,5}\\b")
    private static let numberRegex = try! NSRegularExpression(pattern: "\\$?\\d[\\d,]*(?:\\.\\d+)?")

    private static let blacklist: Set<String> = [
        "BUY", "SELL", "SOLD", "BOUGHT", "SHARE", "SHARES", "PRICE", "TOTAL", "ORDER",
        "MARKET", "LIMIT", "FILLED", "FILL", "TODAY", "FOMO", "USD", "THE", "AND", "FOR",
        "YOU", "YOUR", "ALL", "NEW", "FROM", "WITH", "THIS", "THAT", "GAIN", "LOSS", "PROFIT",
        "CASH", "STOCK", "STOCKS", "ETF", "CEO", "IPO", "YTD", "AM", "PM", "AVG", "COST",
        "OPEN", "CLOSE", "HIGH", "LOW", "VOL", "AI"
    ]

    static func parse(lines: [String]) -> [ParsedTrade] {
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var results: [ParsedTrade] = []

        for (index, line) in cleaned.enumerated() {
            guard let symbol = ticker(in: line) else { continue }

            let context = ([line] + Array(cleaned.dropFirst(index + 1).prefix(2))).joined(separator: " ")
            let lowered = context.lowercased()

            let hasSell = lowered.contains("sell") || lowered.contains("sold") || lowered.contains("exit")
            let hasBuy = lowered.contains("buy") || lowered.contains("bought") || lowered.contains("add")
            let hasSide = hasSell || hasBuy
            let hasDollar = context.contains("$")
            guard hasSide || hasDollar else { continue }

            let numbers = matches(for: numberRegex, in: context)
            var price = 0.0
            var quantity = 0.0

            for raw in numbers {
                let value = ImportParser.number(raw)
                if raw.contains(".") || raw.contains("$") {
                    if price == 0 { price = value }
                } else if quantity == 0 {
                    quantity = value
                }
            }

            if price == 0 { price = DemoData.price(for: symbol) }
            if quantity == 0 { quantity = 1 }

            let confidence = 0.35
                + (hasSide ? 0.25 : 0)
                + (hasDollar ? 0.15 : 0)
                + (quantity > 0 ? 0.1 : 0)

            results.append(
                ParsedTrade(
                    symbol: symbol,
                    side: hasSell ? .sell : .buy,
                    quantity: quantity,
                    price: price,
                    confidence: confidence
                )
            )
        }

        // Dedupe by symbol + side, keeping the highest confidence.
        var best: [String: ParsedTrade] = [:]
        for trade in results {
            let key = "\(trade.symbol)-\(trade.side.rawValue)"
            if let existing = best[key], existing.confidence >= trade.confidence { continue }
            best[key] = trade
        }

        return best.values
            .sorted { $0.confidence > $1.confidence }
            .prefix(12)
            .map { $0 }
    }

    private static func ticker(in line: String) -> String? {
        let matches = matches(for: tickerRegex, in: line.uppercased())
        return matches.first { !blacklist.contains($0) }
    }

    private static func matches(for regex: NSRegularExpression, in text: String) -> [String] {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let matchRange = Range(match.range, in: text) else { return nil }
            return String(text[matchRange])
        }
    }
}
