import SwiftUI

struct FeedView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = 0
    @State private var showManual = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    Text("Activity").tag(0)
                    Text("Signals").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                ScrollView {
                    VStack(spacing: 10) {
                        if tab == 0 {
                            activity
                        } else {
                            signals
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
            .background(AppBackground())
            .navigationTitle("Feed")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showManual = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.lime)
                    }
                }
            }
            .sheet(isPresented: $showManual) {
                ManualTradeSheet()
            }
        }
    }

    private var activity: some View {
        Group {
            if model.events.isEmpty {
                EmptyStateView(
                    icon: "bolt.slash",
                    title: "No copy activity",
                    message: "The engine logs every copy attempt here, including skips and failures."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(model.events) { event in
                        EventRow(event: event)
                        if event.id != model.events.last?.id {
                            DividerLine()
                        }
                    }
                }
                .card(padding: 14)
            }
        }
    }

    private var signals: some View {
        Group {
            if model.signals.isEmpty {
                EmptyStateView(
                    icon: "antenna.radiowaves.left.and.right",
                    title: "No signals yet",
                    message: "Trader fills show up here. You can copy any signal manually."
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(model.signals.prefix(60)) { trade in
                        SignalRow(
                            trade: trade,
                            traderName: model.traders.first(where: { $0.id == trade.traderID })?.name ?? "FOMO trader"
                        )
                        if trade.id != model.signals.prefix(60).last?.id {
                            DividerLine()
                        }
                    }
                }
                .card(padding: 14)
            }
        }
    }
}

// MARK: - Manual entry

struct ManualTradeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var trader = "FOMO Import"
    @State private var symbol = ""
    @State private var side: TradeSide = .buy
    @State private var qty = ""
    @State private var price = ""
    @State private var isSaving = false

    private var isValid: Bool {
        !symbol.trimmingCharacters(in: .whitespaces).isEmpty
            && (Double(qty) ?? 0) > 0
            && (Double(price) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Mirror a trade you see in FOMO. It goes through the same risk checks and simulation mode as automatic copies.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.textSecondary)

                    field("TRADER") {
                        TextField("Trader name", text: $trader)
                    }

                    field("SYMBOL") {
                        TextField("AAPL", text: $symbol)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    }

                    Picker("Side", selection: $side) {
                        Text("Buy").tag(TradeSide.buy)
                        Text("Sell").tag(TradeSide.sell)
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        field("QUANTITY") {
                            TextField("10", text: $qty)
                                .keyboardType(.decimalPad)
                        }
                        field("PRICE") {
                            TextField("242.50", text: $price)
                                .keyboardType(.decimalPad)
                        }
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(Color.appBG)
                            } else {
                                Image(systemName: "doc.on.doc.fill")
                            }
                            Text(isSaving ? "Sending…" : "Copy this trade")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!isValid || isSaving)
                    .opacity(isValid ? 1 : 0.5)

                    Text("Trades are sized by your allocation settings, not by the quantity above. The quantity and price are used as the signal reference.")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(16)
            }
            .background(AppBackground())
            .navigationTitle("Log FOMO trade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
    }

    private func submit() {
        guard let quantity = Double(qty), let fill = Double(price) else { return }
        isSaving = true
        Task {
            await model.addManualTrade(
                symbol: symbol,
                side: side,
                qty: quantity,
                price: fill,
                traderName: trader
            )
            isSaving = false
            dismiss()
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.7)
                .foregroundStyle(Color.textSecondary)
            content()
                .font(.system(size: 15))
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.cardAlt)
                )
        }
    }
}
