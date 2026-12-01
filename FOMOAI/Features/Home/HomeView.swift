import SwiftUI
import Charts

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showConnections = false
    @State private var showLiveConfirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header

                    if !model.isConfigured {
                        setupBanner
                    }

                    equityCard
                    statsRow
                    engineCard(model: model)
                    positionsSection
                    activitySection
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(AppBackground())
            .scrollIndicators(.hidden)
            .refreshable {
                await model.refreshAccount()
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showConnections) {
                ConnectionsView()
            }
            .alert(model.usePaper ? "Turn off simulation?" : "Go live with real money?", isPresented: $showLiveConfirm) {
                Button("Cancel", role: .cancel) {}
                if model.usePaper {
                    Button("Send to paper") {
                        model.settings.dryRun = false
                        model.showToast("Simulation off. Orders go to Alpaca paper.")
                    }
                } else {
                    Button("Go live", role: .destructive) {
                        model.settings.dryRun = false
                        model.showToast("Live mode on. Risk limits still apply.")
                    }
                }
            } message: {
                Text("\(model.botEngine == .ai ? "The AI bot" : "The copy engine") will send market orders to your \(model.usePaper ? "paper" : "live") Alpaca account. Start small.")
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("FOMO AI")
                    .font(.system(size: 27, weight: .heavy, design: .rounded))
                Text(model.statusLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.textSecondary)
            }

            Spacer()

            HStack(spacing: 14) {
                statusBadge(title: "ALPACA", on: model.isConfigured, tint: .lime)
                statusBadge(title: "FOMO", on: !model.traders.isEmpty, tint: .violet)
            }
        }
    }

    private func statusBadge(title: String, on: Bool, tint: Color) -> some View {
        VStack(spacing: 4) {
            StatusDot(on: on, tint: tint)
            Text(title)
                .font(.system(size: 8, weight: .heavy, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(Color.textSecondary)
        }
    }

    // MARK: - Setup

    private var setupBanner: some View {
        Button {
            showConnections = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.appBG)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.lime))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Connect Alpaca")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Add paper keys to start mirroring trades.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.textSecondary)
            }
            .card(padding: 12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Equity

    private var equityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("PORTFOLIO VALUE")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(Color.textSecondary)

                Spacer()

                Pill(
                    text: model.settings.dryRun ? "Simulation" : "Live",
                    tint: model.settings.dryRun ? .lime : .negative
                )
            }

            Text(model.account.map { Fmt.money($0.equity) } ?? "—")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            HStack(spacing: 8) {
                if let account = model.account {
                    changePill(account.dayPnL, percent: account.dayPnLPercent)
                    Text("today")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                } else {
                    Text("No account connected")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }

                Spacer()

                if let clock = model.marketClock {
                    HStack(spacing: 5) {
                        StatusDot(on: clock.isOpen, tint: clock.isOpen ? .positive : .warning)
                        Text(clock.isOpen ? "Market open" : "Market closed")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.textSecondary)
                    }
                }

                if model.isRefreshing {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(.lime)
                }
            }

            equityChart
        }
        .card()
    }

    private var equityChart: some View {
        Group {
            if model.equityHistory.count > 1 {
                Chart(model.equityHistory) { point in
                    AreaMark(
                        x: .value("Time", point.date),
                        y: .value("Equity", point.equity)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.lime.opacity(0.35), Color.lime.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Equity", point.equity)
                    )
                    .foregroundStyle(Color.lime)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: yDomain)
                .frame(height: 84)
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.cardAlt)
                    .frame(height: 84)
                    .overlay(
                        Text("Equity curve appears after a few refreshes")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.textSecondary)
                    )
            }
        }
    }

    private var yDomain: ClosedRange<Double> {
        let values = model.equityHistory.map(\.equity)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.25, max(high * 0.002, 1))
        return (low - padding)...(high + padding)
    }

    private func changePill(_ value: Double, percent: Double) -> some View {
        let tint: Color = value >= 0 ? .positive : .negative
        return HStack(spacing: 3) {
            Image(systemName: value >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 9, weight: .bold))
            Text("\(Fmt.money(abs(value))) · \(Fmt.percent(percent))")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.14)))
    }

    // MARK: - Stats

    private var statsRow: some View {
        HStack(spacing: 8) {
            StatTile(
                label: "Cash",
                value: model.account.map { Fmt.compactMoney($0.cash) } ?? "—",
                icon: "dollarsign.circle"
            )
            StatTile(
                label: "Exposure",
                value: model.account == nil ? "—" : Fmt.percent(model.exposurePercent, signed: false),
                tint: model.exposurePercent > 0.8 ? .warning : .white,
                icon: "chart.pie.fill"
            )
            StatTile(
                label: "Copies",
                value: "\(model.copiesToday)",
                tint: .lime,
                icon: "bolt.fill"
            )
        }
    }

    // MARK: - Engine

    private func engineCard(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Trading engine")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(engineSubtitle(model))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Toggle("", isOn: $bound.settings.enabled)
                    .labelsHidden()
                    .tint(.lime)
            }

            Picker("Engine", selection: $bound.botEngine) {
                ForEach(BotEngine.allCases) { engine in
                    Text(engine.title).tag(engine)
                }
            }
            .pickerStyle(.segmented)

            DividerLine()

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.settings.dryRun ? "Simulation" : "Live trading")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(model.settings.dryRun ? "Orders are logged, not sent." : "Orders are sent to Alpaca.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { model.settings.dryRun },
                    set: { value in
                        if value {
                            model.settings.dryRun = true
                        } else {
                            // Going live always needs an explicit confirmation.
                            showLiveConfirm = true
                        }
                    }
                ))
                .labelsHidden()
                .tint(.lime)
            }

            if model.botEngine == .ai {
                aiPlanSection
            }

            if model.botEngine == .ai {
                Button {
                    Task { await model.runAIBotCycle(manual: true) }
                } label: {
                    HStack(spacing: 8) {
                        if model.isRunningAI {
                            ProgressView().tint(Color.appBG)
                        } else {
                            Image(systemName: "brain.head.profile")
                        }
                        Text(model.isRunningAI ? "Thinking…" : "Run AI cycle now")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isRunningAI)
            } else {
                Button {
                    Task { await model.runCopyCycle(manual: true) }
                } label: {
                    HStack(spacing: 8) {
                        if model.isRunningCycle {
                            ProgressView().tint(Color.appBG)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(model.isRunningCycle ? "Copying…" : "Run copy cycle now")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isRunningCycle)
            }

            if model.settings.dryRun {
                if model.isConfigured {
                    Button {
                        showLiveConfirm = true
                    } label: {
                        Text("Switch to live trading…")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            } else {
                Button {
                    model.settings.dryRun = true
                    model.showToast("Back to simulation.")
                } label: {
                    Text("Back to simulation")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.lime)
                }
            }
        }
        .card()
    }

    private func engineSubtitle(_ model: AppModel) -> String {
        guard model.settings.enabled else { return "Paused" }
        switch model.botEngine {
        case .copy:
            return "Watching \(model.followedTraders.count) traders"
        case .ai:
            return model.isConfigured ? "Reads the market every 5 min" : "Connect Alpaca to start"
        }
    }

    private var aiPlanSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LATEST AI CALL")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(Color.textSecondary)
                Spacer()
                if !model.aiSource.isEmpty {
                    Text(model.aiSource)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.textSecondary.opacity(0.8))
                }
            }

            if model.aiSummary.isEmpty {
                Text("No cycle yet. The bot will read real candles and pick its own trades.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary)
            } else {
                Text(model.aiSummary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(model.aiDecisions) { decision in
                    HStack(spacing: 8) {
                        Text(decision.action.label.uppercased())
                            .font(.system(size: 9, weight: .heavy, design: .rounded))
                            .foregroundStyle(decision.action == .buy ? Color.positive : Color.negative)
                            .frame(width: 38, alignment: .leading)
                        Text(decision.symbol)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                        Text(String(format: "%.0f%%", decision.weight * 100))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.textSecondary)
                        Spacer()
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.cardAlt))
    }

    // MARK: - Positions

    private var positionsSection: some View {
        VStack(spacing: 9) {
            SectionHeader(title: "POSITIONS")

            if model.positions.isEmpty {
                EmptyStateView(
                    icon: "chart.pie",
                    title: "No open positions",
                    message: model.isConfigured ? "Copied trades will appear here." : "Connect Alpaca to see your book."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(model.positions) { position in
                        PositionRow(position: position)
                        if position.id != model.positions.last?.id {
                            DividerLine()
                        }
                    }
                }
                .card(padding: 14)
            }
        }
    }

    // MARK: - Activity

    private var activitySection: some View {
        VStack(spacing: 9) {
            SectionHeader(title: "RECENT ACTIVITY")

            if model.events.isEmpty {
                EmptyStateView(
                    icon: "bolt.slash",
                    title: "Nothing yet",
                    message: "Run a copy cycle or wait for your traders to fill."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(model.events.prefix(4)) { event in
                        EventRow(event: event)
                        if event.id != model.events.prefix(4).last?.id {
                            DividerLine()
                        }
                    }
                }
                .card(padding: 14)
            }
        }
    }
}
