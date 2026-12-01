import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var page = 0

    var body: some View {
        ZStack {
            AppBackground()

            VStack(spacing: 0) {
                header

                TabView(selection: $page) {
                    WelcomePage().tag(0)
                    BrokerSetupPage().tag(1)
                    FomoSetupPage().tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.25), value: page)

                dots
                actions
            }
        }
    }

    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [.lime, .violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 32, height: 32)
                    .overlay(
                        Text("F")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(Color.appBG)
                    )
                Text("FOMO AI")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
            }

            Spacer()

            if page < 2 {
                Button("Skip") {
                    model.completeOnboarding()
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.textSecondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index == page ? Color.lime : Color.white.opacity(0.16))
                    .frame(width: index == page ? 20 : 7, height: 7)
                    .animation(.spring(response: 0.3), value: page)
            }
        }
        .padding(.bottom, 18)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if page > 0 {
                Button {
                    page -= 1
                } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 50)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color.cardAlt))
                }
            }

            Button {
                if page < 2 {
                    page += 1
                } else {
                    model.completeOnboarding()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(page < 2 ? "Continue" : "Start the bot")
                    Image(systemName: page < 2 ? "arrow.right" : "bolt.fill")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
    }
}

// MARK: - Pages

private struct WelcomePage: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Spacer(minLength: 20)

                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [.lime.opacity(0.9), .violet.opacity(0.85)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 168, height: 168)
                        .blur(radius: 0.5)

                    Circle()
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                        .frame(width: 198, height: 198)

                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 66, weight: .black))
                        .foregroundStyle(Color.appBG)
                }
                .shadow(color: Color.lime.opacity(0.35), radius: 40)

                VStack(spacing: 10) {
                    Text("Copy the best.\nAutomate the rest.")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)

                    Text("Follow traders from FOMO, mirror their fills into your Alpaca account, and let risk limits + an AI copilot manage the book.")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                }

                VStack(spacing: 10) {
                    FeatureRow(icon: "person.2.fill", title: "Copy traders", detail: "Mirror buys and sells with your own position sizing.")
                    FeatureRow(icon: "shield.lefthalf.filled", title: "Risk first", detail: "Per-symbol caps, exposure limits, daily kill switch.")
                    FeatureRow(icon: "sparkles", title: "AI autopilot", detail: "Ranks traders and rebalances your copy book.")
                }
                .padding(.horizontal, 22)

                Spacer(minLength: 10)
            }
        }
        .scrollIndicators(.hidden)
    }
}

private struct FeatureRow: View {
    var icon: String
    var title: String
    var detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.lime)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color.lime.opacity(0.12)))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer()
        }
        .card(padding: 12)
    }
}

private struct BrokerSetupPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Connect your broker")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                Text("FOMO AI places orders through Alpaca. Start on paper trading — it uses real market data with fake money.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.textSecondary)

                VStack(alignment: .leading, spacing: 14) {
                    fieldLabel("API KEY ID")
                    TextField("PKXXXXXXXX", text: $model.alpacaKeyID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 15, design: .monospaced))
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.cardAlt))

                    fieldLabel("SECRET KEY")
                    SecureField("Your secret key", text: $model.alpacaSecret)
                        .font(.system(size: 15, design: .monospaced))
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.cardAlt))

                    Toggle(isOn: $model.usePaper) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Paper trading")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Recommended. No real money moves.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.textSecondary)
                        }
                    }
                    .tint(.lime)
                }
                .card()

                Button {
                    Task { await model.testConnection() }
                } label: {
                    HStack(spacing: 8) {
                        if model.isTesting {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "bolt.horizontal.circle")
                        }
                        Text(model.isTesting ? "Testing…" : "Test connection")
                    }
                }
                .buttonStyle(SecondaryButtonStyle())

                if let message = model.connectionMessage {
                    Text(message)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.lime)
                }

                Link(destination: URL(string: "https://app.alpaca.markets/signup")!) {
                    HStack(spacing: 4) {
                        Text("Get free Alpaca paper keys")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.textSecondary)
                }

                Text("Keys are stored in the iOS Keychain on this device. You can skip this and connect later in Settings.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary.opacity(0.8))
            }
            .padding(22)
        }
        .scrollIndicators(.hidden)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(Color.textSecondary)
    }
}

private struct FomoSetupPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Connect FOMO")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                Text("FOMO has no public API of its own, but its traders trade on Hyperliquid — which publishes every wallet's fills. Pick how you want to feed your copy bot.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.textSecondary)

                ForEach(ConnectorMode.allCases) { mode in
                    Button {
                        model.connectorMode = mode
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(model.connectorMode == mode ? Color.appBG : Color.lime)
                                .frame(width: 40, height: 40)
                                .background(
                                    Circle().fill(model.connectorMode == mode ? Color.lime : Color.lime.opacity(0.12))
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(mode.title)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                Text(mode.subtitle)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.textSecondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: model.connectorMode == mode ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(model.connectorMode == mode ? Color.lime : Color.textSecondary)
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                }

                Text("The bot reads real FOMO trader wallets on Hyperliquid, which publishes every fill publicly. Add a wallet in Settings and it mirrors that trader's new positions. Demo mode is a fake sandbox — only for testing the UI.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary.opacity(0.85))
            }
            .padding(22)
        }
        .scrollIndicators(.hidden)
    }
}
