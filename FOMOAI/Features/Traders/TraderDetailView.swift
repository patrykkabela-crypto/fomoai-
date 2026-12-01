import SwiftUI
import Charts

struct TraderDetailView: View {
    @Environment(AppModel.self) private var model
    var trader: Trader

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profile
                statsGrid
                performanceCard
                followCard(model: model)
                tradesCard
                bioCard
            }
            .padding(16)
        }
        .background(AppBackground())
        .scrollIndicators(.hidden)
        .navigationTitle(trader.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var profile: some View {
        HStack(spacing: 14) {
            GradientAvatar(name: trader.name, size: 66)

            VStack(alignment: .leading, spacing: 5) {
                Text(trader.name)
                    .font(.system(size: 21, weight: .heavy, design: .rounded))
                Text(trader.handle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.textSecondary)

                HStack(spacing: 5) {
                    Pill(text: trader.strategy, tint: .violet)
                    Pill(text: "Risk \(trader.riskScore) · \(trader.riskLabel)", tint: trader.riskTint)
                }
            }

            Spacer(minLength: 0)
        }
        .card()
    }

    private var statsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            MiniStat(label: "YTD", value: Fmt.percent(trader.ytdReturn), tint: trader.ytdReturn >= 0 ? .positive : .negative)
            MiniStat(label: "30 days", value: Fmt.percent(trader.monthReturn), tint: trader.monthReturn >= 0 ? .positive : .negative)
            MiniStat(label: "Win rate", value: Fmt.percent(trader.winRate, signed: false))
            MiniStat(label: "Max DD", value: Fmt.percent(trader.maxDrawdown, signed: false), tint: .warning)
            if trader.source == .hyperliquid {
                MiniStat(label: "Account", value: Fmt.compactMoney(trader.accountValue ?? 0))
            } else {
                MiniStat(label: "Followers", value: trader.followers.formatted())
            }
            MiniStat(label: "Score", value: Fmt.number(trader.score, decimals: 0), tint: .lime)
        }
    }

    private var performanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PERFORMANCE")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(Color.textSecondary)
                Spacer()
                Text("30-day cumulative")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.textSecondary)
            }

            Chart(Array(trader.sparkline.enumerated()), id: \.offset) { item in
                AreaMark(
                    x: .value("Point", item.offset),
                    y: .value("Return", item.element)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.lime.opacity(0.30), Color.lime.opacity(0.01)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Point", item.offset),
                    y: .value("Return", item.element)
                )
                .foregroundStyle(Color.lime)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .interpolationMethod(.catmullRom)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: sparklineDomain)
            .frame(height: 120)
        }
        .card()
    }

    private var sparklineDomain: ClosedRange<Double> {
        let low = trader.sparkline.min() ?? 0
        let high = trader.sparkline.max() ?? 1
        let padding = max((high - low) * 0.2, 0.005)
        return (low - padding)...(high + padding)
    }

    private func followCard(model: AppModel) -> some View {
        let following = model.isFollowing(trader.id)

        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Copy this trader")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(following ? "Trades are mirrored automatically." : "Follow to add them to your copy book.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { model.isFollowing(trader.id) },
                    set: { model.setFollowing(trader.id, $0) }
                ))
                .labelsHidden()
                .tint(.lime)
            }

            if following {
                DividerLine()

                HStack {
                    Text("Copy weight")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(Int((model.weight(for: trader.id) * 100).rounded()))%")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.lime)
                        .monospacedDigit()
                }

                Slider(
                    value: Binding(
                        get: { model.weight(for: trader.id) },
                        set: { model.setWeight(trader.id, $0) }
                    ),
                    in: 0.1...1.5,
                    step: 0.05
                )
                .tint(.lime)

                Text("Base size is \(Int(model.settings.allocationPerTrader * 100))% of equity per trade, scaled by this weight. Risk limits always override.")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.textSecondary)

                if let latest = model.trades(for: trader.id).first {
                    Button {
                        Task { await model.copySignal(latest) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.doc")
                            Text("Copy latest trade · \(latest.symbol)")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .card()
    }

    private var tradesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "RECENT TRADES")

            let trades = model.trades(for: trader.id)
            if trades.isEmpty {
                EmptyStateView(
                    icon: "clock",
                    title: "No trades yet",
                    message: "New fills from this trader will show up here."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(trades.prefix(8)) { trade in
                        SignalRow(trade: trade, traderName: trader.name)
                        if trade.id != trades.prefix(8).last?.id {
                            DividerLine()
                        }
                    }
                }
                .card(padding: 14)
            }
        }
    }

    private var bioCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ABOUT")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)
            Text(trader.bio)
                .font(.system(size: 13))
                .foregroundStyle(Color.textSecondary)
            Text("Past performance does not predict future results. Copy trading is risky; size positions carefully.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary.opacity(0.7))
        }
        .card()
    }
}

struct MiniStat: View {
    var label: String
    var value: String
    var tint: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .heavy, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(Color.textSecondary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.cardAlt)
        )
    }
}
