import SwiftUI

struct ConnectionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                statusCard
                credentialsCard(model: model)
                testCard
                securityNote
            }
            .padding(16)
        }
        .background(AppBackground())
        .scrollIndicators(.hidden)
        .navigationTitle("Alpaca")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "building.columns.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.appBG)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.lime))

            VStack(alignment: .leading, spacing: 3) {
                Text(model.usePaper ? "Alpaca Paper" : "Alpaca Live")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(model.account.map { "\(Fmt.money($0.equity)) equity" } ?? (model.isConfigured ? "Keys saved" : "Not connected"))
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary)
            }

            Spacer()

            StatusDot(on: model.isConfigured, tint: model.usePaper ? .lime : .negative)
        }
        .card(padding: 13)
    }

    private func credentialsCard(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(alignment: .leading, spacing: 13) {
            Text("API CREDENTIALS")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("KEY ID")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.textSecondary)
                TextField("PKXXXXXXXX", text: $bound.alpacaKeyID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 14, design: .monospaced))
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("SECRET KEY")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.textSecondary)
                SecureField("Secret", text: $bound.alpacaSecret)
                    .font(.system(size: 14, design: .monospaced))
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))
            }

            Toggle(isOn: $bound.usePaper) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paper trading")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Real market data, fake money.")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .tint(.lime)

            if model.isConfigured {
                Button {
                    model.signOutBroker()
                } label: {
                    Text("Disconnect")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.negative)
                }
            }
        }
        .card()
    }

    private var testCard: some View {
        VStack(spacing: 10) {
            Button {
                Task { await model.testConnection() }
            } label: {
                HStack(spacing: 8) {
                    if model.isTesting {
                        ProgressView().tint(Color.appBG)
                    } else {
                        Image(systemName: "bolt.horizontal.circle")
                    }
                    Text(model.isTesting ? "Testing…" : "Test connection")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.isTesting)

            if let message = model.connectionMessage {
                Text(message)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.lime)
                    .multilineTextAlignment(.center)
            }

            Link(destination: URL(string: "https://app.alpaca.markets/signup")!) {
                HStack(spacing: 4) {
                    Text("Get free paper trading keys")
                    Image(systemName: "arrow.up.right")
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.textSecondary)
            }
        }
    }

    private var securityNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.lime)

            Text("Keys are stored in the iOS Keychain and only used to call Alpaca directly from this device. For a production app, proxy broker calls through your own backend instead of shipping keys to clients.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary)
                .lineSpacing(2)
        }
        .card(padding: 12)
    }
}
