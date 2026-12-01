import SwiftUI
import PhotosUI

struct FOMOConnectView: View {
    @Environment(AppModel.self) private var model
    @State private var paste = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var parsed: [ParsedTrade] = []
    @State private var showParsed = false
    @State private var showManual = false
    @State private var isScanning = false
    @State private var walletAddress = ""
    @State private var walletLabel = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                modeSection

                switch model.connectorMode {
                case .demo:
                    demoSection
                case .hyperliquid:
                    walletSection
                case .imported:
                    importSection
                case .bridge:
                    bridgeSection(model: model)
                }

                disclaimer
            }
            .padding(16)
        }
        .background(AppBackground())
        .scrollIndicators(.hidden)
        .navigationTitle("FOMO Connect")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showParsed) {
            parsedSheet
        }
        .sheet(isPresented: $showManual) {
            ManualTradeSheet()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await scan(item) }
        }
    }

    // MARK: - Mode

    private var modeSection: some View {
        VStack(spacing: 8) {
            ForEach(ConnectorMode.allCases) { mode in
                Button {
                    model.connectorMode = mode
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(model.connectorMode == mode ? Color.appBG : Color.lime)
                            .frame(width: 36, height: 36)
                            .background(
                                Circle().fill(model.connectorMode == mode ? Color.lime : Color.lime.opacity(0.12))
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.title)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text(mode.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(Color.textSecondary)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 2)

                        Image(systemName: model.connectorMode == mode ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(model.connectorMode == mode ? Color.lime : Color.textSecondary)
                    }
                    .card(padding: 11)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Demo

    private var demoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DEMO FEED")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)

            Text("\(model.traders.count) simulated traders stream new fills while the app is open. The bot copies them in simulation mode so you can watch the full pipeline.")
                .font(.system(size: 12))
                .foregroundStyle(Color.textSecondary)

            HStack(spacing: 8) {
                StatTile(label: "Traders", value: "\(model.traders.count)", tint: .violet, icon: "person.2.fill")
                StatTile(label: "Signals", value: "\(model.signals.count)", tint: .lime, icon: "antenna.radiowaves.left.and.right")
            }

            Button {
                model.resetDemoFeed()
            } label: {
                Text("Reset demo feed")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .card()
    }

    // MARK: - Wallets (Hyperliquid)

    private var walletSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("WATCHED WALLETS")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)

            Text("FOMO traders trade perps on Hyperliquid, where positions and fills are public. Paste a trader's wallet address to mirror their long trades.")
                .font(.system(size: 11))
                .foregroundStyle(Color.textSecondary)

            TextField("0x wallet address", text: $walletAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .font(.system(size: 12, design: .monospaced))
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            TextField("Label (optional)", text: $walletLabel)
                .autocorrectionDisabled()
                .font(.system(size: 12))
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            Button {
                let address = walletAddress
                let label = walletLabel
                Task {
                    let added = await model.addWallet(address, label: label)
                    if added {
                        walletAddress = ""
                        walletLabel = ""
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    if model.isTesting {
                        ProgressView().tint(Color.appBG)
                    } else {
                        Image(systemName: "plus.circle.fill")
                    }
                    Text(model.isTesting ? "Checking wallet…" : "Add wallet")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(walletAddress.trimmingCharacters(in: .whitespaces).isEmpty || model.isTesting)

            if !model.wallets.isEmpty {
                DividerLine()

                VStack(spacing: 0) {
                    ForEach(model.wallets) { wallet in
                        HStack(spacing: 10) {
                            Image(systemName: "wallet.pass.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.lime)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.lime.opacity(0.12)))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(wallet.displayName)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .lineLimit(1)
                                Text(wallet.address)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Color.textSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer(minLength: 4)

                            if model.isFollowing(wallet.address) {
                                Pill(text: "Copying", tint: .lime)
                            }

                            Button {
                                model.removeWallet(wallet.address)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.negative)
                                    .padding(7)
                                    .background(Circle().fill(Color.negative.opacity(0.10)))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 7)

                        if wallet.id != model.wallets.last?.id {
                            DividerLine()
                        }
                    }
                }
            }

            // MARK: Discovery

            DividerLine()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TOP HYPERLIQUID ACCOUNTS")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(Color.textSecondary)
                    Text("Public leaderboard · sorted by account value")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.textSecondary.opacity(0.8))
                }
                Spacer()
                Button {
                    Task { await model.discoverTraders(force: true) }
                } label: {
                    HStack(spacing: 5) {
                        if model.isDiscovering {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(model.discoveredTraders.isEmpty ? "Load" : "Refresh")
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.lime)
                .disabled(model.isDiscovering)
            }

            if model.isDiscovering && model.discoveredTraders.isEmpty {
                Text("Downloading the leaderboard… this can take a few seconds.")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.textSecondary)
            }

            if !model.discoveredTraders.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(model.discoveredTraders.prefix(12))) { item in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .lineLimit(1)
                                Text("\(Fmt.compactMoney(item.accountValue)) · 30d \(Fmt.percent(item.monthReturn))")
                                    .font(.system(size: 9))
                                    .foregroundStyle(item.monthReturn >= 0 ? Color.positive : Color.negative)
                            }

                            Spacer(minLength: 4)

                            if model.isWatching(item.address) {
                                Pill(text: "Watching", tint: .lime)
                            } else {
                                Button {
                                    Task { _ = await model.addWallet(item.address, label: item.displayName ?? "") }
                                } label: {
                                    Text("Watch")
                                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                                        .foregroundStyle(Color.lime)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(Color.lime.opacity(0.14)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 7)

                        if item.id != model.discoveredTraders.prefix(12).last?.id {
                            DividerLine()
                        }
                    }
                }
            }

            if let message = model.connectionMessage {
                Text(message)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(3)
            }

            Text("Where to find a wallet: open the trader in FOMO and copy the 0x… address shown on their profile or receive screen (or paste any Hyperliquid address from the leaderboard above). Fills arrive within one engine cycle (20s). Short entries are logged but not copied, because Alpaca paper crypto is spot-only.")
                .font(.system(size: 9))
                .foregroundStyle(Color.textSecondary.opacity(0.85))
                .lineSpacing(2)
        }
        .card()
    }

    // MARK: - Import

    private var importSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("IMPORT TRADES")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)

            ZStack(alignment: .topLeading) {
                if paste.isEmpty {
                    Text("Paste JSON, CSV, or copied FOMO rows…")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                }

                TextEditor(text: $paste)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 140)
                    .padding(6)
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.cardAlt)
            )

            Button {
                let result = model.importText(paste)
                if !result.isEmpty { paste = "" }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "square.and.arrow.down")
                    Text("Import text")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(paste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 6) {
                        if isScanning {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "camera.viewfinder")
                        }
                        Text(isScanning ? "Scanning…" : "Scan screenshot")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())

                Button {
                    showManual = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.pencil")
                        Text("Log a trade")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            Text("Accepted formats:\n• JSON: {\"traders\":[{\"name\":\"Maya\",\"trades\":[{\"symbol\":\"AAPL\",\"side\":\"buy\",\"qty\":10,\"price\":242.5,\"date\":\"2026-11-20T14:30:00Z\"}]}]}\n• CSV: date,symbol,side,qty,price\n• Screenshot: scanned on-device with Vision OCR, then you confirm.")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Color.textSecondary.opacity(0.85))
                .lineSpacing(3)

            if !model.importedTrades.isEmpty {
                Text("\(model.importedTrades.count) imported trades stored on this device.")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.lime)
            }
        }
        .card()
    }

    // MARK: - Bridge

    private func bridgeSection(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(alignment: .leading, spacing: 12) {
            Text("BRIDGE ENDPOINT")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)

            Text("Point the app at a small server you control. It should mirror your FOMO data and expose two endpoints.")
                .font(.system(size: 11))
                .foregroundStyle(Color.textSecondary)

            TextField("https://your-server.com/fomo", text: $bound.bridgeConfig.baseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(size: 12, design: .monospaced))
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            SecureField("Bearer token (optional)", text: $bound.bridgeToken)
                .font(.system(size: 12, design: .monospaced))
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            Button {
                model.connectorMode = .bridge
                Task { await model.testBridge() }
            } label: {
                HStack(spacing: 7) {
                    if model.isTesting {
                        ProgressView().tint(Color.appBG)
                    } else {
                        Image(systemName: "link")
                    }
                    Text("Save & test bridge")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.bridgeConfig.baseURL.isEmpty || model.isTesting)

            if let message = model.connectionMessage {
                Text(message)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.lime)
            }

            Text("GET /traders → {\"traders\":[{\"id\",\"name\",\"handle\",\"strategy\",\"ytd_return\",\"win_rate\",\"max_drawdown\",\"risk_score\"}]}\nGET /trades?since=ISO8601 → {\"trades\":[{\"id\",\"trader_id\",\"symbol\",\"side\",\"qty\",\"price\",\"executed_at\"}]}")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Color.textSecondary.opacity(0.85))
                .lineSpacing(3)
        }
        .card()
    }

    // MARK: - Disclaimer

    private var disclaimer: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color.warning)

            Text("Hyperliquid publishes every account's positions and fills, and FOMO traders trade there. The app reads only that public data — it never asks for your FOMO password and never signs in as you. Execution happens in your own Alpaca account, which is long-only for crypto: short entries are logged, not copied. Copy trading is risky; size carefully.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary)
                .lineSpacing(2)
        }
        .card(padding: 12)
    }

    // MARK: - Scanning

    private func scan(_ item: PhotosPickerItem) async {
        isScanning = true
        defer { isScanning = false }

        guard let data = try? await item.loadTransferable(type: Data.self) else {
            model.showToast("Could not load that image.")
            return
        }

        let trades = await model.parseScreenshot(data)
        if trades.isEmpty {
            model.showToast("No trades found in that screenshot.")
        } else {
            parsed = trades
            showParsed = true
        }
    }

    private var parsedSheet: some View {
        NavigationStack {
            List {
                ForEach(parsed) { trade in
                    HStack(spacing: 10) {
                        Image(systemName: trade.side.icon)
                            .foregroundStyle(trade.side.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(trade.side.label) \(trade.symbol)")
                                .font(.system(size: 14, weight: .semibold))
                            Text("\(Fmt.qty(trade.quantity)) @ \(Fmt.money(trade.price))")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.textSecondary)
                        }
                        Spacer()
                        Text("\(Int(trade.confidence * 100))%")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                }
            }
            .navigationTitle("Scanned trades")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        showParsed = false
                        parsed = []
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import & copy") {
                        let trades = parsed
                        showParsed = false
                        parsed = []
                        Task { await model.importParsedTrades(trades) }
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
