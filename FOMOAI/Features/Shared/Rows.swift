import SwiftUI

struct EventRow: View {
    var event: CopyEvent

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: event.status.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(event.status.tint)
                .frame(width: 30, height: 30)
                .background(Circle().fill(event.status.tint.opacity(0.12)))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(event.symbol)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                    Text(event.side.label.uppercased())
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(event.side.tint)
                    Text("· \(event.traderName)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                }
                Text(event.message)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 3) {
                if event.executedNotional > 0 {
                    Text(Fmt.money(event.executedNotional))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                Text(Fmt.timeAgo(event.date))
                    .font(.system(size: 9))
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.vertical, 8)
    }
}

struct PositionRow: View {
    var position: BrokerPosition

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(position.symbol)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text("\(Fmt.qty(position.qty)) sh @ \(Fmt.money(position.avgEntryPrice))")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.textSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.money(position.marketValue))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(Fmt.percent(position.unrealizedPLPercent))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(position.unrealizedPL >= 0 ? Color.positive : Color.negative)
            }
        }
        .padding(.vertical, 7)
    }
}

struct SignalRow: View {
    @Environment(AppModel.self) private var model
    var trade: TraderTrade
    var traderName: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: trade.side.icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(trade.side.tint)
                .frame(width: 30, height: 30)
                .background(Circle().fill(trade.side.tint.opacity(0.12)))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(trade.symbol)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                    Text("\(Fmt.qty(trade.quantity)) @ \(Fmt.money(trade.price))")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let intent = trade.intent, intent.isShort {
                // Alpaca spot crypto cannot short, so do not offer a copy button
                // that could only fail. The skip reason still lands in the feed.
                Text("Spot only")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
            } else {
                Button {
                    Task { await model.copySignal(trade) }
                } label: {
                    Text("Copy")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.lime)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.lime.opacity(0.14)))
                }
            }
        }
        .padding(.vertical, 8)
    }

    private var subtitle: String {
        var parts = [traderName]
        if let intent = trade.intent {
            parts.append(intent.label)
        }
        parts.append(Fmt.timeAgo(trade.executedAt))
        return parts.joined(separator: " · ")
    }
}

struct DividerLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
    }
}
