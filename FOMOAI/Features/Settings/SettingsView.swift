import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        ConnectionsView()
                    } label: {
                        SettingsRow(
                            icon: "building.columns.fill",
                            tint: .lime,
                            title: "Alpaca broker",
                            subtitle: model.isConfigured
                                ? "\(model.usePaper ? "Paper" : "Live") · connected"
                                : "Not connected"
                        )
                    }
                } header: {
                    sectionHeader("BROKER")
                }

                Section {
                    NavigationLink {
                        FOMOConnectView()
                    } label: {
                        SettingsRow(
                            icon: "person.2.fill",
                            tint: .violet,
                            title: "FOMO Connect",
                            subtitle: "\(model.connectorMode.title) · \(model.traders.count) traders"
                        )
                    }
                } header: {
                    sectionHeader("FOMO")
                } footer: {
                    Text("Copy real FOMO trader wallets on Hyperliquid, let the AI bot trade on its own, import trades, or point the app at your own bridge.")
                        .font(.system(size: 10))
                }

                Section {
                    NavigationLink {
                        CopyRulesView()
                    } label: {
                        SettingsRow(
                            icon: "slider.horizontal.3",
                            tint: .pink,
                            title: "Copy rules",
                            subtitle: "\(Int(model.settings.allocationPerTrader * 100))% per trader · \(Int(model.settings.maxTotalExposure * 100))% max exposure"
                        )
                    }

                    Toggle(isOn: $model.settings.enabled) {
                        SettingsRow(
                            icon: "bolt.fill",
                            tint: .lime,
                            title: "Auto-copy",
                            subtitle: model.settings.enabled ? "Engine is running" : "Paused"
                        )
                    }
                    .tint(.lime)

                    Toggle(isOn: $model.settings.dryRun) {
                        SettingsRow(
                            icon: "eye.fill",
                            tint: .warning,
                            title: "Simulation mode",
                            subtitle: model.settings.dryRun ? "No orders are sent" : "Real orders are sent"
                        )
                    }
                    .tint(.lime)
                } header: {
                    sectionHeader("COPYING")
                }

                Section {
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        SettingsRow(
                            icon: "sparkles",
                            tint: .cyan,
                            title: "AI provider",
                            subtitle: model.aiConfig.useCloud
                                ? "\(model.aiConfig.model) · cloud"
                                : "On-device advisor"
                        )
                    }

                    Toggle(isOn: $model.aiConfig.autopilotEnabled) {
                        SettingsRow(
                            icon: "wand.and.stars",
                            tint: .violet,
                            title: "AI Autopilot",
                            subtitle: "Rebalance the copy book daily"
                        )
                    }
                    .tint(.lime)
                } header: {
                    sectionHeader("AI")
                }

                Section {
                    Toggle(isOn: $model.notificationsEnabled) {
                        SettingsRow(
                            icon: "bell.fill",
                            tint: .orange,
                            title: "Notifications",
                            subtitle: "Copies and risk alerts"
                        )
                    }
                    .tint(.lime)
                } header: {
                    sectionHeader("ALERTS")
                }

                Section {
                    Button {
                        model.resetDemoFeed()
                    } label: {
                        SettingsRow(icon: "arrow.counterclockwise", tint: .lime, title: "Reset demo feed", subtitle: "Restore traders and clear follows")
                    }

                    Button {
                        model.clearHistory()
                    } label: {
                        SettingsRow(icon: "trash", tint: .textSecondary, title: "Clear copy history", subtitle: "\(model.events.count) events")
                    }

                    Button {
                        model.disconnectFOMO()
                    } label: {
                        SettingsRow(icon: "person.2.slash", tint: .warning, title: "Disconnect FOMO data", subtitle: "Clears imports and follows")
                    }

                    Button {
                        model.signOutBroker()
                    } label: {
                        SettingsRow(icon: "rectangle.portrait.and.arrow.right", tint: .negative, title: "Disconnect broker", subtitle: "Removes Alpaca keys")
                    }

                    Button {
                        model.replayOnboarding()
                    } label: {
                        SettingsRow(icon: "arrow.uturn.backward", tint: .textSecondary, title: "Replay onboarding", subtitle: nil)
                    }
                } header: {
                    sectionHeader("DATA")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FOMO AI \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.textSecondary)

                        Text("Experimental software. Copy trading carries risk of loss. Nothing here is investment advice. You are responsible for every order sent to your brokerage account. FOMO is a third-party app and is not affiliated with this project.")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.textSecondary.opacity(0.8))
                            .lineSpacing(2)
                    }
                    .padding(.vertical, 4)
                } header: {
                    sectionHeader("ABOUT")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Settings")
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.9)
            .foregroundStyle(Color.textSecondary)
    }
}

struct SettingsRow: View {
    var icon: String
    var tint: Color
    var title: String
    var subtitle: String?

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(tint.opacity(0.13))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Copy rules

struct CopyRulesView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmLive = false

    var body: some View {
        @Bindable var model = model

        List {
            Section {
                Toggle("Auto-copy new trades", isOn: $model.settings.enabled)
                    .tint(.lime)
                Toggle("Simulation mode", isOn: Binding(
                    get: { model.settings.dryRun },
                    set: { value in
                        if value {
                            model.settings.dryRun = true
                        } else {
                            confirmLive = true
                        }
                    }
                ))
                .tint(.lime)
            } footer: {
                Text("Simulation logs every copy without sending an order. Risk limits apply in both modes.")
                    .font(.system(size: 10))
            }

            Section {
                slider(
                    title: "Allocation per trader",
                    value: $model.settings.allocationPerTrader,
                    range: 0.01...0.5,
                    step: 0.01
                )
                slider(
                    title: "Max per symbol",
                    value: $model.settings.maxPositionPercent,
                    range: 0.05...0.5,
                    step: 0.01
                )
                slider(
                    title: "Max total exposure",
                    value: $model.settings.maxTotalExposure,
                    range: 0.2...1.0,
                    step: 0.05
                )
            } header: {
                header("SIZING")
            } footer: {
                Text("Each copied trade targets allocation × trader weight, then gets clipped by the per-symbol and total exposure caps.")
                    .font(.system(size: 10))
            }

            Section {
                Stepper(value: $model.settings.maxTradesPerDay, in: 1...100) {
                    HStack {
                        Text("Max trades per day")
                        Spacer()
                        Text("\(model.settings.maxTradesPerDay)")
                            .foregroundStyle(Color.textSecondary)
                            .monospacedDigit()
                    }
                }

                slider(
                    title: "Daily loss kill switch",
                    value: $model.settings.maxDailyLossPercent,
                    range: 0.01...0.2,
                    step: 0.01
                )

                Stepper(value: $model.settings.minTradeNotional, in: 5...500, step: 5) {
                    HStack {
                        Text("Min trade size")
                        Spacer()
                        Text(Fmt.moneyWhole(model.settings.minTradeNotional))
                            .foregroundStyle(Color.textSecondary)
                            .monospacedDigit()
                    }
                }

                Toggle("Mirror sells", isOn: $model.settings.followSells)
                    .tint(.lime)
            } header: {
                header("GUARDRAILS")
            } footer: {
                Text("The kill switch pauses copying for the rest of the day once your account is down by the chosen percentage.")
                    .font(.system(size: 10))
            }

            Section {
                TextField("TSLA, GME", text: Binding(
                    get: { model.settings.blockedSymbols.joined(separator: ", ") },
                    set: { model.settings.blockedSymbols = parseSymbols($0) }
                ))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()

                TextField("Empty = all symbols", text: Binding(
                    get: { model.settings.allowedSymbols.joined(separator: ", ") },
                    set: { model.settings.allowedSymbols = parseSymbols($0) }
                ))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            } header: {
                header("SYMBOLS")
            } footer: {
                Text("Blocked symbols are never copied. If the allow list is non-empty, only those symbols are copied.")
                    .font(.system(size: 10))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Copy rules")
        .navigationBarTitleDisplayMode(.inline)
        .alert(model.usePaper ? "Turn off simulation?" : "Go live with real money?", isPresented: $confirmLive) {
            Button("Cancel", role: .cancel) {}
            if model.usePaper {
                Button("Send to paper") { model.settings.dryRun = false }
            } else {
                Button("Go live", role: .destructive) { model.settings.dryRun = false }
            }
        } message: {
            Text("Orders will go to your \(model.usePaper ? "paper" : "live") Alpaca account. Risk limits still apply.")
        }
    }

    private func slider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(Fmt.percent(value.wrappedValue, signed: false))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.lime)
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
                .tint(.lime)
        }
        .padding(.vertical, 2)
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.9)
            .foregroundStyle(Color.textSecondary)
    }

    private func parseSymbols(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
            .filter { !$0.isEmpty }
    }
}
